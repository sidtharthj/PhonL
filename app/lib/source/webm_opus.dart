/// YouTube puts Opus sound into WebM files, which PhonL's player on Windows does not open. Here the very same sound moves
/// into an Ogg file, which all of them do. Nothing is decoded, so nothing is lost.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

Future<bool> isWebm(File file) async {
  final raf = await file.open();
  try {
    return listEquals(await raf.read(4), const [0x1a, 0x45, 0xdf, 0xa3]);
  } finally {
    await raf.close();
  }
}

/// Throws [FormatException] when [from] is damaged or holds something else, and [FileSystemException].
Future<void> oggFromWebm(File from, File to) {
  final a = from.path, b = to.path;
  // Long recordings take a moment, which the screen must not notice.
  return Isolate.run(() => _convert(a, b));
}

void _convert(String from, String to) {
  final reader = _Reader(File(from).openSync());
  try {
    final out = File(to).openSync(mode: FileMode.write);
    try {
      final ogg = _Ogg(out);
      _read(reader, ogg);
      ogg.finish();
    } finally {
      out.closeSync();
    }
  } finally {
    reader.file.closeSync();
  }
}

/// WebM is a tree. The branches on the way to the sound are entered, all others skipped, so that where one ends does not
/// matter, which some files do not tell.
void _read(_Reader r, _Ogg ogg) {
  const segment = 0x18538067, cluster = 0x1f43b675, tracks = 0x1654ae6b, track = 0xae, group = 0xa0;
  const private = 0x63a2, simpleBlock = 0xa3, block = 0xa1, discard = 0x75a2;
  while (!r.atEnd) {
    final id = r.number(keepMark: true), size = r.number();
    switch (id) {
      case segment || cluster || tracks || track || group:
        break;
      case private:
        ogg.begin(r.bytes(size));
      case simpleBlock || block:
        final data = r.bytes(size);
        // The number of the track, two bytes of time, and the flags.
        final at = _length(data.isEmpty ? 0 : data[0]) + 3;
        if (data.length <= at || data[at - 1] & 0x06 != 0) throw const FormatException('an unknown kind of block');
        ogg.add(Uint8List.sublistView(data, at));
      case discard:
        var ns = 0;
        for (final b in r.bytes(size)) {
          ns = ns << 8 | b;
        }
        ogg.surplus = (ns * 48 / 1000000).round();
      default:
        r.skip(size);
    }
  }
}

/// How many bytes a number takes, from its first one.
int _length(int first) {
  if (first == 0) throw const FormatException('not a number');
  return 9 - first.bitLength;
}

class _Reader {
  _Reader(this.file) : _size = file.lengthSync();
  final RandomAccessFile file;
  final int _size;
  var _buffer = Uint8List(0);
  int _start = 0, _at = 0;

  bool get atEnd => _start + _at >= _size;

  Uint8List bytes(int n) {
    if (n < 0 || n > 1 << 20 || _start + _at + n > _size) throw const FormatException('the file is not whole');
    if (_at + n > _buffer.length) {
      _start += _at;
      _at = 0;
      file.setPositionSync(_start);
      _buffer = file.readSync(n > 1 << 16 ? n : 1 << 16);
      if (_buffer.length < n) throw const FormatException('the file is not whole');
    }
    return Uint8List.sublistView(_buffer, _at, _at += n);
  }

  void skip(int n) {
    if (n < 0 || _start + _at + n > _size) throw const FormatException('the file is not whole');
    _start += _at + n;
    _at = 0;
    _buffer = Uint8List(0);
  }

  int number({bool keepMark = false}) {
    final first = bytes(1)[0], more = _length(first) - 1;
    var n = keepMark ? first : first & (0x7f >> more);
    for (final b in bytes(more)) {
      n = n << 8 | b;
    }
    return n;
  }
}

class _Ogg {
  _Ogg(this._out);
  final RandomAccessFile _out;

  /// Samples at the very end that are only filling.
  int surplus = 0;

  bool _begun = false;
  int _page = 0, _samples = 0, _fresh = 0;
  final _sizes = <int>[], _data = BytesBuilder(copy: false);

  void begin(Uint8List head) {
    if (_begun || head.length < 19 || String.fromCharCodes(head, 0, 8) != 'OpusHead') {
      throw const FormatException('no Opus sound');
    }
    _begun = true;
    _put(head);
    _write(2, 0);
    // Who made it, and no comments.
    _put(Uint8List.fromList([...'OpusTags'.codeUnits, 5, 0, 0, 0, ...'PhonL'.codeUnits, 0, 0, 0, 0]));
    _write(0, 0);
  }

  void add(Uint8List packet) {
    if (!_begun) throw const FormatException('no Opus sound');
    // About a second on each page, and the last one stays until it is known to be the last.
    if (_fresh >= 48000 || _sizes.length + packet.length ~/ 255 + 1 > 255) _write(0, _samples);
    _put(packet);
    final n = _samplesIn(packet);
    _samples += n;
    _fresh += n;
  }

  void finish() {
    if (_samples == 0) throw const FormatException('no Opus sound');
    _write(4, _samples - surplus.clamp(0, _fresh));
  }

  void _put(Uint8List packet) {
    for (var left = packet.length; left >= 0; left -= 255) {
      _sizes.add(left < 255 ? left : 255);
    }
    if (_sizes.length > 255) throw const FormatException('too long a packet');
    _data.add(Uint8List.fromList(packet));
  }

  void _write(int kind, int samples) {
    final data = _data.takeBytes(), page = Uint8List(27 + _sizes.length + data.length);
    page
      ..setAll(0, 'OggS'.codeUnits)
      ..[5] = kind
      ..setAll(27, _sizes)
      ..setAll(27 + _sizes.length, data);
    page[26] = _sizes.length;
    final view = ByteData.sublistView(page)
      ..setUint64(6, samples, Endian.little)
      ..setUint32(14, 1, Endian.little)
      ..setUint32(18, _page++, Endian.little);
    view.setUint32(22, oggSum(page), Endian.little);
    _out.writeFromSync(page);
    _sizes.clear();
    _fresh = 0;
  }
}

/// How long [packet] sounds, in samples of which there are 48000 in a second. Its first byte says so.
int _samplesIn(Uint8List packet) {
  if (packet.isEmpty) throw const FormatException('an empty packet');
  final kind = packet[0] >> 3, one = switch (kind) {
    < 12 => const [480, 960, 1920, 2880][kind & 3],
    < 16 => kind.isOdd ? 960 : 480,
    _ => 120 << (kind & 3),
  };
  return one *
      switch (packet[0] & 3) {
        0 => 1,
        1 || 2 => 2,
        _ => packet.length < 2 ? throw const FormatException('half a packet') : packet[1] & 63,
      };
}

final _table = [
  for (var i = 0; i < 256; i++)
    Iterable<int>.generate(8).fold(i << 24, (r, _) => (r & 0x80000000 != 0 ? r << 1 ^ 0x04c11db7 : r << 1) & 0xffffffff),
];

/// Ogg's own kind of checksum, of a page whose place for it is empty.
@visibleForTesting
int oggSum(Uint8List page) {
  var sum = 0;
  for (final b in page) {
    sum = (sum << 8 ^ _table[sum >> 24 & 0xff ^ b]) & 0xffffffff;
  }
  return sum;
}
