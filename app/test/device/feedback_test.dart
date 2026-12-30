/// Which sound belongs to what, the files they come from, and their levels in Settings.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/device/feedback.dart';
import 'package:phonl/device/wheel_list.dart';
import 'package:phonl/screens/settings.dart';
import 'package:phonl/stereo/front_key.dart';

import '../stereo/support.dart';
import '../ui/fakes.dart';
import '../ui/support.dart';

class Heard extends NoFeedback {
  final List<String> all = [];
  List<String> take() {
    final now = [...all];
    all.clear();
    return now;
  }

  @override
  void tick({bool volume = false}) => all.add(volume ? 'volume' : 'tick');
  @override
  void press({bool back = false}) => all.add(back ? 'back' : 'press');
  @override
  void keyDown() => all.add('down');
  @override
  void keyUp() => all.add('up');
  @override
  void sample(int level) => all.add('${setting?.setting.substring('level_'.length)} $level');
}

void main() {
  setUpAll(loadFonts);

  test('every sound has its files, in the one form Windows is given', () {
    final names = [
      for (final s in PressSound.values)
        for (final n in const [1, 2, 3]) 'assets/${s.name}_$n.wav',
      for (final n in const [1, 2, 3]) 'assets/wheel_phone_$n.wav',
      for (final s in TapeSound.values) s.asset,
    ];
    for (final name in names) {
      final d = ByteData.sublistView(File(name).readAsBytesSync());
      String word(int at) => String.fromCharCodes(d.buffer.asUint8List(at, 4));
      expect((word(0), word(8), word(36)), ('RIFF', 'WAVE', 'data'), reason: name);
      final form = [for (final at in const [20, 22, 34]) d.getUint16(at, Endian.little)];
      expect(form, [1, 1, 16], reason: '$name: plain samples, one channel, 16 bits');
      expect(d.getUint32(40, Endian.little), d.lengthInBytes - 44, reason: name);
      // Neither starts nor ends with a crackle.
      if (!name.contains('tape_')) expect(d.getInt16(44, Endian.little).abs(), lessThan(1500), reason: name);
      expect(d.getInt16(d.lengthInBytes - 2, Endian.little).abs(), lessThan(400), reason: name);
    }
  });

  testWidgets('the wheel ticks, MENU sounds lower, and a row that is pressed is heard once', (t) async {
    final heard = Heard(), r = Rig(feedback: heard)..fill();
    await show(t, r);
    r.app.input.step(1);
    r.app.input.turnVolume(1);
    r.app.input.menu();
    expect(heard.take(), ['tick', 'volume', 'back']);
    await t.tap(find.text('Settings'));
    await settle(t);
    expect(heard.take(), ['press']);
  });

  testWidgets('a key of the stereo is heard going down and coming up', (t) async {
    final heard = Heard(), r = Rig(feedback: heard)..fill();
    await showBig(t, r);
    final key = find.byWidgetPredicate((w) => w is FrontKey && w.label == 'Settings');
    final g = await t.startGesture(t.getCenter(key));
    await t.pump(const Duration(milliseconds: 150));
    expect(heard.take(), ['down']);
    await g.up();
    await settle(t);
    expect(heard.take().take(2), ['up', 'press'], reason: 'the real one leaves out the press');
  });

  test('a level is half as loud as its number, and never above the music', () {
    expect([for (final l in [-1, 0, 6, 10, 11]) SoundPart.loudness(l)], [0, 0, 0.3, 0.5, 0.5]);
  });

  testWidgets('on a phone only the tape is heard at first, on a computer everything', (t) async {
    final r = Rig();
    List<int> levels() => [for (final p in SoundPart.values) r.app.soundLevel(p)];
    expect(levels(), [0, 0, 0, 0, 0, 10]);
    r.system.hasHaptics = false;
    expect(levels(), [6, 6, 6, 6, 6, 10]);
  });

  test('the phone is told what buzzes and how strongly, and nothing at 0', () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized(), told = <Object?>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(AndroidFeel.channel, (call) async {
      if (call.method == 'buzz') told.add(call.arguments);
      return null;
    });
    addTearDown(() => binding.defaultBinaryMessenger.setMockMethodCallHandler(AndroidFeel.channel, null));
    final levels = {FeelPart.wheel: 4, FeelPart.press: 6};
    final feedback = DeviceFeedback(feel: (p) => levels[p]!, stereo: () => false, level: (_) => 0);
    Future<List<Object?>> take() async {
      await Future<void>.delayed(const Duration(milliseconds: 70));
      final now = [...told];
      told.clear();
      return now;
    }

    feedback.tick();
    feedback.tick();
    feedback.press();
    expect(await take(), [
      {'what': 'wheel', 'strength': 0.4},
      {'what': 'press', 'strength': 0.6},
    ], reason: 'ticks closer together than 40 ms are one');

    // While the buttons are being set the wheel does not buzz by itself.
    feedback.setting = FeelPart.press;
    feedback.tick();
    feedback.sample(10);
    expect(await take(), [
      {'what': 'press', 'strength': 1.0},
    ]);
    feedback.sample(0);
    feedback.setting = null;
    levels.updateAll((_, _) => 0);
    feedback.tick();
    feedback.press();
    expect(await take(), isEmpty);
  });

  test('the wheel and the buttons buzz gently at first, and not at all for who had it off', () async {
    final r = Rig();
    List<int> levels() => [for (final p in FeelPart.values) r.app.feelLevel(p)];
    expect(levels(), [4, 6]);
    r.library.settings['haptics'] = false;
    expect(levels(), [0, 0]);
    r.library.settings['level_feel_press'] = 3;
    expect(levels(), [0, 3]);
  });

  testWidgets('the vibration is set like the sounds, and is felt on the way', (t) async {
    final heard = Heard(), r = Rig(feedback: heard);
    await show(t, r);
    unawaited(r.app.nav.push('Vibration', (_) => const VibrationScreen()));
    await settle(t);
    expect([find.text('40%').evaluate().length, find.text('60%').evaluate().length], [1, 1]);
    r.app.input.step(1);
    r.app.input.select();
    r.app.input.step(1);
    await settle(t);
    expect(heard.take(), ['tick', 'press', 'feel_press 6', 'tick', 'feel_press 7']);
    r.app.input.select();
    await settle(t);
    expect(r.library.settings['level_feel_press'], 7);
    r.library.settings['haptics'] = false;
    await t.tap(find.text('Reset all'));
    await settle(t);
    expect([for (final p in FeelPart.values) r.app.feelLevel(p)], [4, 6]);
  });

  testWidgets('each sound has a level: press, turn, press', (t) async {
    final heard = Heard(), r = Rig(feedback: heard);
    r.system.hasHaptics = false;
    await show(t, r);
    unawaited(r.app.nav.push('Sound volume', (_) => const SoundScreen()));
    await settle(t);
    expect(find.text('Volume knob'), findsNothing, reason: 'the pocket player on a phone has no knobs');
    final list = find.byType(WheelList).last;
    int at() => t.state<WheelListState>(list).selected;

    r.app.input.select();
    await settle(t);
    r.app.input.step(-1);
    r.app.input.step(-1);
    await settle(t);
    expect((at(), heard.setting), (0, SoundPart.wheel));
    expect(find.text('40%'), findsOneWidget);
    expect(heard.take(), ['press', 'wheel 6', 'tick', 'wheel 5', 'tick', 'wheel 4']);
    expect(r.library.settings['level_wheel'], isNull, reason: 'not kept with every step');

    r.app.input.select();
    await settle(t);
    expect((heard.setting, r.library.settings['level_wheel']), (null, 4));
    r.app.input.step(1);
    await settle(t);
    expect(at(), 1, reason: 'the wheel moves the list again');

    // MENU ends it as well, without leaving. So does going away, and what was heard last stays.
    r.app.input.select();
    for (var i = 0; i < 8; i++) {
      r.app.input.step(-1);
    }
    r.app.input.menu();
    await settle(t);
    expect((r.app.nav.top.title.value, r.library.settings['level_press']), ('Sound volume', 0));
    expect(find.text('Off'), findsOneWidget);
    await t.tap(find.text('Tape deck'));
    await settle(t);
    r.app.input.step(-1);
    r.app.nav.home();
    await settle(t);
    expect((heard.setting, r.library.settings['level_tape']), (null, 9));

    unawaited(r.app.nav.push('Sound volume', (_) => const SoundScreen()));
    await settle(t);
    await t.tap(find.text('Reset all'));
    await settle(t);
    expect([for (final p in SoundPart.values) r.app.soundLevel(p)], [for (final p in SoundPart.values) p.normal]);
  });
}
