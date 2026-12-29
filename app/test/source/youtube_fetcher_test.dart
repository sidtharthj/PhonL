import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:phonl/core/models.dart';
import 'package:phonl/source/youtube_fetcher.dart';

import 'fakes.dart';

const id = 'abcdefghijk';
const media = 'https://rr1---sn-test.googlevideo.com/videoplayback';
final bytes = List.generate(5000, (i) => i % 251);

http.Response watch({String status = 'OK'}) => http.Response.bytes(
    utf8.encode('<html><head><meta property="og:url" content="x"></head><body><div id="player"></div>'
        '<script>ytcfg.set({"INNERTUBE_CONTEXT":{"client":{"visitorData":"v"}}});</script>'
        '<script>var ytInitialData = {};</script>'
        '<script>var ytInitialPlayerResponse = {"playabilityStatus": {"status": "$status"}};</script></body></html>'),
    200,
    headers: {'content-type': 'text/html; charset=utf-8', 'set-cookie': 'A=b; path=/'});

Map<String, Object?> sound(int tag, String mime, int bitrate, {String? url, bool? own}) => {
      'itag': tag,
      'url': url ?? '$media?itag=$tag&c=ANDROID',
      'mimeType': mime,
      'bitrate': bitrate,
      'contentLength': '${bytes.length}',
      'audioQuality': 'AUDIO_QUALITY_MEDIUM',
      if (own != null) 'audioTrack': {'displayName': 'x', 'id': 'l$tag', 'audioIsDefault': own},
    };

const aac = 'audio/mp4; codecs="mp4a.40.2"', opus = 'audio/webm; codecs="opus"';

void main() {
  late Directory dir;
  late File to;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('phonl_fetch');
    to = File('${dir.path}/song.part');
  });
  tearDown(() => dir.delete(recursive: true));

  FakeHost youTube({
    List<Object?>? formats,
    String status = 'OK',
    http.Response Function(http.Request r)? file,
    http.Response? page,
  }) =>
      FakeHost((r) {
        if (r.url.path == '/watch') return page ?? watch();
        if (r.url.path == '/youtubei/v1/player') {
          return json({
            'playabilityStatus': {'status': status, 'reason': 'x'},
            'videoDetails': {'videoId': id},
            'streamingData': {'adaptiveFormats': formats ?? [sound(140, aac, 130000)]},
          });
        }
        if (r.method.toUpperCase() == 'HEAD') return http.Response('', 200, headers: {'content-length': '${bytes.length}'});
        return file?.call(r) ?? http.Response.bytes(bytes, 206, headers: {'content-type': 'audio/mp4'});
      });

  Future<List<double>> fetch(FakeHost host, {bool Function()? stopped}) async {
    final seen = <double>[];
    await YouTubeFetcher(client: host.client).fetch(id, to, onProgress: seen.add, stopped: stopped ?? () => false);
    return seen;
  }

  test('all of the sound is written', () async {
    final seen = await fetch(youTube());
    expect(await to.readAsBytes(), bytes);
    expect(seen.last, 1);
  });

  test('the best sound that plays everywhere is taken, in its own language', () async {
    final host = youTube(formats: [
      sound(251, opus, 160000),
      sound(139, aac, 48000, own: true),
      sound(140, aac, 130000, own: true),
      sound(141, aac, 256000, own: false),
    ]);
    await fetch(host);
    expect(host.requests.last.url.queryParameters['itag'], '140');
  });

  test('without such a sound it says so', () async {
    await expectLater(fetch(youTube(formats: [sound(251, opus, 160000)])), failsWith(FailureKind.unavailable));
  });

  group('a refusal is final: nothing is sent after it', () {
    for (final (name, host, kind, asked) in <(String, FakeHost Function(), FailureKind, int)>[
      ('429 on the page', () => youTube(page: http.Response('', 429)), FailureKind.rateLimited, 1),
      ('the check for robots', () => youTube(page: redirect('https://www.google.com/sorry/index')), FailureKind.needsVerification, 1),
      ('a sign-in on the page', () => youTube(page: watch(status: 'LOGIN_REQUIRED')), FailureKind.needsVerification, 1),
      ('a sign-in asked of the player', () => youTube(status: 'LOGIN_REQUIRED'), FailureKind.needsVerification, 2),
    ]) {
      test(name, () async {
        final h = host();
        await expectLater(fetch(h), failsWith(kind));
        expect(h.requests, hasLength(asked));
      });
    }

    test('403 for the file', () async {
      final h = youTube(file: (_) => http.Response('', 403));
      await expectLater(fetch(h), failsWith(FailureKind.blocked));
      expect(h.requests.where((r) => r.url.host.endsWith('googlevideo.com') && r.method.toUpperCase() == 'GET'), hasLength(1));
    });
  });

  test('only sound, and only from YouTube, is taken', () async {
    final video = youTube(file: (_) => http.Response.bytes(bytes, 206, headers: {'content-type': 'video/mp4'}));
    await expectLater(fetch(video), failsWith(FailureKind.blocked));
    final away = youTube(formats: [sound(140, aac, 1, url: 'https://googlevideo.com.evil.test/videoplayback?c=ANDROID')]);
    await expectLater(fetch(away), failsWith(FailureKind.blocked));
    expect(away.requests.any((r) => r.url.host.endsWith('evil.test')), isFalse);
    final led = youTube(file: (_) => redirect('https://evil.test/x'));
    await expectLater(fetch(led), failsWith(FailureKind.blocked));
    expect(led.requests.any((r) => r.url.host == 'evil.test'), isFalse);
  });

  test('it moves along to another of YouTube\'s servers', () async {
    final h = youTube(
        file: (r) => r.url.host.startsWith('rr1')
            ? redirect('https://rr2---sn-test.googlevideo.com/videoplayback?c=ANDROID')
            : http.Response.bytes(bytes, 206, headers: {'content-type': 'audio/mp4'}));
    await fetch(h);
    expect(await to.readAsBytes(), bytes);
  });

  test('it stops when told to', () async {
    final h = youTube();
    await fetch(h, stopped: () => true);
    expect(h.requests.where((r) => r.url.host.endsWith('googlevideo.com') && r.method.toUpperCase() == 'GET'), isEmpty);
  });

  test('a bad id is not asked for', () async {
    final h = youTube();
    await expectLater(
        YouTubeFetcher(client: h.client).fetch('../x', to, onProgress: (_) {}, stopped: () => false), failsWith(FailureKind.unavailable));
    expect(h.requests, isEmpty);
  });
}
