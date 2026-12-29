/// Finds another upload of a song whose own is gone, or may not be played here.
library;

import '../core/contracts.dart';
import '../core/models.dart';
import 'match.dart';

/// Another upload of [t], none of [not]. Null when there is none that is surely the same song.
typedef AnotherUpload = Future<Track?> Function(Track t, Set<String> not);

class OtherUploads {
  OtherUploads(this._music);
  final MusicSource _music;

  /// What the searches brought, so that a song is looked for once only.
  final _found = <String, List<Track>>{};
  static const _most = 100;

  /// Throws [AppFailure] only.
  Future<Track?> of(Track t, Set<String> not) async {
    final song = sameSong(t);
    var found = _found[t.id];
    if (found == null) {
      found = await _music.search(searchWords(song), limit: 15);
      if (_found.length >= _most) _found.remove(_found.keys.first);
      // YouTube now and then answers with nothing at all, which is not worth remembering.
      if (found.isNotEmpty) _found[t.id] = found;
    }
    final match = bestMatch(song, [for (final x in found) if (x != t && !not.contains(x.id)) x]);
    return match.sure ? match.track : null;
  }
}
