/// What YouTube Music, or YouTube itself, would play after a song, and the songs it finds.
library;

typedef RadioSong = ({String id, String title, String artist, Duration duration});

/// Reads the answer to "what comes next" of either of the two. Songs that cannot be played are left out.
List<RadioSong> readRadio(Object? answer) => [
      for (final row in _all(answer, 'playlistPanelVideoRenderer'))
        if (row case {'videoId': final String id} when !row.containsKey('unplayableText'))
          if (_length(_text(row['lengthText'])) case final duration? when duration > Duration.zero)
            (id: id, title: _text(row['title']), artist: _artist(row['longBylineText']), duration: duration),
    ];

/// Reads the answer to a search of YouTube Music for songs only.
List<RadioSong> readSongs(Object? answer) => [
      for (final row in _all(answer, 'musicResponsiveListItemRenderer'))
        if (row case {'playlistItemData': {'videoId': final String id}, 'flexColumns': [final title, final about, ...]})
          if (_length(_runs(_column(about)).lastOrNull ?? '') case final duration? when duration > Duration.zero)
            (id: id, title: _text(_column(title)), artist: _artist(_column(about)), duration: duration),
    ];

Object? _column(Object? column) => switch (column) {
      {'musicResponsiveListItemFlexColumnRenderer': {'text': final text}} => text,
      _ => null,
    };

Iterable<Map<String, Object?>> _all(Object? node, String key) sync* {
  if (node is Map<String, Object?>) {
    for (final MapEntry(key: k, :value) in node.entries) {
      if (k == key && value is Map<String, Object?>) {
        yield value;
      } else {
        yield* _all(value, key);
      }
    }
  } else if (node is List) {
    for (final n in node) {
      yield* _all(n, key);
    }
  }
}

List<String> _runs(Object? text) => switch (text) {
      {'runs': final List<Object?> runs} => [for (final r in runs) if (r case {'text': final String s}) s],
      {'simpleText': final String s} => [s],
      _ => const [],
    };

String _text(Object? text) => _runs(text).join();

/// The artists come first, and after a dot the album or how often it was seen.
String _artist(Object? text) => _runs(text).takeWhile((s) => s.trim() != '•').join();

/// 3:39 or 1:02:03.
Duration? _length(String s) {
  final parts = [for (final p in s.split(':')) int.tryParse(p.trim())];
  if (parts.length < 2 || parts.length > 3 || parts.contains(null)) return null;
  return Duration(seconds: parts.fold(0, (sum, p) => sum * 60 + p!));
}
