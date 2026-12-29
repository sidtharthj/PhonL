import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/data/file_tags.dart' show isSong;
import 'package:phonl/source/webm_opus.dart';

List<int> size(int n) => [0x10 | n >> 24, n >> 16 & 255, n >> 8 & 255, n & 255];
List<int> node(List<int> id, List<int> data) => [...id, ...size(data.length), ...data];

/// The whole of it as long as nobody knows.
List<int> open(List<int> id, List<int> data) => [...id, 0x01, 255, 255, 255, 255, 255, 255, 255, ...data];

final head = [...'OpusHead'.codeUnits, 1, 2, 0x38, 0x01, 0x80, 0xbb, 0, 0, 0, 0, 0];

/// 20 milliseconds of sound, 960 samples, told apart by [n].
List<int> packet(int n, [int length = 160]) => [0xfc, n & 255, ...List.filled(length - 2, 7)];

List<int> webm(List<List<int>> packets, {List<int> last = const [], int flags = 0x80}) => [
      ...node([0x1a, 0x45, 0xdf, 0xa3], [1, 2, 3]),
      ...open([0x18, 0x53, 0x80, 0x67], [
        ...node([0x11, 0x4d, 0x9b, 0x74], List.filled(70000, 9)),
        ...node([0x16, 0x54, 0xae, 0x6b], node([0xae], [...node([0xd7], [1]), ...node([0x63, 0xa2], head)])),
        ...open([0x1f, 0x43, 0xb6, 0x75], [
          ...node([0xe7], [0]),
          for (final p in packets) ...node([0xa3], [0x81, 0, 0, flags, ...p]),
          ...last,
        ]),
      ]),
    ];

typedef Page = ({int kind, int samples, int number, List<int> sizes, Uint8List data});

/// Read back by the book, checksums included.
List<Page> pages(Uint8List ogg) {
  final all = <Page>[];
  for (var at = 0; at < ogg.length;) {
    expect(String.fromCharCodes(ogg, at, at + 4), 'OggS');
    final view = ByteData.sublistView(ogg, at), n = ogg[at + 26], sizes = ogg.sublist(at + 27, at + 27 + n);
    final length = sizes.fold(0, (a, b) => a + b), end = at + 27 + n + length;
    final page = Uint8List.fromList(ogg.sublist(at, end))..fillRange(22, 26, 0);
    expect(oggSum(page), view.getUint32(22, Endian.little));
    all.add((
      kind: ogg[at + 5],
      samples: view.getUint64(6, Endian.little),
      number: view.getUint32(18, Endian.little),
      sizes: sizes,
      data: ogg.sublist(end - length, end),
    ));
    at = end;
  }
  return all;
}

void main() {
  late Directory dir;
  late File from, to;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('phonl_opus');
    from = File('${dir.path}/a.webm');
    to = File('${dir.path}/a.ogg');
  });
  tearDown(() => dir.delete(recursive: true));

  Future<List<Page>> convert(List<int> bytes) async {
    await from.writeAsBytes(bytes);
    await oggFromWebm(from, to);
    return pages(await to.readAsBytes());
  }

  test('the checksum is the one Ogg asks for', () {
    // Worked out by libogg's own table: the first entries of it.
    expect([for (final b in [1, 2, 255]) oggSum(Uint8List.fromList([b]))], [0x04c11db7, 0x09823b6e, 0xb1f740b4]);
  });

  test('the sound moves over as it is, a second on each page', () async {
    final sent = [for (var i = 0; i < 120; i++) packet(i, i == 7 ? 255 : 160 + i * 3)];
    final got = await convert(webm(sent));
    expect(got.first.data, head);
    expect([for (final p in got) p.kind], [2, 0, 0, 0, 4]);
    expect([for (final p in got) p.number], [0, 1, 2, 3, 4]);
    expect([for (final p in got) p.samples], [0, 0, 48000, 96000, 115200]);
    expect([for (final p in got.skip(2)) ...p.data], [for (final p in sent) ...p]);
    // A packet ends with the first size below 255.
    expect([for (final p in got.skip(2)) ...p.sizes].where((s) => s < 255), hasLength(120));
    expect(await isWebm(from) && !await isWebm(to) && await isSong(to), isTrue);
  });

  test('filling at the end is not played', () async {
    final end = node([0xa0], [...node([0xa1], [0x81, 0, 0, 0, ...packet(9)]), ...node([0x75, 0xa2], [0x98, 0x96, 0x80])]); // 10 ms
    expect((await convert(webm([packet(1)], last: end))).last.samples, 960 * 2 - 480);
  });

  test('anything else is turned down', () async {
    final whole = webm([packet(1), packet(2)]);
    for (final bad in [
      whole.sublist(0, whole.length - 20),
      whole.sublist(0, 200),
      webm([]),
      webm([packet(1)], flags: 0x02),
      [0x1a, 0x45, 0xdf, 0xa3, 0, 0, 0, 0],
    ]) {
      await expectLater(convert(bad), throwsFormatException);
    }
  });

  test('a real one, when there is one', () async {
    final real = Platform.environment['PHONL_WEBM'];
    if (real == null) return;
    await oggFromWebm(File(real), File('$real.ogg'));
    pages(await File('$real.ogg').readAsBytes());
  });
}
