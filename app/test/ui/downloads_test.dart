/// Downloading a song, a list and a mixtape, and the page with what is here.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/data/downloads.dart';
import 'package:phonl/screens/files.dart';
import 'package:phonl/screens/mixtapes.dart';
import 'package:phonl/screens/tracks.dart';

import '../data/downloads_test.dart' show FakeFetcher;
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
      return Downloads.open(dir: dir, fetcher: web);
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
    expect(r.player.state.value.current, song);
    r.app.nav.pop();

    openSongOptions(r.app, song);
    await settle(t);
    await choose(t, 'Remove download');
    await until(t, () => r.app.downloads!.songs.isEmpty);
    expect(labels(t), contains('Download'));
  });

  testWidgets('a refusal is said, and the song can be tried again', (t) async {
    final r = await open(t), song = songs[0];
    web.failures[song.nativeId] = const AppFailure(FailureKind.rateLimited, 'YouTube is getting too many requests.');
    r.app.download([song, songs[1]]);
    await rest(t, r);
    expect(r.app.nav.notice.value.toString(), contains('too many requests'));
    unawaited(r.app.nav.push<void>('My files', (_) => const FilesScreen()));
    await settle(t);
    await choose(t, 'Downloads');
    web.failures.clear();
    await choose(t, 'Try all again');
    await rest(t, r);
    expect(r.app.downloads!.songs, hasLength(2));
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

  testWidgets('without the means to, nothing offers a download', (t) async {
    final r = Rig()..fill();
    await show(t, r);
    openSongOptions(r.app, songs[0]);
    await settle(t);
    expect(labels(t), isNot(contains('Download')));
  });
}
