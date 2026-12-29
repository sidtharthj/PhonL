import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:phonl/core/models.dart';
import 'package:phonl/source/youtube_source.dart';

import 'fakes.dart';

const id = 'abcdefghijk';

http.Response page(String variable, Object data) => http.Response.bytes(
    utf8.encode('<html><head><meta property="og:url" content="x"></head><body><div id="player"></div>'
        '<script>ytcfg.set({"INNERTUBE_CONTEXT":{"client":{"visitorData":"v"}}});</script>'
        '${variable == 'ytInitialData' ? '' : '<script>var ytInitialData = {};</script>'}'
        '<script>var $variable = ${jsonEncode(data)};</script></body></html>'),
    200,
    headers: {'content-type': 'text/html; charset=utf-8', 'set-cookie': 'A=b; path=/'});

Map<String, Object?> player({String status = 'OK', String? reason}) => {
      'playabilityStatus': {'status': status, 'reason': ?reason},
      'videoDetails': {
        'videoId': id,
        'title': 'Песня',
        'author': 'Band - Topic',
        'channelId': 'UCabcdefghijklmnopqrstuv',
        'lengthSeconds': '200',
      },
    };

Map<String, Object?> result(String id, {String? length = '3:20', String channel = 'Band', String? about}) => {
      'videoRenderer': {
        'videoId': id,
        'title': {'runs': [{'text': '夜'}]},
        'ownerText': {
          'runs': [
            {'text': channel, 'navigationEndpoint': {'browseEndpoint': {'browseId': 'UCabcdefghijklmnopqrstuv'}}},
          ],
        },
        'lengthText': {'simpleText': length ?? ''},
        if (about != null)
          'detailedMetadataSnippets': [
            {'snippetText': {'runs': [{'text': about}]}},
          ],
      },
    };

Map<String, Object?> results(List<Object?> items) => {
      'contents': {
        'twoColumnSearchResultsRenderer': {
          'primaryContents': {
            'sectionListRenderer': {
              'contents': [{'itemSectionRenderer': {'contents': items}}],
            },
          },
        },
      },
    };

class _Host extends http.BaseClient {
  _Host(this.answer);
  final http.StreamedResponse Function(http.BaseRequest r) answer;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async => answer(request);
}

class _Landed extends http.StreamedResponse implements http.BaseResponseWithUrl {
  _Landed(this.url, Stream<List<int>> body, http.BaseRequest request) : super(body, 200, request: request);
  @override
  final Uri url;
}

void main() {
  FakeHost server(Map<String, Object?> watch) =>
      FakeHost((r) => r.url.path == '/watch' ? page('ytInitialPlayerResponse', watch) : http.Response('', 404));

  test('search', () async {
    final f = FakeHost((_) => page('ytInitialData', results([result(id), result('live_stream', length: null)])));
    final t = (await YouTubeSource(client: f.client).search('夜')).single;
    expect((t.id, t.title, t.artist, t.duration, t.link),
        ('youtube:$id', '夜', 'Band', const Duration(minutes: 3, seconds: 20), 'https://www.youtube.com/watch?v=$id'));
    final empty = FakeHost((_) => page('ytInitialData', results([])));
    expect(await YouTubeSource(client: empty.client).search('x'), isEmpty);
  });

  test('an upload by a label tells who plays, also where the channel does not', () async {
    Future<Track> found(String channel, String about) async => (await YouTubeSource(
            client: FakeHost((_) => page('ytInitialData', results([result(id, channel: channel, about: about)]))).client)
        .search('x'))
        .single;
    const by = 'Provided to YouTube by Some Label 夜';
    final many = await found('Release - Topic', '$by · Mina (CV: Oona) · Marlo Finch · Dee · Sable ...');
    expect((many.artist, many.credits!.many), ('Mina (CV: Oona), Marlo Finch', true));
    final one = await found('Marlo Finch', '$by · Marlo Finch Paper kites \u2117 2010 Some Label');
    expect((one.artist, one.credits), ('Marlo Finch', (names: 'Marlo Finch Paper kites', many: false)));
    expect((await found('Release', by)).artist, 'Release');
    expect((await found('Marlo Finch', 'Covered by me · Somebody')).credits, isNull);
  });

  group('songs that go with one', () {
    const seed = Track(id: 'youtube:$id', title: 'x', artist: 'y', duration: Duration(seconds: 1));
    Map<String, Object?> runs(List<String> all) => {'runs': [for (final s in all) {'text': s}]};
    Map<String, Object?> next(String id, String title, List<String> by, String? length, {bool gone = false}) => {
          'playlistPanelVideoWrapperRenderer': {
            'primaryRenderer': {
              'playlistPanelVideoRenderer': {
                'videoId': id,
                'title': runs([title]),
                'longBylineText': runs(by),
                if (length != null) 'lengthText': runs([length]),
                if (gone) 'unplayableText': runs(['Gone']),
              }
            }
          }
        };
    final radio = json({'contents': [
      next(id, 'Itself', ['Band'], '3:20'),
      next('aaaaaaaaaaa', 'Crawling', ['Band', ' & ', 'Mina', ' • ', '503M views'], '3:37'),
      next('bbbbbbbbbbb', 'Long one', ['Queen - Topic'], '1:02:03'),
      next('ccccccccccc', 'Live', ['Band'], null),
      next('ddddddddddd', 'Gone', ['Band'], '3:00', gone: true),
    ]});

    test('come from YouTube Music', () async {
      final f = FakeHost((_) => radio), found = await YouTubeSource(client: f.client).related(seed);
      expect([for (final t in found) (t.id, t.title, t.artist, t.duration.inSeconds)],
          [('youtube:aaaaaaaaaaa', 'Crawling', 'Band & Mina', 217), ('youtube:bbbbbbbbbbb', 'Long one', 'Queen', 3723)]);
      expect(f.requests.single.url.host, 'music.youtube.com');
      expect(f.requests.single.body, contains('RDAMVM$id'));
    });

    test('come from YouTube itself when that has nothing, but not after a refusal', () async {
      for (final nothing in [json(const <String, Object?>{}), http.Response('', 400), http.Response('<html>', 200)]) {
        final f = FakeHost((r) => r.url.host.startsWith('music') ? nothing : radio);
        expect(await YouTubeSource(client: f.client).related(seed), hasLength(2));
      }
      final f = FakeHost((_) => http.Response('', 429));
      await expectLater(YouTubeSource(client: f.client).related(seed), failsWith(FailureKind.rateLimited));
      expect(f.requests, hasLength(1));
    });
  });

  group('songs only', () {
    Map<String, Object?> column(List<String> all) =>
        {'musicResponsiveListItemFlexColumnRenderer': {'text': {'runs': [for (final s in all) {'text': s}]}}};
    Map<String, Object?> row(String? id, String title, List<String> about) => {
          'musicResponsiveListItemRenderer': {
            if (id != null) 'playlistItemData': {'videoId': id},
            'flexColumns': [column([title]), column(about), column(['291M plays'])],
          }
        };

    test('come from YouTube Music, as uploads by the artist', () async {
      final f = FakeHost((_) => json({'contents': [
            row('aaaaaaaaaaa', '踊り子 - odoriko', ['Vaundy', ' • ', 'odoriko', ' • ', '3:51']),
            row('bbbbbbbbbbb', 'Numb', ['Arc North', ', ', 'Mina', ' • ', 'Numb', ' • ', '2:11']),
            row(null, 'Gone', ['Band', ' • ', 'Album', ' • ', '3:00']),
            row('ccccccccccc', 'No length', ['Band', ' • ', 'Album']),
          ]}));
      final found = await YouTubeSource(client: f.client).recordings(' Vaundy 踊り子 ');
      expect([for (final t in found) (t.id, t.title, t.artist, t.duration.inSeconds, t.credits?.names)], [
        ('youtube:aaaaaaaaaaa', '踊り子 - odoriko', 'Vaundy', 231, 'Vaundy'),
        ('youtube:bbbbbbbbbbb', 'Numb', 'Arc North, Mina', 131, 'Arc North, Mina'),
      ]);
      expect(f.requests.single.url.toString(), startsWith('https://music.youtube.com/youtubei/v1/search'));
      expect((jsonDecode(f.requests.single.body) as Map)['query'], 'Vaundy 踊り子');
    });

    test('nothing is asked for nothing, and a refusal is told', () async {
      final f = FakeHost((_) => http.Response('', 429));
      expect(await YouTubeSource(client: f.client).recordings('  '), isEmpty);
      await expectLater(YouTubeSource(client: f.client).recordings('x'), failsWith(FailureKind.rateLimited));
      expect(f.requests, hasLength(1));
    });
  });

  group('a refusal is final: nothing is sent after it', () {
    final signIn = player(status: 'LOGIN_REQUIRED', reason: 'Sign in to confirm you’re not a bot');
    for (final (name, make, kind) in <(String, FakeHost Function(), FailureKind)>[
      ('sign-in', () => server(signIn), FailureKind.needsVerification),
      ('403', () => FakeHost((_) => http.Response('', 403)), FailureKind.blocked),
      ('429', () => FakeHost((_) => http.Response('', 429)), FailureKind.rateLimited),
    ]) {
      test(name, () async {
        final f = make();
        await expectLater(YouTubeSource(client: f.client).openLink('https://youtu.be/$id'), failsWith(kind));
        expect(f.requests, hasLength(1));
      });
    }

    test('403 while searching', () async {
      final f = FakeHost((_) => http.Response('', 403));
      await expectLater(YouTubeSource(client: f.client).search('x'), failsWith(FailureKind.blocked));
      expect(f.requests, hasLength(1));
    });
  });

  test('only YouTube is asked and believed, and only so much is read', () async {
    final sent = <Uri>[];
    http.Client answering(Uri from, Stream<List<int>> body) => _Host((r) {
          sent.add(r.url);
          return _Landed(from, body, r);
        });
    final page = Uri.parse('https://www.youtube.com/results');
    for (final from in ['https://evil.test/results', 'http://www.youtube.com/results', 'https://www.youtube.com.evil.test/']) {
      await expectLater(YouTubeSource(client: answering(Uri.parse(from), const Stream.empty())).search('x'),
          failsWith(FailureKind.blocked), reason: from);
    }
    var read = 0;
    final endless = Stream.periodic(Duration.zero, (_) => List.filled(1 << 20, 32)).map((p) {
      read += p.length;
      return p;
    });
    await expectLater(YouTubeSource(client: answering(page, endless)).search('x'), failsWith(FailureKind.unknown));
    expect(read, lessThan(26 << 20));

    sent.clear();
    final guard = YouTubeGuard(answering(page, const Stream.empty()));
    await expectLater(guard.get(Uri.parse('http://192.168.1.1/')), throwsA(isA<Error>()));
    expect(sent, isEmpty);
  });

  test('Google\'s check for robots is a refusal, and is not followed', () async {
    for (final to in [
      'https://www.google.com/sorry/index?continue=https://www.youtube.com/results',
      'https://www.youtube.com/results?search_query=x&google_abuse=GOOGLE_ABUSE_EXEMPTION%3DID',
      'https://consent.youtube.com/m?continue=x',
      'https://accounts.google.com/ServiceLogin',
    ]) {
      final f = FakeHost((_) => redirect(to));
      await expectLater(YouTubeSource(client: f.client).search('x'), failsWith(FailureKind.needsVerification), reason: to);
      expect(f.requests, hasLength(1));
      expect(f.requests.single.followRedirects, isFalse);
    }
    final away = FakeHost((_) => redirect('https://evil.test/'));
    await expectLater(YouTubeSource(client: away.client).search('x'), failsWith(FailureKind.blocked));
    expect(away.requests, hasLength(1));
    // YouTube may still move a page of its own.
    final moved = FakeHost((r) => r.url.path == '/new' ? page('ytInitialData', results([result(id)])) : redirect('/new'));
    expect(await YouTubeSource(client: moved.client).search('x'), hasLength(1));
    final round = FakeHost((_) => redirect('/results'));
    await expectLater(YouTubeSource(client: round.client).search('x'), failsWith(FailureKind.needsVerification));
    expect(round.requests, hasLength(4));
  });

  test('one video by its id', () async {
    final f = FakeHost((_) => json({'title': ' Low tide ', 'author_name': 'Sable Coast - Topic'}));
    final t = await YouTubeSource(client: f.client).video(id);
    expect((t.id, t.title, t.artist, t.duration), ('youtube:$id', 'Low tide', 'Sable Coast', Duration.zero));
    expect('${f.requests.single.url}', 'https://www.youtube.com/oembed?format=json&url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3D$id');
    for (final (status, kind) in [
      (400, FailureKind.unavailable),
      (401, FailureKind.unavailable),
      (404, FailureKind.unavailable),
      (429, FailureKind.rateLimited),
      (503, FailureKind.unavailable),
    ]) {
      final no = FakeHost((_) => http.Response('no', status));
      await expectLater(YouTubeSource(client: no.client).video(id), failsWith(kind), reason: '$status');
      expect(no.requests, hasLength(1));
    }
    final odd = FakeHost((_) => http.Response('<html>', 200));
    await expectLater(YouTubeSource(client: odd.client).video(id), failsWith(FailureKind.unknown));
    await expectLater(YouTubeSource(client: f.client).video('../x'), failsWith(FailureKind.unavailable));
    expect(f.requests, hasLength(1));
  });

  test('pages that may be opened', () {
    for (final good in ['https://www.youtube.com/watch?v=$id', 'https://youtu.be/$id', 'https://music.youtube.com/']) {
      expect(isYouTubePage(Uri.parse(good)), isTrue, reason: good);
    }
    for (final bad in ['http://www.youtube.com/', 'https://youtube.com.evil.test/', 'https://evilyoutube.com/', 'javascript:alert(1)',
        'https://www.youtube.com@evil.test/', 'https://me@www.youtube.com/', 'file:///c:/x.exe', 'intent://youtube.com/#Intent;end', 'youtube.com']) {
      expect(isYouTubePage(Uri.parse(bad)), isFalse, reason: bad);
    }
  });

  test('links', () async {
    final s = YouTubeSource(client: server(player()).client);
    for (final link in ['https://youtu.be/$id?t=3', 'music.youtube.com/watch?v=$id&list=RD1', 'https://www.youtube.com/shorts/$id']) {
      final found = await s.openLink(link);
      expect((found.title, found.tracks.single.artist, found.tracks.single.duration.inSeconds), ('Песня', 'Band', 200));
    }
    for (final bad in ['x', 'https://youtube.com', 'https://youtube.com/watch?v=short', 'https://youtube.com/@band',
        'https://youtube.com/playlist', 'https://evil.com/watch?v=$id', 'https://youtube.com/watch?v=%ff']) {
      await expectLater(s.openLink(bad), failsWith(FailureKind.badLink), reason: bad);
    }
    await expectLater(s.related(const Track(id: 'youtube:nope', title: '', artist: '', duration: Duration.zero)), failsWith(FailureKind.unavailable));
  });

  group('a playlist', () {
    const list = 'https://www.youtube.com/playlist?list=PLabcdefghijklmnop';
    String vid(int n) => 'video_${'$n'.padLeft(5, '0')}';
    // How YouTube describes a song since the end of 2026.
    Map<String, Object?> now(int n, {String badge = '3:55', String type = 'VIDEO'}) => {
          'lockupViewModel': {
            'contentImage': {
              'thumbnailViewModel': {
                'overlays': [
                  {'thumbnailBottomOverlayViewModel': {'badges': [{'thumbnailBadgeViewModel': {'text': badge}}]}},
                  {'thumbnailHoverOverlayToggleActionsViewModel': {'buttons': []}},
                ],
              },
            },
            'metadata': {
              'lockupMetadataViewModel': {
                'title': {'content': 'Song $n'},
                'metadata': {
                  'contentMetadataViewModel': {
                    'metadataRows': [{'metadataParts': [{'text': {'content': 'Band - Topic'}}]}, {'metadataParts': [{'text': {'content': '7M'}}]}],
                  },
                },
              },
            },
            'contentId': vid(n),
            'contentType': 'LOCKUP_CONTENT_TYPE_$type',
          },
        };
    // And before.
    Map<String, Object?> before(int n) => {
          'playlistVideoRenderer': {
            'videoId': vid(n),
            'title': {'runs': [{'text': 'Song '}, {'text': '$n'}]},
            'shortBylineText': {'runs': [{'text': 'Band'}]},
            'lengthText': {'simpleText': '1:02:03'},
          },
        };
    Map<String, Object?> more(String token) => {
          'continuationItemViewModel': {
            'continuationCommand': {'innertubeCommand': {'continuationCommand': {'token': token}}},
          },
        };
    Map<String, Object?> first(List<Object?> rows, {bool old = false}) => {
          'metadata': {'playlistMetadataRenderer': {'title': 'Road trip'}},
          'contents': {
            'twoColumnBrowseResultsRenderer': {
              'tabs': [
                {'tabRenderer': {'content': {'sectionListRenderer': {'contents': [
                  {'itemSectionRenderer': {'contents': old ? [{'playlistVideoListRenderer': {'contents': rows}}] : rows}},
                  more('recommended'),
                ]}}}},
              ],
            },
          },
        };
    FakeHost host(Map<String, Object?> start, [Map<String, List<Object?>> pages = const {}]) => FakeHost((r) {
          if (r.url.path == '/playlist') return page('ytInitialData', start);
          final token = (jsonDecode(r.body) as Map)['continuation'];
          return json({'onResponseReceivedActions': [{'appendContinuationItemsAction': {'continuationItems': pages[token]!}}]});
        });

    test('as YouTube describes it now, over several pages', () async {
      final f = host(first([now(1), now(2, badge: 'LIVE'), now(3, type: 'PLAYLIST'), more('b')]), {
        'b': [now(4), now(1), more('c')],
        'c': [now(5, badge: '1:00:01')],
      });
      final got = await YouTubeSource(client: f.client).openLink(list);
      expect((got.title, [for (final t in got.tracks) t.title].join(', ')), ('Road trip', 'Song 1, Song 4, Song 5'));
      final t = got.tracks.first;
      expect((t.id, t.artist, t.duration.inSeconds, t.link), ('youtube:${vid(1)}', 'Band', 235, 'https://www.youtube.com/watch?v=${vid(1)}'));
      expect(got.tracks.last.duration.inSeconds, 3601);
      expect(f.requests, hasLength(3));
    });

    test('as it did before, and without going round in circles', () async {
      final f = host(first([before(1), more('b')], old: true), {'b': [before(1), more('b')]});
      final got = await YouTubeSource(client: f.client).openLink(list);
      expect((got.tracks.single.title, got.tracks.single.duration.inSeconds), ('Song 1', 3723));
      expect(f.requests, hasLength(2));
    });

    test('a very long one stops at a thousand and says so', () async {
      List<Object?> hundred(int from) => [for (var i = 0; i < 100; i++) now(from + i), more('$from')];
      final f = host(first(hundred(0)), {for (var i = 0; i < 20; i++) '${i * 100}': hundred(i * 100 + 100)});
      final got = await YouTubeSource(client: f.client).openLink(list);
      expect((got.title, got.tracks.length, f.requests.length), ('Road trip, the first 1000', 1000, 10));
    });

    test('what cannot be opened says why', () async {
      Future<void> says(FakeHost f, String words, [String link = list]) => expectLater(
          YouTubeSource(client: f.client).openLink(link), throwsA(isA<AppFailure>().having((e) => e.message, 'message', contains(words))));
      await says(host({'alerts': [{'alertRenderer': {'type': 'ERROR'}}]}), 'set it to Unlisted');
      await says(host(first([now(1, badge: 'LIVE')])), 'Nothing on that');
      await says(FakeHost((_) => http.Response('<html></html>', 200)), 'does not understand');
      await says(FakeHost((_) => http.Response('', 429)), '');
      final mix = host(const {});
      await says(mix, 'mixes', 'https://www.youtube.com/playlist?list=RDabcdefghijk');
      expect(mix.requests, isEmpty);
    });
  });

  test('offline and unreadable pages', () async {
    final offline = FakeHost((_) => throw const SocketException('no route'));
    await expectLater(YouTubeSource(client: offline.client).search('x'), failsWith(FailureKind.offline));
    final bad = FakeHost((_) => http.Response('<html></html>', 200));
    await expectLater(YouTubeSource(client: bad.client).openLink('https://youtu.be/$id'), throwsA(isA<AppFailure>()));
  });
}
