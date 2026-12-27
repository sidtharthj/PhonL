/// Reads the pages YouTube shows a playlist on. YouTube is changing how it describes the songs there, and some pages come
/// one way and some the other, so both are understood.
library;

import 'dart:convert';

/// A song on a playlist, as its row there tells it.
typedef ListedVideo = ({String id, String title, String channel, Duration? duration});

class PlaylistPart {
  const PlaylistPart({this.title, this.videos = const [], this.next, this.refused = false});

  /// Null on all pages but the first.
  final String? title;
  final List<ListedVideo> videos;

  /// What to ask for the page after this one. Null on the last.
  final String? next;

  /// YouTube says there is no such playlist, which it also says of private ones.
  final bool refused;
}

/// The first page, as a browser gets it. Null when it is something else.
PlaylistPart? readPlaylistPage(String html) {
  const start = 'ytInitialData = ';
  final at = html.indexOf(start), end = at < 0 ? -1 : html.indexOf(';</script>', at);
  if (end < 0) return null;
  final Object? j;
  try {
    j = jsonDecode(html.substring(at + start.length, end));
  } on FormatException {
    return null;
  }
  return j is Map<String, Object?> ? readPlaylistPart(j) : null;
}

/// Any page. The later ones come as bare JSON.
PlaylistPart readPlaylistPart(Map<String, Object?> j) {
  final rows = _rows(j['onResponseReceivedActions'] ?? j['onResponseReceivedCommands'] ?? j['contents']) ?? const [];
  return PlaylistPart(
    title: _text(_at(j, ['metadata', 'playlistMetadataRenderer', 'title'])),
    videos: [for (final r in rows) ?_video(r)],
    next: rows.map(_next).nonNulls.firstOrNull,
    refused: rows.isEmpty && _at(j, ['alerts', 0, 'alertRenderer', 'type']) == 'ERROR',
  );
}

/// The first list with songs in it. Playlists that YouTube recommends stand in lists of their own, after it.
List<Object?>? _rows(Object? o) {
  if (o is List) {
    if (o.any((e) => _video(e) != null)) return o;
    for (final e in o) {
      if (_rows(e) case final found?) return found;
    }
  } else if (o is Map) {
    for (final e in o.values) {
      if (e is Map || e is List) {
        if (_rows(e) case final found?) return found;
      }
    }
  }
  return null;
}

ListedVideo? _video(Object? row) {
  if (row is! Map) return null;
  final r = _at(row, ['richItemRenderer', 'content']) ?? row;
  if (_at(r, ['playlistVideoRenderer']) case final Map<Object?, Object?> old) {
    final id = old['videoId'];
    if (id is! String) return null;
    return (
      id: id,
      title: _text(old['title']) ?? '',
      channel: _text(old['shortBylineText']) ?? '',
      duration: _duration(_text(old['lengthText'])),
    );
  }
  final now = _at(r, ['lockupViewModel']);
  if (now is! Map || now['contentType'] != 'LOCKUP_CONTENT_TYPE_VIDEO') return null;
  final id = now['contentId'];
  if (id is! String) return null;
  final about = _at(now, ['metadata', 'lockupMetadataViewModel']);
  return (
    id: id,
    title: _text(_at(about, ['title'])) ?? '',
    channel: _text(_at(about, ['metadata', 'contentMetadataViewModel', 'metadataRows', 0, 'metadataParts', 0, 'text'])) ?? '',
    duration: _badge(now['contentImage']),
  );
}

/// The length stands on the picture, among other badges.
Duration? _badge(Object? o) {
  if (o is List) return o.map(_badge).nonNulls.firstOrNull;
  if (o is! Map) return null;
  if (o['thumbnailBadgeViewModel'] case final Map<Object?, Object?> badge) return _duration(_text(badge['text']));
  return o.values.map(_badge).nonNulls.firstOrNull;
}

/// '3:55' or '1:02:03'. Null for 'LIVE' and the like.
Duration? _duration(String? s) {
  if (s == null || !RegExp(r'^\d{1,3}(:\d\d){1,2}$').hasMatch(s.trim())) return null;
  return Duration(seconds: s.trim().split(':').fold(0, (n, part) => n * 60 + int.parse(part)));
}

String? _next(Object? row) {
  if (row is! Map || !(row.containsKey('continuationItemRenderer') || row.containsKey('continuationItemViewModel'))) return null;
  return _token(row);
}

String? _token(Object? o) {
  if (o is List) return o.map(_token).nonNulls.firstOrNull;
  if (o is! Map) return null;
  if (_at(o, ['continuationCommand', 'token']) case final String token when token.isNotEmpty) return token;
  return o.values.map(_token).nonNulls.firstOrNull;
}

/// Text comes plain, as a simple text, as content, or in runs.
String? _text(Object? o) {
  if (o is String) return o;
  if (o is! Map) return null;
  if (o['simpleText'] ?? o['content'] case final String s) return s;
  if (o['runs'] case final List<Object?> runs) return runs.map((r) => _at(r, ['text'])).whereType<String>().join();
  return null;
}

Object? _at(Object? o, List<Object> path) {
  for (final p in path) {
    if (p is int) {
      if (o is! List || p >= o.length) return null;
      o = o[p];
    } else {
      if (o is! Map) return null;
      o = o[p];
    }
  }
  return o;
}
