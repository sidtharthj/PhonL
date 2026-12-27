/// A Spotify of our own: a small web server on this computer with the sign-in and the playlists, as far as the app uses
/// them. It is as strict as Spotify's guide says, as of December 2026, and remembers what was done wrong in [faults].
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// A song as Spotify describes it.
Map<String, Object?> spotifySong(String title, String artist, int seconds, {String type = 'track', bool local = false, String? isrc}) => {
      'id': local ? null : base64Url.encode(utf8.encode('$title$artist')).replaceAll(RegExp('[^0-9A-Za-z]'), '0'),
      'name': title,
      'type': type,
      'is_local': local,
      'duration_ms': seconds * 1000,
      if (isrc != null) 'external_ids': {'isrc': isrc},
      if (type == 'track') 'artists': [for (final a in artist.split(' & ')) {'name': a}],
    };

class SpotifyList {
  SpotifyList(this.id, this.name, this.songs, {this.owner = 'mina', this.shared = const []});
  final String id, name, owner;

  /// Null where Spotify no longer has the song.
  final List<Map<String, Object?>?> songs;

  /// Who may change it besides its owner.
  final List<String> shared;
}

class FakeSpotify {
  FakeSpotify._(this._server) {
    _server.listen(_answer);
  }
  static Future<FakeSpotify> open() async => FakeSpotify._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
  Future<void> close() => _server.close(force: true);

  final HttpServer _server;
  Uri get accounts => Uri.parse('http://127.0.0.1:${_server.port}');
  Uri get api => accounts.replace(path: '/v1');

  static const clientId = 'phonl-at-spotify';

  /// As they are entered in the settings of the app at Spotify.
  final registered = {'http://127.0.0.1:8934/callback', 'phonl://spotify-callback'};

  /// Who sits at the browser, and what they do there.
  String user = 'mina';
  bool agrees = true;

  /// Accounts that may use an app of this size.
  final known = {'mina'};
  bool ownerHasPremium = true;

  final liked = <Map<String, Object?>?>[];

  /// What [user] has in the library: own playlists and followed ones.
  final playlists = <SpotifyList>[];

  /// So many of the next questions are told to come back after [restFor] seconds.
  int busy = 0, restFor = 1;

  /// The app has used up what it may ask in a longer time.
  bool usedUp = false;

  /// Every pass given out so far ends now.
  void endPasses() => _passes.clear();

  /// What the app did that Spotify does not allow.
  final faults = <String>[];
  final asked = <String>[];

  final Map<String, ({String challenge, String back, String user, Set<String> scopes})> _codes = {};
  final Map<String, ({String user, Set<String> scopes})> _passes = {};
  int _count = 0;

  Future<void> _answer(HttpRequest r) async {
    final body = await utf8.decoder.bind(r).join();
    asked.add('${r.method} ${r.uri}');
    try {
      switch (r.uri.path) {
        case '/authorize' when r.method == 'GET':
          _authorize(r);
        case '/api/token' when r.method == 'POST':
          _token(r, body);
        case final p when p.startsWith('/v1/') && r.method == 'GET':
          _ask(r, p.substring(3));
        default:
          faults.add('${r.method} ${r.uri.path} does not exist');
          _json(r, 404, _error(404, 'Service not found'));
      }
    } catch (e) {
      faults.add('$e');
      r.response.statusCode = 500;
    }
    await r.response.close();
  }

  static void _json(HttpRequest r, int status, Object body) => r.response
    ..statusCode = status
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(body));

  static Map<String, Object?> _error(int status, String message) => {'error': {'status': status, 'message': message}};

  /// PKCE may come back to another port of this computer than the one registered. All else has to be the same.
  bool _mayReturnTo(String address) {
    if (registered.contains(address)) return true;
    final u = Uri.tryParse(address);
    return u != null && u.isScheme('http') && u.host == '127.0.0.1' && registered.any((k) {
      final known = Uri.parse(k);
      return known.isScheme('http') && known.host == u.host && known.path == u.path;
    });
  }

  void _authorize(HttpRequest r) {
    final q = r.uri.queryParameters, back = q['redirect_uri'] ?? '';
    // These two are told to the user on Spotify's page, and never to the app.
    final wrong = q['client_id'] != clientId
        ? 'INVALID_CLIENT: Invalid client'
        : !_mayReturnTo(back)
            ? 'INVALID_CLIENT: Invalid redirect URI'
            : null;
    if (wrong != null) {
      faults.add(wrong);
      r.response
        ..statusCode = 400
        ..write(wrong);
      return;
    }
    final scopes = (q['scope'] ?? '').split(' ').toSet();
    final challenge = q['code_challenge'] ?? '';
    if (q['response_type'] != 'code' || q['code_challenge_method'] != 'S256' || !RegExp(r'^[\w-]{43}$').hasMatch(challenge)) {
      faults.add('the sign-in is not PKCE');
    }
    if ((q['state'] ?? '').length < 16) faults.add('the state can be guessed');
    final Map<String, String> answer;
    if (agrees) {
      final code = 'code${_count++}';
      _codes[code] = (challenge: challenge, back: back, user: user, scopes: scopes);
      answer = {'code': code};
    } else {
      answer = {'error': 'access_denied'};
    }
    r.response
      ..statusCode = 302
      ..headers.set('location', '${Uri.parse(back).replace(queryParameters: {...answer, 'state': ?q['state']})}');
  }

  void _token(HttpRequest r, String body) {
    final f = Uri.splitQueryString(body);
    if (r.headers.contentType?.mimeType != 'application/x-www-form-urlencoded') faults.add('the form is no form');
    if (f.containsKey('client_secret') || r.headers.value('authorization') != null) faults.add('a secret was sent');
    if (f['client_id'] != clientId) return _json(r, 400, {'error': 'invalid_client', 'error_description': 'Invalid client'});
    if (f['grant_type'] != 'authorization_code') return _json(r, 400, {'error': 'unsupported_grant_type'});
    // A code is good for one time.
    final given = _codes.remove(f['code']), verifier = f['code_verifier'] ?? '';
    final fits = given != null &&
        given.back == f['redirect_uri'] &&
        RegExp(r'^[\w.~-]{43,128}$').hasMatch(verifier) &&
        base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '') == given.challenge;
    if (!fits) {
      faults.add('the code was not accepted');
      return _json(r, 400, {'error': 'invalid_grant', 'error_description': 'code_verifier was incorrect'});
    }
    final pass = 'pass${_count++}';
    _passes[pass] = (user: given.user, scopes: given.scopes);
    _json(r, 200, {
      'access_token': pass,
      'token_type': 'Bearer',
      'scope': given.scopes.join(' '),
      'expires_in': 3600,
      'refresh_token': 'refresh${_count++}',
    });
  }

  void _ask(HttpRequest r, String path) {
    final said = r.headers.value('authorization') ?? '';
    final pass = said.startsWith('Bearer ') ? _passes[said.substring(7)] : null;
    if (pass == null) return _json(r, 401, _error(401, 'The access token expired'));
    if (usedUp || busy > 0) {
      if (!usedUp) busy--;
      r.response.headers.set('retry-after', '$restFor');
      return _json(r, 429, {'error': {'status': 429, 'message': 'Too many requests', if (usedUp) 'reason': 'QUOTA_EXCEEDED'}});
    }
    if (!ownerHasPremium) {
      return _json(r, 403, _error(403, 'Active premium subscription required for the owner of the app.'));
    }
    if (!known.contains(pass.user)) {
      r.response
        ..statusCode = 403
        ..write('User not registered in the Developer Dashboard');
      return;
    }
    bool allowed(String scope) {
      if (pass.scopes.contains(scope)) return true;
      faults.add('$path needs $scope');
      _json(r, 403, _error(403, 'Insufficient client scope'));
      return false;
    }

    final list = RegExp(r'^/playlists/([0-9A-Za-z]+)/items$').firstMatch(path)?.group(1);
    if (path == '/me') {
      // What was left of it in 2026.
      _json(r, 200, {'id': pass.user, 'display_name': pass.user, 'type': 'user', 'uri': 'spotify:user:${pass.user}'});
    } else if (path == '/me/playlists') {
      if (!allowed('playlist-read-private')) return;
      _page(r, 50, [
        for (final p in playlists)
          if (p.shared.isEmpty || pass.scopes.contains('playlist-read-collaborative'))
            {
              'id': p.id,
              'name': p.name,
              'type': 'playlist',
              'collaborative': p.shared.isNotEmpty,
              'owner': {'id': p.owner},
              if (_opens(p, pass.user)) ...{
                'items': {'href': '$api/playlists/${p.id}/items', 'total': p.songs.length},
                'tracks': {'href': '$api/playlists/${p.id}/items', 'total': p.songs.length},
              },
            },
      ]);
    } else if (path == '/me/tracks') {
      if (!allowed('user-library-read')) return;
      _page(r, 50, [for (final s in liked) {'added_at': '2026-05-04T10:00:00Z', 'track': s}]);
    } else if (list != null) {
      if (!allowed('playlist-read-private')) return;
      final p = playlists.where((p) => p.id == list).firstOrNull;
      if (p == null) return _json(r, 404, _error(404, 'Resource not found'));
      if (!_opens(p, pass.user)) {
        faults.add('asked for the songs of ${p.name}');
        return _json(r, 403, _error(403, 'Forbidden'));
      }
      _page(r, 100, [for (final s in p.songs) {'added_at': '2026-05-04T10:00:00Z', 'is_local': s?['is_local'] ?? false, 'item': s}]);
    } else {
      faults.add('$path does not exist, or no longer');
      _json(r, 404, _error(404, 'Service not found'));
    }
  }

  static bool _opens(SpotifyList p, String user) => p.owner == user || p.shared.contains(user);

  void _page(HttpRequest r, int most, List<Object?> all) {
    final q = r.uri.queryParameters, limit = int.tryParse(q['limit'] ?? '20') ?? 0, from = int.tryParse(q['offset'] ?? '0') ?? -1;
    if (limit < 1 || limit > most || from < 0) {
      faults.add('no such page: ${r.uri}');
      return _json(r, 400, _error(400, 'Invalid limit'));
    }
    final path = r.uri.replace(queryParameters: {'limit': '$limit', 'offset': '${from + limit}'});
    _json(r, 200, {
      'href': '${accounts.resolveUri(r.uri)}',
      'items': all.skip(from).take(limit).toList(),
      'limit': limit,
      'offset': from,
      'total': all.length,
      'next': from + limit < all.length ? '${accounts.resolveUri(path)}' : null,
      'previous': null,
    });
  }
}

/// What a browser does with Spotify's page once the user has pressed a button there: it goes where it is sent. On a
/// phone [follow] hands an address that is not a web page to the system, which opens the app again.
Future<bool> pretendBrowser(Uri page, {Future<bool> Function(Uri uri)? follow}) async {
  final client = HttpClient();
  try {
    final r = await (await client.getUrl(page)..followRedirects = false).close();
    await r.drain<void>();
    final to = r.headers.value('location');
    if (r.statusCode != 302 || to == null) return true; // an error on Spotify's page, which stays open
    final uri = Uri.parse(to);
    if (!uri.isScheme('http')) return await follow!(uri);
    await (await (await client.getUrl(uri)).close()).drain<void>();
    return true;
  } finally {
    client.close(force: true);
  }
}
