import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:phonl/bring/spotify_link.dart';
import 'package:phonl/core/models.dart';

const id = '37i9dQZF1DXcBWIGoYBM5M';

String page(Map<String, Object?> props) =>
    '<html><script id="__NEXT_DATA__" type="application/json">${jsonEncode({'props': {'pageProps': props}})}</script></html>';
String about(Map<String, Object?> entity) => page({
      'state': {
        'data': {'entity': entity},
      },
    });
Map<String, Object?> track(String title, String by, int ms, {String type = 'track'}) =>
    {'title': title, 'subtitle': by, 'duration': ms, 'entityType': type};

void main() {
  test('links in every form they are copied in', () {
    for (final link in [
      'https://open.spotify.com/playlist/$id?si=abc',
      'open.spotify.com/playlist/$id',
      'https://open.spotify.com/intl-de/playlist/$id',
      'https://open.spotify.com/embed/playlist/$id',
      ' spotify:playlist:$id ',
    ]) {
      expect(SpotifyLinks.placeOf(link), (kind: 'playlist', id: id), reason: link);
    }
    expect(SpotifyLinks.placeOf('https://open.spotify.com/album/$id')?.kind, 'album');
    for (final link in [
      'https://open.spotify.com/track/x',
      'https://open.spotify.com/artist/$id',
      'https://open.spotify.com.example.org/playlist/$id',
      'https://www.youtube.com/playlist?list=$id',
      'hello',
      '',
    ]) {
      expect(SpotifyLinks.placeOf(link), isNull, reason: link);
    }
  });

  test('a playlist becomes names and lengths, without podcasts', () {
    final list = SpotifyLinks.readPage(about({
      'type': 'playlist',
      'name': 'Road trip',
      'trackList': [
        track('Low tide', 'Sable Coast,\u00a0Oona Vale', 412000),
        track('An episode', 'Somebody', 9000000, type: 'episode'),
        track('Paper kites', 'Oona Vale', -1),
      ],
    }));
    expect((list.title, list.leftOut), ('Road trip', 1));
    expect([for (final s in list.songs) (s.title, s.artist, s.duration)], [
      ('Low tide', 'Sable Coast, Oona Vale', const Duration(seconds: 412)),
      ('Paper kites', 'Oona Vale', Duration.zero),
    ]);
  });

  test('a single song', () {
    final s = SpotifyLinks.readPage(about({
      'type': 'track',
      'name': 'Low tide',
      'duration': 412000,
      'artists': [
        {'name': 'Sable Coast'},
        {'name': 'Oona Vale'},
      ],
    })).songs.single;
    expect((s.title, s.artist, s.duration.inSeconds), ('Low tide', 'Sable Coast, Oona Vale', 412));
  });

  test('a private or wrong link, and a page that makes no sense', () {
    Matcher fails(FailureKind kind) => throwsA(isA<AppFailure>().having((f) => f.kind, 'kind', kind));
    expect(() => SpotifyLinks.readPage(page({'status': 500})), fails(FailureKind.unavailable));
    for (final odd in ['', '<html>', page({}), '<script id="__NEXT_DATA__">{</script>']) {
      expect(() => SpotifyLinks.readPage(odd), fails(FailureKind.unknown), reason: odd);
    }
  });

  test('it asks Spotify\'s own page, and nothing else', () async {
    final asked = <String>[];
    var status = 200;
    final links = SpotifyLinks(client: () => MockClient((r) async {
          asked.add('${r.url}');
          return http.Response.bytes(utf8.encode(about({'type': 'album', 'name': 'Sjö', 'trackList': [track('Vann', 'Sør', 1000)]})), status);
        }));
    expect((await links.open((kind: 'album', id: id))).title, 'Sjö');
    expect(asked, ['https://open.spotify.com/embed/album/$id']);
    status = 429;
    await expectLater(links.open((kind: 'album', id: id)),
        throwsA(isA<AppFailure>().having((f) => f.kind, 'kind', FailureKind.rateLimited)));
  });
}
