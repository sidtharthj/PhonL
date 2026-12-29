import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/source/yt_dlp.dart';

import 'webm_opus_test.dart' show packet, webm;

const id = 'abcdefghijk';
const robot = "ERROR: [youtube] $id: Sign in to confirm you're not a bot.";

/// Answers each run with the next of [troubles]; null writes the song.
class FakeYtDlp implements YtDlp {
  FakeYtDlp(this.troubles, {this.newer = false});
  final List<String?> troubles;
  final bool newer;
  List<int> song = 'song'.codeUnits;
  final asked = <bool>[], runs = <List<String>>[];

  @override
  Future<bool> prepare({bool newer = false}) async {
    asked.add(newer);
    return newer && this.newer;
  }

  @override
  Future<String?> run(List<String> args, {required void Function(String line) onLine, required bool Function() stopped}) async {
    runs.add(args);
    final trouble = troubles.removeAt(0), to = File(args[args.indexOf('--output') + 1].replaceAll('%%', '%'));
    await to.writeAsBytes(trouble == null ? song : 'half'.codeUnits);
    onLine('[info] something else');
    onLine('PHONL 50 200');
    return trouble;
  }
}

Matcher failsWith(FailureKind kind) => throwsA(isA<AppFailure>().having((f) => f.kind, 'kind', kind));

void main() {
  late Directory dir;
  late File to;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('phonl_ytdlp');
    to = File('${dir.path}/100% song.part');
  });
  tearDown(() => dir.delete(recursive: true));

  group('a song', () {
    Future<List<double>> fetch(FakeYtDlp tool, {bool Function()? stopped, String video = id}) async {
      final seen = <double>[];
      await YtDlpFetcher(tool).fetch(video, to, onProgress: seen.add, stopped: stopped ?? () => false);
      return seen;
    }

    test('arrives under its own name, and says how far it is', () async {
      final tool = FakeYtDlp([null]);
      expect(await fetch(tool), [0.25]);
      expect(await to.readAsString(), 'song');
      expect(dir.listSync(), hasLength(1));
      expect(tool.runs.single.last, 'https://www.youtube.com/watch?v=$id');
      expect(tool.asked, [false]);
    });

    test('comes small unless asked otherwise, and never with a picture unless that is asked for', () async {
      String format(FakeYtDlp tool) => tool.runs.single[tool.runs.single.indexOf('--format') + 1];
      for (final better in [false, true]) {
        final tool = FakeYtDlp([null]);
        await YtDlpFetcher(tool, better: () => better).fetch(id, to, onProgress: (_) {}, stopped: () => false);
        expect(format(tool), YtDlpFetcher.soundFormat(better: better));
        expect((format(tool).startsWith('bestaudio[acodec=opus]'), format(tool).contains('abr<=100')), (true, !better));
        expect(format(tool), isNot(contains('video')));
      }
      final tool = FakeYtDlp([null]);
      await YtDlpFetcher(tool).fetch(id, to, picture: true, onProgress: (_) {}, stopped: () => false);
      expect(format(tool), YtDlpFetcher.pictureFormat);
    });

    test('in a WebM file is moved into an Ogg file, or turned down when it is damaged', () async {
      await fetch(FakeYtDlp([null])..song = webm([packet(1), packet(2)]));
      expect(String.fromCharCodes(await to.readAsBytes(), 0, 4), 'OggS');
      expect(dir.listSync(), hasLength(1));
      await to.delete();
      await expectLater(fetch(FakeYtDlp([null])..song = webm([packet(1)]).sublist(0, 90)), failsWith(FailureKind.unavailable));
      expect(dir.listSync(), isEmpty);
    });

    test('is tried once more at once when the connection broke off, and only once', () async {
      const broken = 'ERROR: [youtube] x: Unable to download API page: [SSL] record layer failure (_ssl.c:2580)';
      final tool = FakeYtDlp([broken, null]);
      await fetch(tool);
      expect(tool.runs, hasLength(2));
      expect(tool.asked, [false]);
      final worse = FakeYtDlp([broken, broken]);
      await expectLater(fetch(worse), failsWith(FailureKind.unknown));
      expect(worse.runs, hasLength(2));
    });

    test('that is refused is tried once more with a newer yt-dlp', () async {
      final tool = FakeYtDlp([robot, null], newer: true);
      await fetch(tool);
      expect((await to.readAsString(), tool.asked.join(' ')), ('song', 'false true'));
    });

    test('that is refused stays refused when this is the newest one', () async {
      final tool = FakeYtDlp([robot]);
      await expectLater(fetch(tool), failsWith(FailureKind.needsVerification));
      expect((tool.runs.length, dir.listSync().length), (1, 0));
    });

    test('that is gone or out of reach is no reason for another yt-dlp', () async {
      for (final said in ['ERROR: Video unavailable', 'ERROR: <urlopen error [Errno 11001] getaddrinfo failed>']) {
        final tool = FakeYtDlp([said], newer: true);
        await expectLater(fetch(tool), throwsA(isA<AppFailure>()));
        expect(tool.asked, [false]);
      }
    });

    test('is left alone when told to stop', () async {
      final tool = FakeYtDlp([]);
      await fetch(tool, stopped: () => true);
      expect(tool.runs, isEmpty);
    });

    test('with a bad id is not asked for', () async {
      final tool = FakeYtDlp([]);
      await expectLater(fetch(tool, video: '--exec=x'), failsWith(FailureKind.unavailable));
      expect((tool.asked.length, tool.runs.length), (0, 0));
    });
  });

  test('what yt-dlp says becomes plain words', () {
    final said = {
      robot: FailureKind.needsVerification,
      'ERROR: HTTP Error 429: Too Many Requests': FailureKind.rateLimited,
      'ERROR: HTTP Error 403: Forbidden': FailureKind.blocked,
      'ERROR: HTTP Error 503: Service Unavailable': FailureKind.offline,
      'ERROR: Failed to resolve host': FailureKind.offline,
      'ERROR: The read operation timed out': FailureKind.offline,
      'ERROR: [Errno 28] No space left on device': FailureKind.storage,
      'ERROR: Requested format is not available': FailureKind.unavailable,
      'ERROR: Private video': FailureKind.unavailable,
      'ERROR: something new': FailureKind.unknown,
    };
    for (final e in said.entries) {
      final f = ytDlpFailure(e.key);
      expect((f.kind, f.message.endsWith('.'), f.cause), (e.value, true, e.key), reason: e.key);
    }
  });

  group('the program for Windows', () {
    final program = utf8.encode('pretend program');
    late List<String> asked;
    late String version, sum;
    late int status;
    setUp(() => (asked, version, sum, status) = ([], '2026.12.12', '${sha256.convert(program)}', 302));

    http.Client github() => MockClient((r) async {
          asked.add(r.url.pathSegments.last);
          return switch (r.url.pathSegments.last) {
            'latest' => http.Response('', status,
                headers: {if (status == 302) 'location': 'https://github.com/yt-dlp/yt-dlp/releases/tag/$version'}),
            'SHA2-256SUMS' => http.Response('${'0' * 64}  yt-dlp\n$sum  yt-dlp.exe\n', 200),
            'yt-dlp.exe' => http.Response.bytes(program, 200),
            _ => http.Response('', 404),
          };
        });
    var time = DateTime(2027);
    WindowsYtDlp tool() => WindowsYtDlp(folder: () async => Directory('${dir.path}/tools'), client: github, now: () => time);
    File exe() => File('${dir.path}/tools/yt-dlp.exe');

    test('is fetched once, and looked for again after two weeks', () async {
      time = DateTime(2027);
      expect(await tool().prepare(), isTrue);
      expect(await exe().readAsBytes(), program);
      expect(asked, ['latest', 'SHA2-256SUMS', 'yt-dlp.exe']);
      asked.clear();
      expect(await tool().prepare(), isFalse);
      expect(asked, isEmpty);
      time = DateTime(2027, 1, 20);
      expect(await tool().prepare(), isFalse);
      expect(asked, ['latest', 'SHA2-256SUMS'], reason: 'the same version is not fetched again');
      version = '2027.01.15';
      expect(await tool().prepare(newer: true), isTrue);
    });

    test('is not used when it is not what GitHub published', () async {
      sum = 'a' * 64;
      await expectLater(tool().prepare(), failsWith(FailureKind.unavailable));
      expect(Directory('${dir.path}/tools').listSync(), isEmpty);
    });

    test('stays when a newer one cannot be had', () async {
      time = DateTime(2027);
      await tool().prepare();
      status = 503;
      time = DateTime(2027, 3);
      expect(await tool().prepare(), isFalse);
      expect(await exe().exists(), isTrue);
    });

    test('is only taken from its makers', () async {
      version = '../../../someone/else';
      await expectLater(tool().prepare(), failsWith(FailureKind.unavailable));
      expect(asked, ['latest']);
    });
  });
}
