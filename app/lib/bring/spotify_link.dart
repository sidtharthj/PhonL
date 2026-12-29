/// Reads a Spotify playlist, album or song from its public link, without an account. Only names and lengths come from
/// there; the songs are found on YouTube.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/models.dart';
import '../source/source_http.dart';
import 'google_sign_in.dart' show objectIn, objectsIn, textOf;
import 'wanted.dart';

typedef SpotifyPlace = ({String kind, String id});

class SpotifyLinks {
  SpotifyLinks({http.Client Function()? client}) : _client = client ?? http.Client.new;
  final http.Client Function() _client;

  /// The page shows no more than this of a playlist.
  static const most = 100;
  static const _largest = 8 * 1024 * 1024, _service = 'Spotify';
  static const _none = AppFailure(FailureKind.unavailable,
      'Spotify shows nothing behind that link. The playlist has to be public, which you can set in Spotify.');

  /// Null when [link] is not one of Spotify's.
  static SpotifyPlace? placeOf(String link) {
    final text = link.trim();
    final parts = text.startsWith('spotify:')
        ? text.split(':').skip(1).toList()
        : switch (parseLink(text)) {
            final uri? when uri.host == 'open.spotify.com' => linkPath(uri),
            _ => null,
          };
    if (parts == null) return null;
    for (var i = 0; i + 1 < parts.length; i++) {
      if (const {'playlist', 'album', 'track'}.contains(parts[i]) && RegExp(r'^[A-Za-z0-9]{22}$').hasMatch(parts[i + 1])) {
        return (kind: parts[i], id: parts[i + 1]);
      }
    }
    return null;
  }

  /// Throws [AppFailure] only.
  Future<WantedList> open(SpotifyPlace place) async {
    final client = _client();
    try {
      final r = await client
          .send(http.Request('GET', Uri.https('open.spotify.com', '/embed/${place.kind}/${place.id}'))
            ..followRedirects = false
            ..headers['User-Agent'] = 'PhonL')
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw r.statusCode == 404 ? _none : statusFailure(_service, r.statusCode);
      final bytes = <int>[];
      await for (final part in r.stream.timeout(const Duration(seconds: 20))) {
        bytes.addAll(part);
        if (bytes.length > _largest) throw const AppFailure(FailureKind.unknown, 'Spotify sent far too much, so it was not used.');
      }
      return readPage(utf8.decode(bytes, allowMalformed: true));
    } catch (e) {
      throw errorFailure(_service, e);
    } finally {
      client.close();
    }
  }

  /// Public for tests.
  static WantedList readPage(String page) {
    const odd = AppFailure(FailureKind.unknown, 'Spotify sent an answer this app could not read.');
    final json = RegExp(r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>', dotAll: true).firstMatch(page)?[1];
    if (json == null) throw odd;
    final Object? all;
    try {
      all = jsonDecode(json);
    } on FormatException {
      throw odd;
    }
    final props = objectIn(objectIn(objectIn(all)['props'])['pageProps']);
    final it = objectIn(objectIn(objectIn(props['state'])['data'])['entity']);
    // A page about nothing says so with a number.
    if (it.isEmpty) throw props['status'] is int ? _none : odd;
    Duration length(Object? ms) => ms is int && ms > 0 && ms < Duration.millisecondsPerDay ? Duration(milliseconds: ms) : Duration.zero;
    final title = textOf(it['name']) ?? textOf(it['title']) ?? 'From Spotify';
    if (it['type'] == 'track') {
      return WantedList(title: title, songs: [
        WantedSong(
            title: title,
            artist: [for (final a in objectsIn(it['artists'])) ?textOf(a['name'])].join(', '),
            duration: length(it['duration'])),
      ]);
    }
    final songs = <WantedSong>[];
    var leftOut = 0;
    for (final t in objectsIn(it['trackList']).take(most)) {
      final name = textOf(t['title']);
      if (name == null || t['entityType'] != 'track') {
        leftOut++;
        continue;
      }
      songs.add(WantedSong(
          title: name, artist: (textOf(t['subtitle']) ?? '').replaceAll(RegExp(r',\s+'), ', '), duration: length(t['duration'])));
    }
    return WantedList(title: title, songs: songs, leftOut: leftOut);
  }
}
