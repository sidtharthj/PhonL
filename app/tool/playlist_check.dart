// Opens real YouTube playlists by their links, as "YouTube link" does, and prints what comes of them. YouTube changes these
// pages now and then, which no test with kept answers can notice.
//   flutter test tool/playlist_check.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/source/youtube_source.dart';

const _links = {
  'https://www.youtube.com/playlist?list=PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI': 'more than one page',
  'https://music.youtube.com/playlist?list=PL4fGSI1pDJn6puJdseH2Rt9sMvt9E2M4i&si=x': 'from YouTube Music',
  'https://www.youtube.com/playlist?list=${String.fromEnvironment('ALBUM', defaultValue: 'OLAK5uy_none')}': 'an album',
  'https://www.youtube.com/playlist?list=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf': 'a short one',
  'https://www.youtube.com/playlist?list=PLxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx': 'none, or private',
};

void main() {
  test('open them', timeout: const Timeout(Duration(minutes: 3)), () async {
    HttpOverrides.global = null;
    final source = YouTubeSource();
    for (final e in _links.entries) {
      try {
        final got = await source.openLink(e.key), t = got.tracks;
        // ignore: avoid_print
        print('CHECK ${e.value}: ${got.title}, ${t.length} songs, first ${t.first.title} | ${t.first.artist} | ${t.first.duration.inSeconds}s, '
            'last ${t.last.title} | ${t.last.artist}, without artist ${t.where((x) => x.artist == 'Unknown artist').length}');
      } catch (x) {
        // ignore: avoid_print
        print('CHECK ${e.value}: $x');
      }
      await Future<void>.delayed(const Duration(seconds: 5));
    }
  });
}
