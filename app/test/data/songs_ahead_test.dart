import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/data/downloads.dart';
import 'package:phonl/data/songs_ahead.dart';

Track song(String id) => Track(id: 'youtube:${id.padRight(11, '_')}', title: id, artist: '', duration: Duration.zero);

/// Writes the beginning of an MP4 file, or does what [trouble] says.
class FakeFetcher implements SongFetcher {
  final asked = <String>[];
  AppFailure? trouble;
  Completer<void>? hold;

  @override
  Future<void> fetch(String videoId, File to,
      {required void Function(double done) onProgress, required bool Function() stopped, bool picture = false}) async {
    asked.add(videoId.replaceAll('_', ''));
    await hold?.future;
    if (stopped()) return;
    if (trouble case final f?) throw f;
    await to.writeAsBytes([0, 0, 0, 24, ...'ftypM4A '.codeUnits, ...List.filled(200, 0)]);
  }
}

void main() {
  late Directory dir;
  late FakeFetcher fetcher;
  late SongsAhead ahead;
  var better = false;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('phonl_ahead');
    fetcher = FakeFetcher();
    ahead = SongsAhead(dir: Directory('${dir.path}/ahead'), fetcher: fetcher, settle: const Duration(milliseconds: 30), haste: const Duration(milliseconds: 30), keep: 3, better: () => better);
  });
  tearDown(() async {
    ahead.close();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await dir.delete(recursive: true);
  });
  Future<void> until(bool Function() x) async {
    for (var i = 0; i < 200 && !x(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(x(), isTrue);
  }

  final a = song('a'), b = song('b'), c = song('c');

  test('this song and the next come one after the other, and only once', () async {
    ahead.want([a, b]);
    expect(fetcher.asked, isEmpty, reason: 'the user may still be choosing');
    await until(() => ahead.pathOf(b.id) != null);
    ahead.want([b, a]);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(fetcher.asked, ['a', 'b']);
  });

  test('songs that are skipped are not fetched', () async {
    ahead
      ..want([a])
      ..want([b])
      ..want([c]);
    await until(() => ahead.pathOf(c.id) != null);
    expect(fetcher.asked, ['c']);
  });

  test('one that is asked for comes first, and a wish that has passed is dropped on the way', () async {
    fetcher.hold = Completer();
    ahead.want([a, b]);
    await until(() => fetcher.asked.isNotEmpty);
    final got = ahead.get(c);
    ahead.want([b]);
    fetcher.hold!.complete();
    expect(await got, ahead.pathOf(c.id));
    await until(() => ahead.pathOf(b.id) != null);
    expect((fetcher.asked.join(), ahead.pathOf(a.id)), ('acb', null));
  });

  test('of several songs chosen in a hurry only the last is fetched', () async {
    ahead.get(song('x')).ignore();
    await until(() => fetcher.asked.length == 1);
    final b1 = ahead.get(b), late = expectLater(b1, throwsA(isA<AppFailure>()));
    expect(await ahead.get(c), isNotEmpty);
    await late;
    expect(fetcher.asked, ['x', 'c']);
  });

  test('each size has its own file, and a video is never taken for the sound', () async {
    final small = await ahead.get(a);
    better = true;
    expect(ahead.pathOf(a.id), isNull);
    expect(await ahead.get(a), isNot(small));
    better = false;
    expect(ahead.pathOf(a.id), small);
    await ahead.fetch(a.nativeId, File('${dir.path}/v'), picture: true, onProgress: (_) {}, stopped: () => false);
    expect(fetcher.asked, ['a', 'a', 'a']);
  });

  test('after a refusal nothing more is asked for', () async {
    fetcher.trouble = const AppFailure(FailureKind.needsVerification, 'Robot check.');
    await expectLater(ahead.get(a), throwsA(isA<AppFailure>()));
    await expectLater(ahead.get(b), throwsA(isA<AppFailure>()));
    ahead.want([c]);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(fetcher.asked, ['a']);
  });

  test('without a connection it does not try again and again', () async {
    fetcher.trouble = const AppFailure(FailureKind.offline, 'No connection.');
    ahead.want([a, b]);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(fetcher.asked, ['a']);
    fetcher.trouble = null;
    expect(await ahead.get(a), isNotEmpty);
  });

  test('only the last ones are kept', () async {
    for (final n in ['a', 'b', 'c', 'd', 'e']) {
      await ahead.get(song(n));
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    await until(() => Directory('${dir.path}/ahead').listSync().length == 3);
    expect((ahead.pathOf(a.id), ahead.pathOf(song('e').id) != null), (null, true));
  });

  test('a download takes what is here already', () async {
    await ahead.get(a);
    final to = File('${dir.path}/download');
    await ahead.fetch(a.nativeId, to, onProgress: (_) {}, stopped: () => false);
    await ahead.fetch(b.nativeId, to, onProgress: (_) {}, stopped: () => false);
    expect((fetcher.asked.join(), to.lengthSync()), ('ab', 212));
  });
}
