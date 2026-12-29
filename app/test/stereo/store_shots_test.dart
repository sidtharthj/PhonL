/// Draws the pictures of the README, into build/shots/store_*. packaging/pictures.py puts them together.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/bring/wanted.dart';
import 'package:phonl/core/contracts.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/data/downloads.dart';
import 'package:phonl/desktop/desktop_window.dart';
import 'package:phonl/device/cassette.dart';
import 'package:phonl/device/feedback.dart';
import 'package:phonl/device/skin.dart';
import 'package:phonl/screens/bring.dart';
import 'package:phonl/screens/downloads.dart';
import 'package:phonl/screens/mixtapes.dart';
import 'package:phonl/screens/now_playing.dart';
import 'package:phonl/screens/queue.dart';
import 'package:phonl/screens/settings.dart';
import 'package:phonl/screens/sync.dart';
import 'package:phonl/screens/tracks.dart';

import '../data/downloads_test.dart' show FakeFetcher, quick;
import '../ui/fakes.dart';
import '../ui/shots_test.dart' show playing, sideTitle;
import '../ui/support.dart';
import '../ui/sync_test.dart' show FakeSync, on;
import 'support.dart';

void main() {
  setUpAll(loadFonts);
  const pocket = Size(300, 469);

  Future<Rig> start(WidgetTester t, {int skin = Skin.usual, Downloads? downloads}) async {
    desktopHousing = BigHousing(big: false);
    addTearDown(() => desktopHousing = null);
    final r = Rig(downloads: downloads, sync: FakeSync(on))..fill();
    r.library.settings['skin'] = skin;
    await show(t, r, size: pocket, dpr: 2);
    return r;
  }

  void tape(Rig r) {
    final m = r.library.mixtapes.first;
    r.player.put(queue: m.sideA, index: 2, status: PlayerStatus.playing, label: sideTitle(m));
    r.player.position.value = const Duration(seconds: 120);
  }

  final scenes = <String, Future<void> Function(WidgetTester t, Rig r)>{
    'song': (t, r) async {
      playing(r);
      r.app.openNowPlaying();
    },
    'tape': (t, r) async {
      tape(r);
      r.app.openNowPlaying();
    },
    'search': (t, r) async {
      r.app.openSearch();
      await settle(t);
      await t.enterText(find.byType(EditableText), 'last bus');
      for (var i = 0; i < 14; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    },
    'home': (t, r) async => playing(r),
    'menu': (t, r) async => openSongOptions(r.app, songs.first, play: () {}),
    'queue': (t, r) async {
      r.player.put(queue: [songs[0], songs[8], songs[3], songs[4], songs[7], songs[9]], index: 0, status: PlayerStatus.playing, label: 'Search: last bus');
      unawaited(r.app.nav.push<void>('Queue', (_) => const QueueScreen()));
    },
    'bring': (t, r) async => unawaited(r.app.nav.push<void>('Bring in a playlist', (_) => const BringScreen())),
    'sync': (t, r) async => unawaited(r.app.nav.push<void>('Google sync', (_) => const SyncScreen())),
    'sounds': (t, r) async {
      for (final (i, p) in SoundPart.values.indexed) {
        r.library.settings[p.setting] = SoundPart.levels - i % 4;
      }
      unawaited(r.app.nav.push<void>('Sound volume', (_) => const SoundScreen()));
    },
    'sleep': (t, r) async => unawaited(r.app.nav.push<void>('Sleep timer', (_) => const SleepScreen())),
    'color': (t, r) async => unawaited(r.app.nav.push<void>('Color', (_) => const SkinScreen())),
    'found': (t, r) async {
      bringIn(
          r.app,
          WantedList(title: 'Road trip', songs: [
            for (final s in songs) WantedSong(title: s.title, artist: s.artist, duration: s.duration),
          ]));
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(seconds: 1));
      }
    },
    'tapes': (t, r) async => unawaited(r.app.nav.push<void>('Mixtapes', (_) => const MixtapesScreen())),
  };
  for (final MapEntry(:key, :value) in scenes.entries) {
    testWidgets('README: $key', (t) async {
      final r = await start(t);
      await value(t, r);
      await settle(t);
      await shoot(t, 'store_$key');
    });
  }

  for (final (name, page) in const [('kept', LikedScreen()), ('downloads', DownloadsScreen())]) {
    testWidgets('README: $name', (t) async {
      final web = FakeFetcher();
      final downloads = (await t.runAsync(() async =>
          Downloads.open(dir: await Directory.systemTemp.createTemp('phonl_store'), fetcher: web, paces: quick())))!;
      final r = await start(t, downloads: downloads);
      web.gates[songs[4].nativeId] = Completer();
      downloads.add([songs[0], songs[1], songs[3], songs[4], songs[5]]);
      for (var i = 0; i < 400 && (downloads.songs.length < 3 || downloads.progress != 0.5); i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await t.pump(const Duration(milliseconds: 1));
      }
      expect(downloads.songs, hasLength(3));
      unawaited(r.app.nav.push<void>(name == 'kept' ? 'Liked songs' : 'Downloads', (_) => page));
      await settle(t);
      await shoot(t, 'store_$name');
      web.gates[songs[4].nativeId]!.complete();
      for (var i = 0; i < 400 && downloads.coming.isNotEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await t.pump(const Duration(milliseconds: 1));
      }
    });
  }

  testWidgets('README: every label a mixtape can have', (t) async {
    const names = [
      'Rainy bus rides', 'Golden hour', 'Long walks', 'Early train', 'Slow Sundays', 'For Mina',
      'First dance', 'Sea air', 'Night drive', 'Window down', 'Kitchen, late', 'After midnight', //
    ];
    t.view.physicalSize = const Size(1200, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
      key: shotKey,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SkinScope(
          skin: Skin.at(Skin.usual),
          child: Center(
            child: Wrap(spacing: 24, runSpacing: 24, children: [
              for (final (i, name) in names.indexed) Cassette(title: name, label: tapeLabel(i), wound: i / 12, width: 264),
            ]),
          ),
        ),
      ),
    ));
    await settle(t);
    await shoot(t, 'store_labels');
  });

  for (var i = 0; i < Skin.all.length; i++) {
    testWidgets('README: ${Skin.all[i].name}', (t) async {
      final r = await start(t, skin: i);
      i.isEven ? tape(r) : playing(r, index: i % songs.length);
      r.app.openNowPlaying();
      await settle(t);
      await shoot(t, 'store_color_$i');
    });
  }

  for (final (name, liked) in const [('stereo', false), ('stereo_song', true)]) {
    testWidgets('README: $name', (t) async {
      final r = Rig()..fill();
      r.library.settings['skin'] = Skin.usual;
      liked ? playing(r, label: 'Liked songs') : tape(r);
      await showBig(t, r, size: laptop, dpr: 1.25);
      liked ? unawaited(r.app.nav.push('Liked songs', (_) => const LikedScreen())) : r.app.openNowPlaying();
      await settle(t);
      await shoot(t, 'store_$name');
    });
  }

  testWidgets('README: a tape goes in, plays, and is turned over', (t) async {
    final r = await start(t), dir = Directory('build/shots/store_deck');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    openTape(r.app, 'a');
    await settle(t);
    await loadArt(t);
    var n = 0, song = 0;
    Future<void> film(int ms) async {
      for (var at = 0; at < ms; at += 70) {
        await t.pump(const Duration(milliseconds: 70));
        if (r.player.state.value.status == PlayerStatus.playing) {
          // A little faster than life, or nobody would see the reels fill.
          song += 1700;
          r.player.position.value = Duration(milliseconds: song);
        }
        final box = shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await box.toImage(pixelRatio: 2);
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          image.dispose();
          await File('${dir.path}/${'${n++}'.padLeft(3, '0')}.png').writeAsBytes(png.buffer.asUint8List());
        });
      }
    }

    await film(700);
    r.app.playTape(r.library.mixtapes.first, TapeSide.a);
    await film(3800);
    song = 0;
    r.app.deck.swap();
    await film(3700);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
