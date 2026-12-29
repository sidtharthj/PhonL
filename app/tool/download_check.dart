// Downloads one real song the way the app does, into a folder that is deleted afterwards, and prints what comes of it.
// YouTube changes how it hands out songs now and then, which no test with kept answers can notice.
//   flutter test tool/download_check.dart [--dart-define=SONG=<video id>]
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/data/downloads.dart';
import 'package:phonl/source/youtube_fetcher.dart';

const _song = String.fromEnvironment('SONG', defaultValue: 'jNQXAC9IVRw');

void main() {
  test('download it', timeout: const Timeout(Duration(seconds: 90)), () async {
    HttpOverrides.global = null;
    // ignore: avoid_print
    void say(String s) => print('CHECK $s');
    final dir = await Directory.systemTemp.createTemp('phonl_download_check'), clock = Stopwatch()..start();
    final d = await Downloads.open(dir: dir, fetcher: YouTubeFetcher());
    const t = Track(id: 'youtube:$_song', title: 'Check', artist: 'Check', duration: Duration(seconds: 1));
    try {
      String? news;
      d
        ..onNews = ((s) => news = s)
        ..add([t]);
      while (news == null && clock.elapsed < const Duration(seconds: 75)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final path = d.pathOf(t.id);
      say('$_song: ${d.stage(t).name} after ${clock.elapsedMilliseconds} ms, ${path == null ? 0 : await File(path).length()} bytes. $news');
    } finally {
      await d.close();
      await dir.delete(recursive: true);
    }
  });
}
