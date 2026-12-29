// Downloads one real song the way the app does, into a folder that is deleted afterwards, and looks for another upload of
// a well-known one. Prints what comes of both.
// YouTube changes how it hands out songs now and then, which no test with kept answers can notice.
//   flutter test tool/download_check.dart [--dart-define=SONG=<video id>]
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/bring/other_uploads.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/data/downloads.dart';
import 'package:phonl/source/youtube_source.dart';
import 'package:phonl/source/yt_dlp.dart';

const _song = String.fromEnvironment('SONG', defaultValue: 'jNQXAC9IVRw');

void main() {
  test('find another upload', timeout: const Timeout(Duration(seconds: 60)), () async {
    HttpOverrides.global = null;
    const own = Track(
        id: 'youtube:dQw4w9WgXcQ',
        title: 'Rick Astley - Never Gonna Give You Up (Official Video) (4K Remaster)',
        artist: 'Rick Astley',
        duration: Duration(seconds: 213));
    final music = YouTubeSource();
    try {
      final other = await OtherUploads(music).of(own, {own.id});
      // ignore: avoid_print
      print('CHECK another upload: ${other?.id} | ${other?.title} | ${other?.artist} | ${other?.duration.inSeconds}s');
    } catch (e) {
      // ignore: avoid_print
      print('CHECK another upload: $e');
    } finally {
      music.close();
    }
  });

  test('download it', timeout: const Timeout(Duration(seconds: 90)), () async {
    HttpOverrides.global = null;
    // ignore: avoid_print
    void say(String s) => print('CHECK $s');
    final dir = await Directory.systemTemp.createTemp('phonl_download_check'), clock = Stopwatch()..start();
    final d = await Downloads.open(dir: dir, fetcher: YtDlpFetcher(systemYtDlp(() async => Directory('${dir.path}/tools'))!));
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
