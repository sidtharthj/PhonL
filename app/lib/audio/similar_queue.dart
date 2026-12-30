/// A queue that begins with one song and goes on with others like it, for as long as somebody listens.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/contracts.dart';
import '../core/models.dart';

class SimilarQueue {
  SimilarQueue(this._player, this._music, {DateTime Function()? now}) : _now = now ?? DateTime.now {
    _player.state.addListener(_onPlayer);
  }

  final Player _player;
  final MusicSource _music;
  final DateTime Function() _now;

  /// How such a queue is called. It is also how one is known again after a restart.
  static const _name = 'Songs like ';
  static bool isLabel(String? label) => label?.startsWith(_name) ?? false;

  /// More are fetched once only this many are left to come.
  static const _few = 2;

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
    if (s.status != PlayerStatus.playing && s.status != PlayerStatus.loading) return;
    if (s.queue.length - 1 - s.index > _few) return;
    // On repeat it goes round with the songs it has, once it has any.
    if (s.loop != LoopMode.off && s.queue.length > 1) return;
    if (_again case final again? when _now().isBefore(again) && (_failed == null || _failed == label)) return;
    final seed = s.queue.where((t) => t.isYouTube).lastOrNull;
    if (seed != null) unawaited(_ask(label!, seed));
  }

  Future<void> _ask(String label, Track seed) async {
    _for = label;
    trouble.value = null;
    asking.value = true;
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
      if (fresh.isEmpty) return _wait(label, const Duration(minutes: 1));
      _again = null;
      await _player.addToEnd(fresh);
      // The last song was over before the answer came.
      if (s.ended) await _player.next();
    } catch (e) {
      debugPrint('Similar songs: $e');
      final refused = e is AppFailure &&
          const {FailureKind.rateLimited, FailureKind.blocked, FailureKind.needsVerification}.contains(e.kind);
      refused ? _wait(null, const Duration(minutes: 5)) : _wait(label, const Duration(seconds: 30));
      // A refusal is not argued with: YouTube is left alone for that time, whichever song plays.
      trouble.value = refused
          ? 'YouTube is turning requests from your connection away for now. Similar songs are looked for again in a few minutes.'
          : 'Similar songs could not be fetched. They are looked for again in a moment.';
    } finally {
      if (!_disposed && _for == label) {
        _for = null;
        asking.value = false;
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
bool sameSong(Track a, Track b) => a.id == b.id || _within(a, b) || _within(b, a);

bool _within(Track a, Track b) {
  final title = _words(a.title.replaceAll(_brackets, ' ')), artist = _words(a.artist);
  // The artist is often a part of the title as well.
  final bare = title.length > artist.length && listEquals(title.sublist(0, artist.length), artist) ? title.sublist(artist.length) : title;
  if (bare.isEmpty || artist.isEmpty) return false;
  final all = _words('${b.artist} ${b.title}').toSet();
  // Short titles would be found in longer ones, so the lengths have to be close as well.
  final near = (a.duration - b.duration).abs() < const Duration(seconds: 25);
  return near && artist.every(all.contains) && bare.every(all.contains);
}

final _brackets = RegExp(r'\([^)]*\)|\[[^\]]*\]'), _word = RegExp(r"[\p{L}\p{N}]+", unicode: true);
List<String> _words(String s) => [for (final m in _word.allMatches(s.toLowerCase().replaceAll(RegExp("['’]"), ''))) m[0]!];
