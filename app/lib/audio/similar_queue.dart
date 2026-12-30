/// A queue that begins with one song and goes on with others like it, for as long as somebody listens. Those the user has
/// already are among them, but never more than two before the next one that is new.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../bring/match.dart' show performers;
import '../core/contracts.dart';
import '../core/models.dart';

class SimilarQueue {
  SimilarQueue(this._player, this._music, {List<Track> Function()? own, bool Function(Track t)? isHere, DateTime Function()? now})
      : _own = own ?? (() => const []),
        _isHere = isHere ?? ((t) => t.isFile),
        _now = now ?? DateTime.now {
    _player.state.addListener(_onPlayer);
  }

  final Player _player;
  final MusicSource _music;
  final DateTime Function() _now;

  /// The songs the user has, those that matter most first.
  final List<Track> Function() _own;

  /// Whether a song plays without a connection.
  final bool Function(Track t) _isHere;

  /// How such a queue is called. It is also how one is known again after a restart.
  static const _name = 'Songs like ';
  static bool isLabel(String? label) => label?.startsWith(_name) ?? false;

  /// More are fetched once only this many are left to come.
  static const _few = 2;

  /// So many of the user's own may follow each other.
  static const _ownInARow = 2;

  /// How long YouTube is left alone after turning a request away, longer each time in a row. Most often it answers the
  /// next one, but asking on and on would only make it refuse more.
  static const _rests = [Duration(seconds: 30), Duration(minutes: 1), Duration(minutes: 2), Duration(minutes: 5)];
  int _refusals = 0;

  /// The songs of the user's own that were put into queues.
  final _mine = <String>{};
  final _by = <String, Set<String>>{};

  /// A queue that nothing of the user's own goes with, at this length.
  (String, int)? _dry;

  /// Whether YouTube is being asked for more right now.
  final ValueNotifier<bool> asking = ValueNotifier(false);

  /// Why no more songs came, in words for the user, until they are asked for again. Without it a queue that YouTube gave
  /// nothing for would look as if it was meant to be this short.
  final ValueNotifier<String?> trouble = ValueNotifier(null);

  /// The queue that is asked for.
  String? _for;

  /// After a failure: not again before then, for this queue, or for any when YouTube turned it down.
  DateTime? _again;
  String? _failed;
  Timer? _retry;
  bool _disposed = false;

  /// [trouble], when it is about what plays in [s].
  String? troubleOf(PlayerSnapshot s) => isLabel(s.sourceLabel) && s.loop == LoopMode.off ? trouble.value : null;

  Future<void> play(Track t) => _player.playAll([t], label: t.isYouTube ? '$_name${t.title}' : null);

  void _onPlayer() {
    final s = _player.state.value, label = s.sourceLabel;
    if (!isLabel(label) || label == _for) return;
    // After the last song it is tried a few more times, but not for as long as the app is open.
    final going = s.status == PlayerStatus.playing || s.status == PlayerStatus.loading || s.ended && _refusals < _rests.length;
    if (!going) return;
    if (s.queue.length - 1 - s.index > _few) return;
    // On repeat it goes round with the songs it has, once it has any.
    if (s.loop != LoopMode.off && s.queue.length > 1) return;
    if (_again case final again? when _now().isBefore(again) && (_failed == null || _failed == label)) {
      if (trouble.value != null) unawaited(_fill(label!));
      return;
    }
    final seed = s.queue.where((t) => t.isYouTube).lastOrNull;
    if (seed != null) unawaited(_ask(label!, seed));
  }

  Future<void> _ask(String label, Track seed) async {
    _for = label;
    _dry = null;
    trouble.value = null;
    asking.value = true;
    try {
      final found = await _music.related(seed);
      _refusals = 0;
      if (_disposed || _for != label) return;
      final s = _player.state.value;
      // Something else plays by now.
      if (s.sourceLabel != label) return;
      final own = _ownLike(seed, found, s.queue), fresh = <Track>[];
      for (final t in found) {
        if (![...s.queue, ...own, ...fresh].any((o) => sameSong(o, t))) fresh.add(t);
      }
      fresh.isEmpty ? _wait(label, const Duration(minutes: 1)) : _again = null;
      await _add(_mix(own, fresh, s.queue));
    } catch (e) {
      debugPrint('Similar songs: $e');
      if (_disposed || _for != label) return;
      final refused = e is AppFailure &&
          const {FailureKind.rateLimited, FailureKind.blocked, FailureKind.needsVerification}.contains(e.kind);
      // Whichever song plays: a refusal is about all of them.
      refused ? _wait(null, _rests[_refusals.clamp(0, _rests.length - 1)]) : _wait(label, const Duration(seconds: 30));
      if (refused) _refusals++;
      _offline = !refused;
      trouble.value = refused
          ? 'YouTube is turning requests from your connection away for now. New songs are looked for again by themselves.'
          : 'New songs could not be fetched. They are looked for again in a moment.';
      await _fill(label);
    } finally {
      if (!_disposed && _for == label) {
        _for = null;
        asking.value = false;
      }
    }
  }

  bool _offline = false;

  /// While YouTube gives nothing, so many of the user's own that the music goes on.
  Future<void> _fill(String label) async {
    final s = _player.state.value, left = s.queue.length - 1 - s.index;
    if (s.sourceLabel != label || left >= _ownInARow || _dry == (label, s.queue.length)) return;
    final seed = s.queue.lastOrNull;
    if (seed == null) return;
    final own = [
      for (final t in _ownLike(seed, const [], s.queue))
        if (!_offline || _isHere(t)) t,
    ].take(_ownInARow - left).toList();
    if (own.isEmpty) {
      _dry = (label, s.queue.length);
      return;
    }
    _mine.addAll(own.map((t) => t.id));
    await _add(own);
  }

  Future<void> _add(List<Track> songs) async {
    if (songs.isEmpty) return;
    // The last song may have been over before these came.
    final ended = _player.state.value.ended;
    await _player.addToEnd(songs);
    if (ended) await _player.next();
  }

  /// The user's own songs that go with [seed]: by the same artist, or by one that YouTube plays along with it, the
  /// closest first. None of them is in [queue].
  List<Track> _ownLike(Track seed, List<Track> found, List<Track> queue) {
    Set<String> by(Track t) => _by[t.id] ??= performers(t);
    final place = <String, int>{}, ids = <String, int>{};
    for (final (i, t) in found.indexed) {
      ids[t.id] = i + 1;
      for (final name in performers(t)) {
        place.putIfAbsent(name, () => i + 1);
      }
    }
    for (final name in by(seed)) {
      place[name] = 0;
    }
    final like = <String, (Track, int)>{};
    for (final t in _own()) {
      if (!t.isKnown || like.containsKey(t.id)) continue;
      final at = [?ids[t.id], for (final name in by(t)) ?place[name]];
      if (at.isNotEmpty) like[t.id] = (t, at.reduce((a, b) => a < b ? a : b));
    }
    final sorted = [for (final (i, e) in like.values.indexed) (e.$1, e.$2, i)]
      ..sort((a, b) => a.$2 != b.$2 ? a.$2 - b.$2 : a.$3 - b.$3);
    final chosen = <Track>[];
    for (final (t, _, _) in sorted) {
      if (chosen.length == 30) break;
      if (![...queue, ...chosen].any((o) => sameSong(o, t))) chosen.add(t);
    }
    return chosen;
  }

  List<Track> _mix(List<Track> own, List<Track> fresh, List<Track> queue) {
    var row = queue.reversed.takeWhile((t) => _mine.contains(t.id)).length, o = 0, f = 0;
    final all = <Track>[];
    while (true) {
      if (row < _ownInARow && o < own.length) {
        _mine.add(own[o].id);
        all.add(own[o++]);
        row++;
      } else if (f < fresh.length) {
        all.add(fresh[f++]);
        row = 0;
      } else {
        return all;
      }
    }
  }

  void _wait(String? label, Duration time) {
    _failed = label;
    _again = _now().add(time);
    // Nothing else may happen before the last song is over.
    _retry?.cancel();
    _retry = Timer(time + const Duration(seconds: 1), _onPlayer);
  }

  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _player.state.removeListener(_onPlayer);
    asking.dispose();
    trouble.dispose();
  }
}

/// Whether [a] and [b] are the same song, also as another upload: the title and artist of the one are all in the other.
bool sameSong(Track a, Track b) =>
    a.id == b.id ||
    // Short titles would be found in longer ones, so the lengths have to be close as well.
    (a.duration - b.duration).abs() < const Duration(seconds: 25) && (_within(a, b) || _within(b, a));

bool _within(Track a, Track b) {
  final title = _words(a.title.replaceAll(_brackets, ' ')), artist = _words(a.artist);
  // The artist is often a part of the title as well.
  final bare = title.length > artist.length && listEquals(title.sublist(0, artist.length), artist) ? title.sublist(artist.length) : title;
  if (bare.isEmpty || artist.isEmpty) return false;
  final all = _words('${b.artist} ${b.title}').toSet();
  return artist.every(all.contains) && bare.every(all.contains);
}

final _brackets = RegExp(r'\([^)]*\)|\[[^\]]*\]'), _word = RegExp(r"[\p{L}\p{N}]+", unicode: true);
List<String> _words(String s) => [for (final m in _word.allMatches(s.toLowerCase().replaceAll(RegExp("['’]"), ''))) m[0]!];
