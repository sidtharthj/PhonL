import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/device/dither.dart';
import 'package:phonl/device/dithered_art.dart';

import '../ui/fakes.dart' show song;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Track of(String cover) => song(1, 'A', 'B', 100, art: cover);
  ArtStore store() => ArtStore(load: (name) => File('test/ui/covers/$name').readAsBytes());

  test('a video, a film in a video, an album and a plain picture are told apart', () async {
    final art = store();
    expect([for (final c in ['video.jpg', 'film.jpg', 'album.jpg', 'dawn.jpg']) await art.kind(of(c))],
        [CoverKind.wide, CoverKind.wide, CoverKind.album, CoverKind.plain]);
    expect(await art.kind(song(2, 'A', 'B', 100)), CoverKind.plain, reason: 'without a cover');
    expect(await art.kind(of('nothing.jpg')), CoverKind.plain, reason: 'one that cannot be read');
  });

  test('no bar is left at the edges of a wide cover or an album', () async {
    final art = store();
    // The darkest tone all the way across, in the outermost rows.
    bool bar(List<int> map, int n) => map.take(n * 2).every((t) => t == 0) || map.skip(map.length - n * 2).every((t) => t == 0);
    for (final c in ['video.jpg', 'film.jpg']) {
      final map = await art.tones(of(c), 128, 80);
      expect((map.length, bar(map, 128)), (128 * 80, false), reason: c);
    }
    final album = await art.tones(of('album.jpg'), 96);
    expect((album.length, bar(album, 96)), (96 * 96, false));
    // Where a square is wanted, a video stays as it was, or too much of its sides would be gone.
    expect(bar(await art.tones(of('video.jpg'), 96), 96), isTrue);
  });

  test('the dots of a wide cover are whole pixels and stay within the frame', () {
    for (final size in const [Size(152, 96), Size(120, 88), Size(290, 230), Size(700, 400)]) {
      for (final scale in const [1.0, 1.25, 2.0, 2.75]) {
        final g = wideGrid(size, scale), dot = g.size.width * scale / g.cells;
        expect(dot, closeTo(dot.roundToDouble(), 0.001));
        expect(g.size.height * scale / g.rows, closeTo(dot, 0.001));
        expect(g.size.width <= size.width + 0.001 && g.size.height <= size.height + 0.001, isTrue);
        expect(g.size.width > size.width * 0.9, isTrue, reason: '$size at $scale gives ${g.size}');
      }
    }
  });
}
