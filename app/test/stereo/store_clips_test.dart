/// Films the moving pictures of the README, frame by frame, into build/shots/clip_*. packaging/pictures.py makes them GIFs.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/core/contracts.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/desktop/desktop_window.dart';
import 'package:phonl/device/click_wheel.dart';
import 'package:phonl/device/skin.dart';
import 'package:phonl/screens/mixtapes.dart';
import 'package:phonl/stereo/knob.dart';

import '../ui/fakes.dart';
import '../ui/shots_test.dart' show playing;
import '../ui/support.dart';
import 'support.dart';

/// One frame each 70 ms, as packaging/pictures.py plays them.
class Film {
  Film(this.t, this.r, String name, {this.ratio = 2, this.speed = 1}) : dir = Directory('build/shots/clip_$name') {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
  }
  final WidgetTester t;
  final Rig r;
  final Directory dir;
  final double ratio;

  /// How fast the song goes by.
  double speed;
  static const frame = 70;
  var _n = 0;

  Future<void> shoot() async {
    await t.pump(const Duration(milliseconds: frame));
    if (r.player.state.value.status == PlayerStatus.playing) {
      r.player.position.value += Duration(milliseconds: (frame * speed).round());
    }
    final box = shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await t.runAsync(() async {
      final image = await box.toImage(pixelRatio: ratio);
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      image.dispose();
      await File('${dir.path}/${'${_n++}'.padLeft(3, '0')}.png').writeAsBytes(png.buffer.asUint8List());
    });
  }

  Future<void> run(int ms) async {
    for (var at = 0; at < ms; at += frame) {
      await shoot();
    }
  }

  /// A press that can be seen.
  Future<void> press(Finder what) async {
    final g = await t.startGesture(t.getCenter(what));
    await run(140);
    await g.up();
    await loadArt(t);
  }

  /// A finger goes round on [what], by [turn] in radians.
  Future<void> spin(Finder what, double turn, {int ms = 900, double at = 0.33}) async {
    final box = t.getRect(what), frames = ms ~/ frame, slack = 0.2 * turn.sign;
    Offset spot(double a) => box.center + Offset.fromDirection(-2.2 + a, box.width * at);
    final g = await t.startGesture(spot(0));
    await g.moveTo(spot(slack));
    for (var i = 1; i <= frames; i++) {
      // Slow at both ends, like a hand.
      final part = (1 - math.cos(math.pi * i / frames)) / 2;
      await g.moveTo(spot(slack + turn * part), timeStamp: Duration(milliseconds: frame * i));
      await shoot();
    }
    await g.up();
  }
}

void main() {
  setUpAll(loadFonts);

  Future<Rig> pocket(WidgetTester t) async {
    desktopHousing = BigHousing(big: false);
    addTearDown(() => desktopHousing = null);
    final r = Rig()..fill();
    r.library.settings['skin'] = Skin.usual;
    await show(t, r, size: const Size(300, 469), dpr: 2);
    return r;
  }

  const long = Timeout(Duration(minutes: 4));

  testWidgets('README: the pocket player, from its first page to a song', (t) async {
    final r = await pocket(t), film = Film(t, r, 'player', speed: 6);
    final wheel = find.byType(ClickWheel);
    playing(r, index: 5);
    await settle(t);
    await loadArt(t);
    await film.run(700);
    await film.spin(wheel, 3.4 * math.pi / 12);
    await film.run(350);
    await film.press(wheel);
    await film.run(700);
    await film.spin(wheel, 5.4 * math.pi / 12, ms: 1200);
    await film.spin(wheel, -5.4 * math.pi / 12, ms: 1100);
    await film.run(350);
    r.player.position.value = Duration.zero;
    await film.press(wheel);
    await film.run(700);
    await film.press(wheel);
    await film.run(1700);
    await film.spin(wheel, 6.4 * math.pi / 12, ms: 1200);
    await film.run(1700);
  }, timeout: long);

  testWidgets('README: the stereo, from its first page to a tape in the deck', (t) async {
    final r = Rig()..fill();
    r.library.settings['skin'] = Skin.usual;
    await showBig(t, r, size: laptop, dpr: 1);
    final film = Film(t, r, 'stereo', ratio: 1, speed: 8), knobs = find.byType(Knob);
    // The list's knob is the right one of the two.
    final tuning = t.getCenter(knobs.first).dx > t.getCenter(knobs.last).dx ? knobs.first : knobs.last;
    playing(r, index: 5, label: 'Liked songs');
    await settle(t);
    await loadArt(t);
    double steps(int n) => n * 15.1 * math.pi / 180;
    await film.run(700);
    await film.spin(tuning, steps(2), at: 0.36);
    await film.run(350);
    await film.press(tuning);
    await film.run(500);
    await film.spin(tuning, steps(2), ms: 600, at: 0.36);
    await film.spin(tuning, steps(-2), ms: 600, at: 0.36);
    await film.run(350);
    await film.press(tuning);
    await film.run(700);
    r.player.position.value = Duration.zero;
    await film.press(tuning);
    film.speed = 24;
    await film.run(6500);
  }, timeout: long);

  testWidgets('README: a tape goes in, plays, and is turned over', (t) async {
    // A little faster than life, or nobody would see the reels fill.
    final r = await pocket(t), film = Film(t, r, 'tape', speed: 24);
    openTape(r.app, 'a');
    await settle(t);
    await loadArt(t);
    await film.run(700);
    r.app.playTape(r.library.mixtapes.first, TapeSide.a);
    await film.run(3800);
    r.player.position.value = Duration.zero;
    r.app.deck.swap();
    await film.run(3700);
  }, timeout: long);
}
