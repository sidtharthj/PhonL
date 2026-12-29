import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/data/downloads.dart';

Track song(String id, {String source = 'youtube'}) =>
    Track(id: '$source:$id', title: id, artist: 'Band', duration: const Duration(minutes: 3));

/// The beginning of an MP4 file.
final m4a = [0, 0, 0, 24, ...'ftypM4A '.codeUnits, ...List.filled(200, 1)];

class FakeFetcher implements SongFetcher {
  final asked = <String>[];
  final failures = <String, AppFailure>{};
  final gates = <String, Completer<void>>{};
  List<int> bytes = m4a;
  bool offline = false;

  @override
  Future<void> fetch(String videoId, File to,
      {required void Function(double done) onProgress, required bool Function() stopped, bool picture = false}) async {
    asked.add(picture ? '$videoId picture' : videoId);
    if (offline) throw const AppFailure(FailureKind.offline, 'No connection.');
    await to.writeAsBytes(bytes.sublist(0, 5));
    onProgress(0.5);
    await gates[asked.last]?.future;
    if (stopped()) return;
    if (failures[picture ? '$videoId picture' : videoId] case final f?) throw f;
    await to.writeAsBytes(bytes);
    onProgress(1);
  }
}

/// Without waiting, except after a refusal.
DownloadPaces quick({Duration refused = const Duration(hours: 1), Duration offline = const Duration(hours: 1)}) =>
    (start: Duration.zero, between: Duration.zero, refused: [refused], offline: [offline]);

const refusal = AppFailure(FailureKind.rateLimited, 'Wait.');
const missing = AppFailure(FailureKind.unavailable, 'Gone.');

void main() {
  late Directory dir;
  late FakeFetcher web;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('phonl_downloads');
    web = FakeFetcher();
  });
  tearDown(() => dir.delete(recursive: true));

  Future<Downloads> open({DownloadPaces? paces, Future<Track?> Function(Track t, Set<String> not)? another}) =>
      Downloads.open(dir: dir, fetcher: web, paces: paces ?? quick(), another: another);

  /// Until nothing is on its way.
  Future<void> rest(Downloads d) async {
    for (var i = 0; i < 400 && d.coming.isNotEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(d.coming, isEmpty);
  }

  Future<void> until(bool Function() so) async {
    for (var i = 0; i < 400 && !so(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(so(), isTrue);
  }

  List<String> files() => [for (final f in dir.listSync()) if (!f.path.contains('.json')) f.path];

  test('songs come one by one, are kept, and are still there the next time', () async {
    final d = await open(), news = <String>[];
    d.onNews = news.add;
    expect(d.add([song('a'), song('b'), song('a'), song('x', source: 'file')]), 2);
    expect((d.stage(song('a')), d.stage(song('b'))), (DownloadStage.running, DownloadStage.waiting));
    expect(d.pathOf('youtube:a'), isNull);
    await rest(d);
    expect(web.asked, ['a', 'b']);
    expect(d.songs, [song('b'), song('a')]);
    expect(await File(d.pathOf('youtube:a')!).readAsBytes(), m4a);
    expect(news, ['2 songs are downloaded.']);
    expect((d.add([song('a')]), d.missing([song('a'), song('c')])), (0, 1));
    await d.close();

    final again = await open();
    expect(again.songs.map((t) => t.title), ['b', 'a']);
    expect(again.pathOf('youtube:b'), isNotNull);
    await again.close();
  });

  group('covers', () {
    Track covered(String id) =>
        Track(id: 'youtube:$id', title: id, artist: 'Band', duration: const Duration(minutes: 3), artUrl: 'https://img.youtube.com/vi/$id/hqdefault.jpg');
    final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);
    late List<String> asked;
    late Uint8List Function() answer;
    setUp(() {
      asked = [];
      answer = () => jpeg;
    });
    Future<Downloads> start() => Downloads.open(
        dir: dir,
        fetcher: web,
        paces: quick(),
        cover: (url) async {
          asked.add(url.split('/')[4]);
          return answer();
        });

    test('come with the song, stay without a connection, and go with it', () async {
      final d = await start(), a = covered('a');
      expect(d.coverOf(a.artUrl!), isNull);
      d.add([a]);
      await rest(d);
      expect(File(d.coverOf(a.artUrl!)!).readAsBytesSync(), jpeg);
      await d.close();
      final e = await start();
      await rest(e);
      expect(asked, ['a'], reason: 'it is here already');
      final path = e.coverOf(a.artUrl!)!;
      await e.remove(a);
      expect((File(path).existsSync(), e.coverOf(a.artUrl!)), (false, null));
      await e.close();
    });

    test('are fetched later for songs that are here without one', () async {
      final d = await open(), songs = [covered('a'), covered('b')];
      d.add(songs);
      await rest(d);
      await d.close();
      final e = await start();
      // They come in the background, and nobody is told when.
      for (var i = 0; i < 400 && songs.any((t) => e.coverOf(t.artUrl!) == null); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(asked..sort(), ['a', 'b']);
      expect([for (final t in songs) e.coverOf(t.artUrl!)], everyElement(isNotNull));
      await e.close();
    });

    test('are no reason for a song to fail, and only a picture is kept', () async {
      final d = await start(), a = covered('a'), b = covered('b');
      answer = () => throw const SocketException('no connection');
      d.add([a]);
      await rest(d);
      answer = () => Uint8List.fromList('<html>'.codeUnits);
      d.add([b]);
      await rest(d);
      expect((d.songs.length, d.failed.length, d.coverOf(a.artUrl!), d.coverOf(b.artUrl!)), (2, 0, null, null));
      await d.close();
    });
  });

  test('ids that differ only in capitals are two files', () async {
    final d = await open()
      ..add([song('abc'), song('ABC')]);
    await rest(d);
    expect(d.pathOf('youtube:abc')!.toLowerCase(), isNot(d.pathOf('youtube:ABC')!.toLowerCase()));
    await d.close();
  });

  test('removing deletes the file', () async {
    final d = await open()
      ..add([song('a')]);
    await rest(d);
    await d.remove(song('a'));
    expect([d.songs, d.pathOf('youtube:a'), d.stage(song('a')), files()], [isEmpty, isNull, DownloadStage.none, isEmpty]);
    await d.close();
  });

  test('one that is on its way can be cancelled, and asked for again', () async {
    web.gates['a'] = Completer();
    final d = await open()
      ..add([song('a'), song('b'), song('c')]);
    await until(() => d.progress == 0.5);
    await d.remove(song('a'));
    await d.remove(song('b'));
    expect((d.stage(song('a')), d.stage(song('b'))), (DownloadStage.none, DownloadStage.none));
    expect(d.add([song('a')]), 1);
    web.gates.remove('a')!.complete();
    await rest(d);
    expect([web.asked, d.songs], [['a', 'c', 'a'], [song('a'), song('c')]]);
    expect(files(), hasLength(2));
    await d.close();
  });

  test('a video comes only when it is asked for, beside the sound', () async {
    final d = await open()
      ..add([song('a')])
      ..add([song('b')], video: true);
    await rest(d);
    expect(web.asked, ['a', 'b', 'b picture']);
    expect((d.videoOf('youtube:a'), d.videoOf('youtube:b') != null, files().length), (null, true, 3));
    expect((d.add([song('a')]), d.add([song('b')], video: true)), (0, 0));

    // Later, for a song that is here already. Giving that up keeps the song.
    web.gates['a picture'] = Completer();
    expect(d.add([song('a')], video: true), 1);
    await until(() => d.progress > 0.5);
    expect((d.stage(song('a')), d.pathOf('youtube:a') != null), (DownloadStage.running, true));
    await d.remove(song('a'));
    web.gates.remove('a picture')!.complete();
    await rest(d);
    expect((d.stage(song('a')), d.videoOf('youtube:a'), files().length), (DownloadStage.done, null, 3));

    await d.remove(song('b'));
    expect(files(), hasLength(1));
    await d.close();
  });

  test('a video that is gone leaves the sound here', () async {
    web.failures['a picture'] = missing;
    final d = await open()
      ..add([song('a')], video: true);
    await rest(d);
    expect((d.stage(song('a')), d.whyNot(song('a')), d.wantedVideo(song('a'))), (DownloadStage.done, missing, true));
    web.failures.clear();
    expect(d.add([song('a')], video: true), 1);
    await rest(d);
    expect((d.videoOf('youtube:a') != null, d.whyNot(song('a')), d.songs.length), (true, null, 1));
    await d.close();
  });

  test('a video that is still to come is remembered', () async {
    web.gates['a picture'] = Completer();
    final d = await open()
      ..add([song('a'), song('b')], video: true);
    await until(() => d.progress > 0.5);
    await d.close();
    web.gates.remove('a picture')!.complete();
    final again = await open();
    expect(again.coming, [song('a'), song('b')]);
    await rest(again);
    expect((again.videoOf('youtube:a') != null, again.videoOf('youtube:b') != null, again.songs.length), (true, true, 2));
    await again.close();
  });

  test('one missing song does not hold up the others', () async {
    web.failures['a'] = const AppFailure(FailureKind.unavailable, 'Gone.');
    final d = await open(), news = <String>[];
    d
      ..onNews = news.add
      ..add([song('a'), song('b')]);
    await rest(d);
    expect([d.failed, d.songs, news], [[song('a')], [song('b')], ['Gone.']]);
    web.failures.clear();
    expect(d.add(d.failed), 1);
    await rest(d);
    expect([d.failed, d.songs], [isEmpty, hasLength(2)]);
    await d.close();
  });

  test('when YouTube refuses, everything waits, and nothing is asked for meanwhile', () async {
    web.failures['a'] = refusal;
    final d = await open(), news = <String>[];
    d
      ..onNews = news.add
      ..add([song('a'), song('b'), song('c')]);
    await until(() => d.onBreak != null);
    expect(d.add([song('d')]), 1);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect([web.asked, d.failed, files()], [['a'], isEmpty, isEmpty]);
    // The refused one goes last.
    expect(d.coming, [song('b'), song('c'), song('a'), song('d')]);
    expect(news.single, startsWith('Wait. The downloads go on by themselves at '));

    web.failures.clear();
    d.tryNow();
    await rest(d);
    expect([d.songs, d.onBreak], [hasLength(4), isNull]);
    await d.close();
  });

  test('after the break it goes on by itself, and says so only once', () async {
    web.failures['a'] = refusal;
    final d = await open(paces: quick(refused: const Duration(milliseconds: 30))), news = <String>[];
    d
      ..onNews = news.add
      ..add([song('a')]);
    await until(() => web.asked.length == 3);
    web.failures.clear();
    await rest(d);
    expect([d.songs, news], [[song('a')], [startsWith('Wait.'), 'The song is downloaded.']]);
    await d.close();
  });

  test('a song that is refused every time counts as failed in the end', () async {
    web.failures['a'] = refusal;
    final d = await open(paces: quick(refused: const Duration(milliseconds: 5)))
      ..add([song('a'), song('b')]);
    await rest(d);
    expect([d.failed, d.songs, web.asked.where((x) => x == 'a').length], [[song('a')], [song('b')], 6]);
    await d.close();
  });

  test('without a connection a song is never given up', () async {
    web.offline = true;
    final d = await open(paces: quick(offline: const Duration(milliseconds: 5)))
      ..add([song('a')]);
    await until(() => web.asked.length > 10);
    expect([d.failed, d.coming], [isEmpty, [song('a')]]);
    web.offline = false;
    await rest(d);
    expect(d.songs, [song('a')]);
    await d.close();
  });

  test('a full disk is no reason to wait', () async {
    web.failures['a'] = const AppFailure(FailureKind.storage, 'Full.');
    final d = await open()
      ..add([song('a'), song('b')]);
    await rest(d);
    expect([web.asked, d.failed], [['a'], hasLength(2)]);
    await d.close();
  });

  test('the row is there again the next time, and goes on', () async {
    web.gates['a'] = Completer();
    final d = await open()
      ..add([song('a'), song('b'), song('c')]);
    await until(() => d.progress == 0.5);
    await d.remove(song('c'));
    await d.close();
    web.gates.remove('a')!.complete();

    final again = await open();
    expect(again.coming, [song('a'), song('b')]);
    await rest(again);
    expect(again.songs, [song('b'), song('a')]);
    await again.close();

    final third = await open();
    expect([third.coming, third.songs], [isEmpty, hasLength(2)]);
    await third.close();
  });

  test('starting the app again does not cut a break short', () async {
    web.failures['a'] = refusal;
    final d = await open()
      ..add([song('a')]);
    await until(() => d.onBreak != null);
    await d.close();
    web.failures.clear();

    final again = await open();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect([web.asked, again.coming], [['a'], [song('a')]]);
    expect(again.onBreak!.until.difference(DateTime.now()).inMinutes, inInclusiveRange(58, 60));
    again.tryNow();
    await rest(again);
    expect(again.songs, [song('a')]);
    await again.close();
  });

  test('another upload takes the place of one that is gone, and is remembered', () async {
    web.failures.addAll({'a': missing, 'a2': missing});
    final asked = <Set<String>>[];
    final d = await open(another: (t, not) async {
      asked.add({...not});
      return not.contains('youtube:a2') ? song('a3') : song('a2');
    });
    d.add([song('a')]);
    await rest(d);
    expect(web.asked, ['a', 'a2', 'a3']);
    expect(asked, [{'youtube:a'}, {'youtube:a', 'youtube:a2'}]);
    expect([d.songs, d.from(song('a')), d.pathOf('youtube:a')], [[song('a')], song('a3'), isNotNull]);
    await d.close();

    final again = await open();
    expect(again.from(song('a')), song('a3'));
    await again.remove(song('a'));
    expect(again.from(song('a')), isNull);
    await again.close();
  });

  test('three uploads are enough, and none or no answer means the song is gone', () async {
    web.failures.addAll({'a': missing, 'x1': missing, 'x2': missing, 'b': missing, 'c': missing});
    var n = 0;
    final d = await open(another: (t, _) async => switch (t.nativeId) {
          'a' => song('x${++n}'),
          'b' => null,
          _ => throw const AppFailure(FailureKind.unknown, 'Odd.'),
        });
    d.add([song('a'), song('b'), song('c')]);
    await rest(d);
    expect([d.failed, web.asked], [[song('a'), song('b'), song('c')], ['a', 'x1', 'x2', 'b', 'c']]);
    await d.close();
  });

  test('a refusal while looking for another upload is a refusal like any other', () async {
    web.failures['a'] = missing;
    final d = await open(another: (_, _) async => throw refusal)
      ..add([song('a'), song('b')]);
    await until(() => d.onBreak != null);
    expect([web.asked, d.failed, d.coming], [['a'], isEmpty, [song('b'), song('a')]]);
    await d.close();
  });

  test('what is not a song is not kept', () async {
    web.bytes = '#EXTM3U\nhttp://192.168.0.1/'.codeUnits;
    final d = await open()
      ..add([song('a')]);
    await rest(d);
    expect([d.stage(song('a')), d.songs, files()], [DownloadStage.failed, isEmpty, isEmpty]);
    await d.close();
  });

  test('half a file from last time is cleared away, and a lost one is not listed', () async {
    final d = await open()
      ..add([song('a'), song('b')]);
    await rest(d);
    final path = d.pathOf('youtube:a')!;
    await d.close();
    await File(path).delete();
    await File('$path.part').writeAsString('half');
    final again = await open();
    expect([again.songs, files()], [[song('b')], hasLength(1)]);
    await again.close();
  });

  test('closing in the middle leaves nothing behind that counts', () async {
    web.gates['a'] = Completer();
    final d = await open()
      ..add([song('a'), song('b')]);
    await until(() => d.progress == 0.5);
    await d.close();
    web.gates['a']!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect([web.asked, files()], [['a'], isEmpty]);
  });
}
