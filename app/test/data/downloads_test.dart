import 'dart:async';
import 'dart:io';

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

  @override
  Future<void> fetch(String videoId, File to,
      {required void Function(double done) onProgress, required bool Function() stopped}) async {
    asked.add(videoId);
    await to.writeAsBytes(bytes.sublist(0, 5));
    onProgress(0.5);
    await gates[videoId]?.future;
    if (stopped()) return;
    if (failures[videoId] case final f?) throw f;
    await to.writeAsBytes(bytes);
    onProgress(1);
  }
}

void main() {
  late Directory dir;
  late FakeFetcher web;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('phonl_downloads');
    web = FakeFetcher();
  });
  tearDown(() => dir.delete(recursive: true));

  Future<Downloads> open() => Downloads.open(dir: dir, fetcher: web);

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

  List<String> files() => [for (final f in dir.listSync()) if (!f.path.contains('index')) f.path];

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

  test('when YouTube refuses, the rest is not even asked for', () async {
    web.failures['a'] = const AppFailure(FailureKind.rateLimited, 'Wait.');
    final d = await open()
      ..add([song('a'), song('b'), song('c')]);
    await rest(d);
    expect([web.asked, d.failed, files()], [['a'], hasLength(3), isEmpty]);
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
