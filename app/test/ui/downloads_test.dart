/// Downloading a song, a list and a mixtape, and the page with what is here.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/data/downloads.dart';
import 'package:phonl/device/pixel.dart';
import 'package:phonl/screens/files.dart';
import 'package:phonl/screens/mixtapes.dart';
import 'package:phonl/screens/tracks.dart';

import '../data/downloads_test.dart' show FakeFetcher, quick;
import 'fakes.dart';
import 'support.dart';
import 'sync_test.dart' show choose, labels;

void main() {
  setUpAll(loadFonts);

  late FakeFetcher web;

  Future<Rig> open(WidgetTester t) async {
    web = FakeFetcher();
    final downloads = (await t.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('phonl_ui');
      return Downloads.open(dir: dir, fetcher: web, paces: quick());
    }))!;
    final r = Rig(downloads: downloads)..fill();
    await show(t, r);
    return r;
  }

  /// Files are written for real, outside the test's own time, so this goes back and forth until it is [so].
  Future<void> until(WidgetTester t, bool Function() so) async {
    for (var i = 0; i < 400 && !so(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 1));
    }
    expect(so(), isTrue);
    await settle(t);
  }

  Future<void> rest(WidgetTester t, Rig r) => until(t, () => r.app.downloads!.coming.isEmpty);

  testWidgets('a song is downloaded, listed, played and removed', (t) async {
    final r = await open(t), song = songs[0];
    web.gates[song.nativeId] = Completer();
    openSongOptions(r.app, song);
    await settle(t);
    await choose(t, 'Download');
    await until(t, () => r.app.downloads!.progress == 0.5);
    expect(labels(t), contains('Cancel download'));
    web.gates[song.nativeId]!.complete();
    await rest(t, r);
    expect(labels(t), contains('Remove download'));
    r.app.nav.pop();

    unawaited(r.app.nav.push<void>('My files', (_) => const FilesScreen()));
    await settle(t);
    await choose(t, 'Downloads');
    expect(labels(t).first, song.title);
    await shoot(t, 'downloads');
    await choose(t, song.title);
    await choose(t, 'Play');
    expect(r.player.state.value.current, song);
    r.app.nav.pop();

    openSongOptions(r.app, song);
    await settle(t);
    await choose(t, 'Remove download');
    await until(t, () => r.app.downloads!.songs.isEmpty);
    expect(labels(t), contains('Download'));
  });

  testWidgets('a small sign before the artist tells what is here, and only the name moves', (t) async {
    final r = await open(t);
    const name = 'A band with a name that is far too long for any screen of this size, and then some';
    final long = Track(id: 'youtube:longlonglon', title: 'Short', artist: name, duration: const Duration(minutes: 3));
    r.library.liked = [long, ...r.library.liked];
    unawaited(r.app.nav.push<void>('Liked songs', (_) => const LikedScreen()));
    await settle(t);
    final sign = find.byWidgetPredicate((w) => w is PixelIcon && w.glyph == Glyph.kept);
    expect(sign, findsNothing);
    r.app.downloads!.add([long]);
    await rest(t, r);
    expect(sign, findsOneWidget, reason: 'without leaving the list');
    final at = t.getTopLeft(sign), title = t.getTopLeft(find.text('Short')), artist = find.text(name).first;
    expect((at.dx - title.dx).abs(), lessThan(1));
    expect(at.dy, greaterThan(title.dy));
    final before = t.getTopLeft(artist).dx;
    await shoot(t, 'downloaded_sign');
    await t.pump(const Duration(seconds: 3));
    expect(t.getTopLeft(find.text(name).first).dx, lessThan(before - 10));
    expect(t.getTopLeft(sign), at);
  });

  testWidgets('the video comes only by an option of its own, below the usual one', (t) async {
    final r = await open(t), song = songs[0], d = r.app.downloads!;
    openSongOptions(r.app, song);
    await settle(t);
    final all = labels(t);
    expect(all.indexOf('Download with video'), all.indexOf('Download') + 1);
    await choose(t, 'Download');
    await rest(t, r);
    expect(web.asked, [song.nativeId]);
    expect(labels(t), containsAll(['Remove download', 'Download the video too']));
    await choose(t, 'Download the video too');
    await rest(t, r);
    expect(web.asked.last, '${song.nativeId} picture');
    expect(d.videoOf(song.id), isNotNull);
    expect(labels(t), isNot(contains('Download the video too')));
  });

  testWidgets('a refusal is said, and the songs wait or are tried at once', (t) async {
    final r = await open(t), song = songs[0];
    web.failures[song.nativeId] = const AppFailure(FailureKind.rateLimited, 'YouTube is getting too many requests.');
    r.app.download([song, songs[1]]);
    await until(t, () => r.app.downloads!.onBreak != null);
    expect(r.app.nav.notice.value.toString(), allOf(contains('too many requests'), contains('go on by themselves')));
    r.app.download([songs[2]]);
    expect(r.app.nav.notice.value.toString(), contains('Added.'));
    unawaited(r.app.nav.push<void>('My files', (_) => const FilesScreen()));
    await settle(t);
    await choose(t, 'Downloads');
    await shoot(t, 'downloads-break');
    web.failures.clear();
    await choose(t, 'Try now');
    await rest(t, r);
    expect(r.app.downloads!.songs, hasLength(3));
    expect(labels(t), isNot(contains('Try now')));
  });

  testWidgets('a mixtape comes as a whole, and then offers it no more', (t) async {
    final r = await open(t);
    openTape(r.app, 'b');
    await settle(t);
    await choose(t, 'Download the mixtape');
    await rest(t, r);
    expect(r.app.downloads!.songs, [songs[5]]);
    expect(labels(t), isNot(contains('Download the mixtape')));
  });

  testWidgets('another upload that is heard instead is said, and credited', (t) async {
    final r = Rig()..fill();
    await show(t, r);
    r.app.play([songs[0]], 0);
    r.player.emitStandIn(songs[1]);
    await settle(t);
    expect(r.app.nav.notice.value.toString(), contains('another one of the same song'));
    unawaited(r.app.nav.push<void>('Credit', (_) => CreditScreen(track: songs[0])));
    await settle(t);
    expect(find.textContaining(songs[1].artist), findsWidgets);
    expect(find.text('Sound from'), findsOneWidget);
  });

  testWidgets('without the means to, nothing offers a download', (t) async {
    final r = Rig()..fill();
    await show(t, r);
    openSongOptions(r.app, songs[0]);
    await settle(t);
    expect(labels(t), isNot(contains('Download')));
  });
}
