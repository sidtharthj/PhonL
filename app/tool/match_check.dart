// Looks for a few well-known songs on the real YouTube, as bringing in a playlist does, and prints what it would take.
//   flutter test tool/match_check.dart
//   flutter test tool/match_check.dart --dart-define=SET=covers
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:phonl/bring/finder.dart';
import 'package:phonl/bring/wanted.dart';
import 'package:phonl/source/youtube_source.dart';

WantedSong _s(String title, String artist, int seconds, [String? isrc]) =>
    WantedSong(title: title, artist: artist, duration: Duration(seconds: seconds), isrc: isrc);

final _sets = {
  'known': [
    _s('夜に駆ける', 'YOASOBI', 261),
    _s('Creep - Acoustic', 'Radiohead', 259),
    _s('Do I Wanna Know?', 'Arctic Monkeys', 272, 'GBCEL1300362'),
    _s('No Role Modelz', 'J. Cole', 293),
    const WantedSong(title: 'Numb', artist: 'Linkin Park'),
    const WantedSong(videoId: 'dQw4w9WgXcQ'),
    const WantedSong(videoId: 'aaaaaaaaaaa'),
  ],
  // Songs with more covers than most.
  'covers': [
    _s('Don\'t say "lazy"', '桜高軽音部, 平沢唯(CV:豊崎愛生)', 264),
    _s('Don\'t say "lazy"', '放課後ティータイム', 264),
    _s('Cagayake!GIRLS', '桜高軽音部', 250),
    _s('ブルーバード', 'Ikimonogakari', 218),
    _s('アイドル', 'YOASOBI', 213),
  ],
  // Whose concerts YouTube shows before the recording.
  'concerts': [
    _s('踊り子', 'Vaundy', 229),
    _s('怪獣の花唄', 'Vaundy', 225),
    _s('Numb', 'Linkin Park', 185),
    _s('Fix You', 'Coldplay', 295),
  ],
  // As Spotify tells them, with the number of the recording.
  'numbers': [
    _s('ふわふわ時間', '放課後ティータイム', 236, 'JPPC00901883'),
    _s('NO, Thank You!', '放課後ティータイム', 257, 'JPPC01001323'),
    _s('アイドル', 'YOASOBI', 211, 'JPP302300157'),
    _s('ブルーバード', 'Ikimonogakari', 217, 'JPES00801041'),
    _s('Creep', 'Radiohead', 238, 'GBAYE9200070'),
  ],
};

void main() {
  test('find them', timeout: const Timeout(Duration(minutes: 4)), () async {
    HttpOverrides.global = null;
    final f = SongFinder(
      WantedList(title: '', songs: _sets[const String.fromEnvironment('SET', defaultValue: 'known')]!),
      YouTubeSource(),
    );
    final watch = Stopwatch()..start();
    f.start();
    while (f.working) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    for (var i = 0; i < f.total; i++) {
      final m = f.matchOf(i), t = m?.track;
      // Whether the player of this app may play it.
      final open = t == null
          ? null
          : (await http.get(Uri.https('www.youtube.com', '/oembed', {'url': t.link!, 'format': 'json'}))).statusCode;
      // ignore: avoid_print
      print('CHECK ${f.stateOf(i).name.padRight(8)} ${f.list.songs[i].words}  =>  '
          '${t == null ? '-' : '${t.title} | ${t.artist} | ${t.duration.inSeconds}s | label: ${t.credits != null} | $open'}');
      for (final o in (m?.others ?? const []).skip(1).take(2)) {
        // ignore: avoid_print
        print('CHECK            then ${o.title} | ${o.artist} | ${o.duration.inSeconds}s');
      }
    }
    // ignore: avoid_print
    print('CHECK ${f.done} of ${f.total} in ${watch.elapsed.inSeconds} s, trouble: ${f.trouble}');
  });
}
