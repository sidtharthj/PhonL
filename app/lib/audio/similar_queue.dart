/// A queue that begins with one song and goes on with others like it, for as long as somebody listens. They are new ones
/// from YouTube. Only when it gives none until the last song is nearly over do songs follow that the user has already.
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
    _player.position.addListener(_onPosition);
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

  /// So many of the user's own are added at a time. Meanwhile YouTube is asked again.
  static const _ownAtOnce = 2;

  /// So long before the end of the last song YouTube is asked once more, whatever the wait.
  static const _lastCall = Duration(seconds: 15);

  /// How long YouTube is left alone after turning a request away, longer each time in a row. Most often it answers the
  /// next one, but asking on and on would only make it refuse more.
  static const _rests = [Duration(seconds: 30), Duration(minutes: 1), Duration(minutes: 2), Duration(minutes: 5)];

  /// Tries in a row that brought nothing.
  int _fails = 0;

  final _by = <String, Set<String>>{};

  /// What YouTube gave last, and for which queue.
  (String, List<Track>)? _found;

  /// The queue, and its length, that had its last call.
  (String, int)? _called;

  /// Whether more are being looked for, the waits between two tries included.
  final ValueNotifier<bool> asking = ValueNotifier(false);

  /// Why nothing follows, in words for the user, once everything was tried. Without it a queue that YouTube gave nothing
  /// for would look as if it was meant to be this short.
  final ValueNotifier<String?> trouble = ValueNotifier(null);

  /// The queue that is asked for.
  String? _for;

  /// After a failure: not again before then, for this queue, or for any when YouTube turned it down.
  DateTime? _again;
  String? _failed;
  Timer? _retry;
  bool _disposed = false;

  Future<void> play(Track t) {
    _called = null;
    trouble.value = null;
    return _player.playAll([t], label: t.isYouTube ? '$_name${t.title}' : null);
  }

  static int _left(PlayerSnapshot s) => s.queue.length - 1 - s.index;

  void _onPlayer() {
    final s = _player.state.value, label = s.sourceLabel;
    // On repeat it goes round with the songs it has, once it has any.
    if (!isLabel(label) || _left(s) > _few || s.loop != LoopMode.off && s.queue.length > 1) return _rest();
    if (label == _for) return;
    // After the last song it is tried a few more times, but not for as long as the app is open.
    final going = s.status == PlayerStatus.playing || s.status == PlayerStatus.loading || s.ended && _fails < _rests.length;
    if (!going) return;
    // Another queue has nothing to do with what went wrong for the one before.
    if (_called != null && _called != (label, s.queue.length)) trouble.value = null;
    if (_again case final again? when _now().isBefore(again) && (_failed == null || _failed == label)) {
      if (trouble.value == null) asking.value = true;
      if (s.ended) _callLast(s);
      return;
    }
    _askFor(s);
  }

  void _onPosition() {
    final s = _player.state.value;
    if (_for == null && isLabel(s.sourceLabel) && s.loop == LoopMode.off && _nearEnd(s)) _callLast(s);
  }

  /// Whether the queue is over, or will be in a moment.
  bool _nearEnd(PlayerSnapshot s) {
    if (_left(s) > 0) return false;
    if (s.ended) return true;
    final length = _player.duration.value;
    return s.status == PlayerStatus.playing && length > Duration.zero && length - _player.position.value <= _lastCall;
  }

  void _callLast(PlayerSnapshot s) {
    if (_called != (s.sourceLabel!, s.queue.length)) _askFor(s);
  }

  void _rest() {
    asking.value = false;
    trouble.value = null;
  }

  void _askFor(PlayerSnapshot s) {
    final seed = s.queue.where((t) => t.isYouTube).lastOrNull;
    if (seed != null) unawaited(_ask(s.sourceLabel!, seed));
  }

  Future<void> _ask(String label, Track seed) async {
    _for = label;
    // After everything was tried the reason stays until there are songs.
    if (trouble.value == null) asking.value = true;
    try {
      final found = await _music.related(seed);
      if (_disposed || _for != label) return;
      final s = _player.state.value;
      // Something else plays by now.
      if (s.sourceLabel != label) return;
      final fresh = <Track>[];
      for (final t in found) {
        if (![...s.queue, ...fresh].any((o) => sameSong(o, t))) fresh.add(t);
      }
      if (fresh.isEmpty) {
        _fails++;
        _wait(label, const Duration(minutes: 1));
        return await _fallBack(label, 'No songs like this one were found.');
      }
      _fails = 0;
      _again = null;
      _found = (label, found);
      _rest();
      await _add(fresh);
    } catch (e) {
      debugPrint('Similar songs: $e');
      if (_disposed || _for != label) return;
      final refused = e is AppFailure &&
          const {FailureKind.rateLimited, FailureKind.blocked, FailureKind.needsVerification}.contains(e.kind);
      // Whichever song plays: a refusal is about all of them.
      refused ? _wait(null, _rests[_fails.clamp(0, _rests.length - 1)]) : _wait(label, const Duration(seconds: 30));
      _fails++;
      await _fallBack(
        label,
        refused
            ? 'YouTube is turning requests from your connection away for now, so no similar songs could be added.'
            : 'Similar songs could not be fetched.',
        offline: !refused,
      );
    } finally {
      if (!_disposed && _for == label) _for = null;
    }
  }

  /// YouTube gave nothing. As long as the last song goes on there is time for another try. After that the user's own songs
  /// follow, without a connection those on the device, and if none goes with it the user is told [why].
  Future<void> _fallBack(String label, String why, {bool offline = false}) async {
    final s = _player.state.value;
    if (s.sourceLabel != label || !_nearEnd(s)) return;
    _called = (label, s.queue.length);
    final own = [
      for (final t in _ownLike(s.queue.last, s.queue, _found?.$1 == label ? _found!.$2 : const []))
        if (!offline || _isHere(t)) t,
    ];
    if (own.isEmpty) {
      asking.value = false;
      trouble.value = '$why You can still try a song from the search.';
      return;
    }
    trouble.value = null;
    asking.value = true;
    await _add(own.take(_ownAtOnce).toList());
  }

  Future<void> _add(List<Track> songs) async {
    // The last song may have been over before these came.
    final ended = _player.state.value.ended;
    await _player.addToEnd(songs);
    if (ended) await _player.next();
  }

  /// The user's own songs that go with [seed]: by the same artist, or by one that YouTube played along with it before, as
  /// in [found], the closest first. None of them is in [queue].
  List<Track> _ownLike(Track seed, List<Track> queue, List<Track> found) {
    Set<String> by(Track t) => _by[t.id] ??= performers(t);
    final place = <String, int>{for (final name in by(seed)) name: 0};
    for (final (i, t) in found.indexed) {
      for (final name in by(t)) {
        place.putIfAbsent(name, () => i + 1);
      }
    }
    final like = <String, (Track, int)>{};
    for (final t in _own()) {
      if (!t.isKnown || like.containsKey(t.id)) continue;
      final at = [for (final name in by(t)) ?place[name]];
      if (at.isNotEmpty) like[t.id] = (t, at.reduce((a, b) => a < b ? a : b));
    }
    final sorted = [for (final (i, e) in like.values.indexed) (e.$1, e.$2, i)]
      ..sort((a, b) => a.$2 != b.$2 ? a.$2 - b.$2 : a.$3 - b.$3);
    final chosen = <Track>[];
    for (final (t, _, _) in sorted) {
      if (![...queue, ...chosen].any((o) => sameSong(o, t))) chosen.add(t);
    }
    return chosen;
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
    _player.position.removeListener(_onPosition);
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
