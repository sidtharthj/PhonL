import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/core/contracts.dart';
import 'package:phonl/device/click_wheel.dart';
import 'package:phonl/device/dithered_art.dart';
import 'package:phonl/screens/app.dart';
import 'package:phonl/screens/now_playing.dart';
import 'package:phonl/screens/tracks.dart';
import 'package:phonl/youtube/stage_layout.dart';

import '../ui/fakes.dart';
import '../ui/shots_test.dart' show youTubeSongs;
import '../ui/support.dart';
import 'fake_stage.dart';

void main() {
  setUpAll(loadFonts);
  final picture = find.byKey(const ValueKey('picture'));

  Rig rig(FakeStage stage, {bool video = true}) => Rig(youtube: stage)
    ..fill()
    ..library.setSetting(showVideo, video)
    ..player.put(queue: youTubeSongs, index: 0, status: PlayerStatus.playing, label: 'Search: hits');

  StageView view(WidgetTester t) => t.widget(find.byType(StageView));
  bool pressable(WidgetTester t, Offset at) => t.hitTestOnBinding(at).path.any((e) => e.target == t.renderObject(picture));

  test('a spot is either large enough or none', () {
    for (var w = 240.0; w < 1500; w += 37) {
      for (var h = 240.0; h < 1100; h += 41) {
        for (final text in const [1.0, 1.3, 1.5]) {
          final screen = Size(w, h), scale = (w < h ? w : h) / 400;
          final s = stageSpot(screen, scale: scale.clamp(1, 1.7), strip: 34, text: TextScaler.linear(text), shrink: h < 400 ? 0.8 : 1);
          if (s == null) continue;
          final real = (s.frame.deflate(stageFrame).size) * (h < 400 ? 0.8 : 1);
          expect(real.width > 199.99 && real.height > 199.99, isTrue, reason: '$screen');
          expect(s.frame.right <= w && s.frame.bottom <= h + 0.01 && s.frame.top >= 34, isTrue, reason: '$screen');
        }
      }
    }
  });

  testWidgets('without being asked for, the cover is shown and the song goes on behind it', (t) async {
    final stage = FakeStage(), r = rig(stage, video: false);
    await show(t, r);
    final page = t.state(find.byType(StageView));
    void behind(String where) {
      expect((view(t).shown, identical(t.state(find.byType(StageView)), page)), (false, true), reason: where);
      final box = t.getRect(picture);
      for (final at in [box.center, box.topLeft + const Offset(9, 9), box.bottomRight - const Offset(9, 9)]) {
        expect(pressable(t, at), isFalse, reason: where);
      }
    }

    behind('Home');
    r.app.openNowPlaying();
    await settle(t);
    behind('Now playing');
    expect(find.byType(DitheredArt), findsWidgets);
    unawaited(r.app.nav.push('Liked songs', (_) => const LikedScreen()));
    await settle(t);
    behind('Liked songs');
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await settle(t);
    behind('back from the background');
    expect(r.player.calls, isEmpty);
    expect(r.app.nav.notice.value, isNull);
  });

  testWidgets('the video can be asked for and sent away while the song plays', (t) async {
    final stage = FakeStage(), r = rig(stage, video: false);
    await show(t, r);
    r.app.openNowPlaying();
    await settle(t);
    final page = t.state(find.byType(StageView));
    for (final on in const [true, false]) {
      final row = playingRows(r.app, youTubeSongs[0]).firstWhere((x) => x.label == 'Video');
      expect(row.detail, on ? 'Hidden' : 'Shown');
      row.onSelect!();
      await settle(t);
      expect((view(t).shown, identical(t.state(find.byType(StageView)), page)), (on, true));
      expect(pressable(t, t.getCenter(picture)), on);
    }
    expect(r.player.calls, isEmpty);
  });

  testWidgets('a system that wants a press first gets the picture, until the song plays', (t) async {
    final stage = FakeStage(), r = rig(stage, video: false);
    await show(t, r);
    r.app.openNowPlaying();
    await settle(t);
    stage.wantsPress.value = true;
    await settle(t);
    expect(view(t).shown, isTrue);
    expect(r.app.nav.notice.value, contains('press play'));
    stage.wantsPress.value = false;
    await settle(t);
    expect(view(t).shown, isFalse);
  });

  for (final size in const [Size(360, 640), Size(412, 915), Size(420, 800), Size(915, 412), Size(1280, 800), Size(1600, 1000)]) {
    for (final text in const [1.0, 1.3]) {
      testWidgets('Now playing gives the picture its room at ${size.width.round()}x${size.height.round()}, text $text', (t) async {
        final stage = FakeStage(), r = rig(stage);
        await show(t, r, size: size, text: text);
        r.app.openNowPlaying();
        await settle(t);
        expect(t.takeException(), isNull);
        final box = t.getRect(picture);
        expect(view(t).shown, isTrue);
        expect(box.width > 199.99 && box.height > 199.99, isTrue, reason: '$box');
        for (final other in [find.text(youTubeSongs[0].title), find.bySemanticsLabel('Volume'), find.bySemanticsLabel('Like')]) {
          expect(t.getRect(other.first).overlaps(box), isFalse);
        }
        // The very middle and the corners belong to the player, whatever else is on the screen.
        r.app.nav.say('A long notice that goes on for a while, so that it needs more than one line on every screen there is.');
        await t.pump();
        for (final at in [box.center, box.topLeft + const Offset(2, 2), box.bottomRight - const Offset(2, 2)]) {
          expect(t.hitTestOnBinding(at).path.any((e) => e.target == t.renderObject(picture)), isTrue);
        }
      });
    }
  }

  testWidgets('at the size the window starts with', (t) async {
    final stage = FakeStage(), r = rig(stage);
    await show(t, r, size: const Size(330, 620));
    r.app.openNowPlaying();
    await settle(t);
    expect(t.takeException(), isNull);
    final box = t.getRect(picture), title = t.getRect(find.text(youTubeSongs[0].title).last);
    expect(box.width > 199.99 && box.height > 199.99, isTrue, reason: '$box');
    expect(title.top, greaterThanOrEqualTo(box.bottom));
    t.view.physicalSize = const Size(220, 390) * t.view.devicePixelRatio;
    await settle(t);
    expect((view(t).shown, r.app.nav.notice.value), (false, null), reason: 'too small for the picture, and the song goes on');
    expect(r.player.calls, isEmpty);
  });

  testWidgets('everywhere but on Now playing the picture is out of the way', (t) async {
    final stage = FakeStage(), r = rig(stage);
    await show(t, r);
    expect(view(t).shown, isFalse);
    r.app.openNowPlaying();
    await settle(t);
    expect(view(t).shown, isTrue);
    r.app.input.menu();
    await settle(t);
    expect((view(t).shown, r.player.calls.length), (false, 0));
  });

  testWidgets('it leaves with the song', (t) async {
    final stage = FakeStage(), r = rig(stage);
    await show(t, r);
    expect(picture, findsOneWidget);
    r.player.put(queue: [song(1, 'Mine', 'Me', 60, source: 'file')], index: 0);
    await settle(t);
    expect(picture, findsNothing);
  });

  testWidgets('it plays in every upright window from the smallest on, clear of the wheel', (t) async {
    for (final size in const [Size(250, 336), Size(250, 400), Size(261, 408), Size(300, 480), Size(330, 620), Size(400, 390), Size(250, 1000)]) {
      final stage = FakeStage(), r = rig(stage);
      await show(t, r, size: size, dpr: 1.25);
      r.app.openNowPlaying();
      await settle(t);
      expect(t.takeException(), isNull, reason: '$size');
      final box = t.getRect(picture), wheel = t.getRect(find.byType(ClickWheel));
      expect(view(t).shown, isTrue, reason: '$size');
      expect(box.width > 199.99 && box.height > 199.99, isTrue, reason: '$size $box');
      expect(wheel.top, greaterThan(box.bottom), reason: '$size');
      expect(wheel.bottom, lessThan(size.height), reason: '$size');
      expect(wheel.width, greaterThan(math.min(size.width * 0.5, size.height * (size.height < 400 ? 0.24 : 0.32))), reason: '$size');
      // The title is still there, and a notice takes its place rather than the picture's.
      expect(find.textContaining('Paper lanterns'), findsWidgets, reason: '$size');
      r.app.nav.say('Said');
      await t.pump();
      expect(t.getRect(find.text('Said').first).overlaps(box), isFalse, reason: '$size');
      r.app.nav.notice.value = null;
      await shoot(t, 'small_${size.width.round()}x${size.height.round()}');
      // Every other screen has the wheel at its full size.
      r.app.input.menu();
      await settle(t);
      final full = t.getRect(find.byType(ClickWheel));
      expect(full.width, greaterThanOrEqualTo(wheel.width), reason: '$size');
      if (size.width < 300 && size.height < 500) expect(full.width, greaterThan(math.min(size.width * 0.58, size.height * 0.38)), reason: '$size');
      expect(t.takeException(), isNull, reason: '$size');
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Google\'s page has the screen to itself, and the song goes on', (t) async {
    final stage = FakeStage(), r = rig(stage);
    await show(t, r, size: const Size(412, 915));
    await t.tap(find.text('YouTube account'));
    await settle(t);
    await t.tap(find.text('Sign in to YouTube'));
    await settle(t);
    expect((view(t).shown, find.text('Google').evaluate().length), (false, 1));
    r.app.input.menu();
    r.app.input.menu();
    await settle(t);
    expect((r.player.calls.length, r.player.state.value.status), (0, PlayerStatus.playing));
  });

  testWidgets('the account: refused, signed in, signed out', (t) async {
    final stage = FakeStage()..active.value = false;
    final r = Rig(youtube: stage);
    await show(t, r);
    expect(find.text('Guest'), findsOneWidget);
    await t.tap(find.text('YouTube account'));
    await settle(t);
    expect(find.text('Sign out'), findsNothing);
    await t.tap(find.text('Sign in to YouTube'));
    await settle(t);
    expect(find.text('Google'), findsOneWidget);
    stage.done!(false);
    await settle(t);
    expect(r.app.nav.notice.value, startsWith('Google refused'));
    expect(find.text('You are a guest'), findsOneWidget);
    await t.tap(find.text('Sign in to YouTube'));
    await settle(t);
    stage.done!(true);
    await settle(t);
    expect(find.text('You are signed in'), findsOneWidget);
    await t.tap(find.text('Sign out'));
    await settle(t);
    expect((stage.signedOut, find.text('You are a guest').evaluate().length), (1, 1));
  });
}
