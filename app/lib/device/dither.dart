/// Reduces a picture to four tones with an ordered pattern. Pure functions, run in an isolate.
library;

import 'dart:math' as math;
import 'dart:typed_data';

const _bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];

/// [luma] is rows of [n] values, 0..255. Returns as many tone numbers, 0 darkest to 3 lightest.
Uint8List ditherLuma(Uint8List luma, int n) {
  final rows = luma.length ~/ n;
  // Stretch contrast so dull covers still use all four tones.
  final hist = Uint32List(256);
  for (final v in luma) {
    hist[v]++;
  }
  int percentile(double p) {
    var left = (luma.length * p).round();
    for (var i = 0; i < 256; i++) {
      left -= hist[i];
      if (left <= 0) return i;
    }
    return 255;
  }

  final lo = percentile(0.02), hi = percentile(0.98);
  // Nearly flat pictures are left alone; stretching them would only amplify noise.
  final flat = hi - lo < 24;
  final out = Uint8List(n * rows);
  for (var y = 0; y < rows; y++) {
    for (var x = 0; x < n; x++) {
      final v = luma[y * n + x];
      final t = (flat ? v / 255 : (v - lo) / (hi - lo)).clamp(0.0, 1.0);
      final threshold = (_bayer[(y & 3) * 4 + (x & 3)] + 0.5) / 16;
      final scaled = t * 3;
      final base = scaled.floor();
      out[y * n + x] = math.min(3, base + (scaled - base > threshold ? 1 : 0));
    }
  }
  return out;
}

/// Centre-crops [w] x [h] RGBA to n*rows and dithers it.
Uint8List ditherRgba((Uint8List rgba, int w, int h, int n, int rows) a) {
  final (rgba, w, h, n, rows) = a;
  final ox = (w - n) ~/ 2, oy = (h - rows) ~/ 2;
  final luma = Uint8List(n * rows);
  for (var y = 0; y < rows; y++) {
    for (var x = 0; x < n; x++) {
      final i = ((y + oy).clamp(0, h - 1) * w + (x + ox).clamp(0, w - 1)) * 4;
      luma[y * n + x] = (rgba[i] * 0.299 + rgba[i + 1] * 0.587 + rgba[i + 2] * 0.114).round();
    }
  }
  return ditherLuma(luma, n);
}

/// How a picture fills its frame. YouTube puts everything that is not 4 to 3 between black bars, above and below.
enum CoverKind {
  /// To the edges.
  plain,

  /// Between the bars is a square one with plain color to its left and right: the cover of an album.
  album,

  /// Between the bars is one of 16 to 9, from a video.
  wide,
}

/// The kind, and how much of the height the picture takes without its bars. A film in a video has bars of its own.
({CoverKind kind, double inner}) coverShape((Uint8List rgba, int w, int h) a) {
  final (rgba, w, h) = a;
  const plain = (kind: CoverKind.plain, inner: 1.0);
  if ((w * 3 - h * 4).abs() > h ~/ 4) return plain;
  double at(int x, int y) {
    final i = (y * w + x) * 4;
    return rgba[i] * 0.299 + rgba[i + 1] * 0.587 + rgba[i + 2] * 0.114;
  }

  // The bars are an eighth of the height each. Their edge is left out, as shrinking blurs it.
  final bar = h ~/ 8 - 1;
  bool dark(int y) {
    for (var x = 0; x < w; x++) {
      if (at(x, y) > 24 || at(x, h - 1 - y) > 24) return false;
    }
    return true;
  }

  if (bar < 1) return plain;
  for (var y = 0; y < bar; y++) {
    if (!dark(y)) return plain;
  }
  // The square is three quarters of the height, so this much is left on each side of it, less its blurred edge.
  final side = (w - h * 3 ~/ 4) ~/ 2 - 2, top = h ~/ 8 + 2;
  double busy(int from, int to) {
    var sum = 0.0, count = 0;
    for (var y = top; y < h - top; y++) {
      for (var x = from; x < to; x++, count++) {
        sum += (at(x, y) - at(x, y + 1)).abs();
      }
    }
    return count == 0 ? 0 : sum / count;
  }

  if (busy(1, side) < 0.5 && busy(w - side, w - 1) < 0.5) return (kind: CoverKind.album, inner: 0.75);
  // No film is wider than this; more is a dark scene.
  var more = h ~/ 8;
  while (more < h * 0.24 && dark(more)) {
    more++;
  }
  return (kind: CoverKind.wide, inner: more <= h ~/ 8 + 1 || more >= h * 0.24 ? 0.75 : 1 - 2 * (more + 1) / h);
}

/// A cover drawn from a number, for songs that have none. The same song always gets the same picture.
Uint8List drawnCover((int seed, int n) a) {
  final (seed, n) = a;
  final r = math.Random(seed);
  final kind = seed % 4;
  final p = [for (var i = 0; i < 6; i++) r.nextDouble()];
  final luma = Uint8List(n * n);
  for (var iy = 0; iy < n; iy++) {
    for (var ix = 0; ix < n; ix++) {
      final x = (ix + 0.5) / n, y = (iy + 0.5) / n;
      double v;
      switch (kind) {
        case 0: // sun over water
          final cx = 0.3 + p[0] * 0.4, cy = 0.36 + p[1] * 0.1, horizon = 0.62;
          final d = math.sqrt(math.pow(x - cx, 2) + math.pow(y - cy, 2));
          if (y > horizon) {
            final depth = (y - horizon) / (1 - horizon);
            final glint = math.exp(-math.pow((x - cx) / (0.08 + depth * 0.2), 2));
            v = 0.12 + 0.75 * glint * (math.sin(math.pow(depth, 0.6) * 34 + math.sin(x * 9 + p[2] * 6)) > 0 ? 1 : 0.15);
          } else {
            v = d < 0.2 + p[3] * 0.05 ? 1 : 0.75 - y * 0.75;
          }
        case 1: // hills
          v = 0.95 - y * 0.35;
          for (var k = 0; k < 4; k++) {
            final ridge = 0.34 + k * 0.16 +
                0.07 * math.sin(x * (4 + k + p[k] * 5) + p[k] * 9) +
                0.03 * math.sin(x * 13 + k * 2 + p[5] * 9);
            if (y > ridge) v = 0.68 - k * 0.2 + (y - ridge) * 0.35;
          }
        case 2: // rings
          final cx = 0.2 + p[0] * 0.6, cy = 0.2 + p[1] * 0.6;
          final d = math.sqrt(math.pow(x - cx, 2) + math.pow(y - cy, 2));
          v = 0.5 + 0.5 * math.sin(d * (22 + p[2] * 14)) * (1 - d * 0.5);
          if (d < 0.07) v = 1;
        default: // folded paper
          final a = (x * math.cos(p[0] * 3) + y * math.sin(p[0] * 3) + 1) * (3 + p[1] * 2);
          final b = (x * math.sin(p[2] * 3) - y * math.cos(p[2] * 3) + 1) * (3 + p[3] * 2);
          final fa = a - a.floor(), fb = b - b.floor();
          v = (a.floor() + b.floor()).isEven ? 0.15 + fa * 0.6 : 0.95 - fb * 0.5;
      }
      luma[iy * n + ix] = (v.clamp(0.0, 1.0) * 255).round();
    }
  }
  return ditherLuma(luma, n);
}

/// A stable number for a string; String.hashCode may change between runs.
int stableSeed(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0x7fffffff;
  }
  return h;
}
