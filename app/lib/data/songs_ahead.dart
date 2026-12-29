/// The sound of the songs that play now and next. PhonL plays it from here, without YouTube's player and its video.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/models.dart';
import 'downloads.dart' show SongFetcher;
import 'file_tags.dart';
import 'json_store.dart' show renameFile;

/// What the player needs of it.
abstract interface class Ahead {
  /// Where the song is, when it is here.
  String? pathOf(String trackId);

  /// These are fetched, the first one first, and what was wanted before no longer is.
  void want(List<Track> tracks);

  /// Fetches it before everything else. Answers where it is, or throws [AppFailure].
  /// Whoever waits for another one gets that no more.
  Future<String> get(Track t);

  void close();
}

/// They are no downloads: the user does not see them, and only the last ones are kept. Like those they are fetched one at
/// a time, and a refusal is not argued with. A song that is here already is not fetched again when it is downloaded, so
/// this stands before the real fetcher.
class SongsAhead implements Ahead, SongFetcher {
  SongsAhead({
    required Directory dir,
    required SongFetcher fetcher,
    this.settle = const Duration(seconds: 4),
    this.rest = const Duration(minutes: 15),
    this.haste = const Duration(milliseconds: 600),
    this.keep = 60,
    bool Function()? better,
  })  : _dir = dir,
        _fetcher = fetcher,
        _better = better ?? (() => false);

  /// Before the first of new wishes is fetched, for those who skip through songs.
  final Duration settle;

  /// Before a song is fetched that was chosen right after another one.
  final Duration haste;

  /// After a refusal nothing is fetched for so long.
  final Duration rest;
  final int keep;

  final Directory _dir;
  final SongFetcher _fetcher;

  /// Each of the two sizes has files of its own, so that a change of mind is heard with the next song.
  final bool Function() _better;
  var _wishes = const <Track>[];
  final _asked = <Track, Completer<String>>{};
  final _failed = <String>{};
  Track? _current;
  Timer? _soon;
  final _sinceAsked = Stopwatch();
  ({AppFailure why, DateTime until})? _resting;
  bool _working = false, _closed = false;

  static const _unfinished = '.part';
  String _path(String trackId) => p.join(_dir.path, '${sha1.convert(utf8.encode(trackId))}${_better() ? '-better' : ''}.song');

  @override
  String? pathOf(String trackId) {
    final path = _path(trackId);
    return File(path).existsSync() ? path : null;
  }

  @override
  void want(List<Track> tracks) {
    if (_closed) return;
    _wishes = [for (final t in tracks) if (t.isYouTube) t];
    _soon?.cancel();
    _soon = _next() == null ? null : Timer(settle, _work);
  }

  @override
  Future<String> get(Track t) async {
    if (pathOf(t.id) case final path?) return path;
    if (_refusal case final f?) throw f;
    if (_closed) throw const AppFailure(FailureKind.unknown, 'The app is closing.');
    final asked = _asked[t] ??= Completer<String>()..future.ignore();
    // What was on its way for something else makes room.
    _wishes = const [];
    _soon?.cancel();
    for (final other in [..._asked.keys.where((o) => o != t)]) {
      _asked.remove(other)!.completeError(const AppFailure(FailureKind.unknown, 'Another song was chosen.'));
    }
    final hasty = _sinceAsked.isRunning && _sinceAsked.elapsed < const Duration(seconds: 2);
    _sinceAsked
      ..reset()
      ..start();
    if (hasty) {
      _soon = Timer(haste, _work);
    } else {
      unawaited(_work());
    }
    return asked.future;
  }

  AppFailure? get _refusal {
    if (_resting case final r? when DateTime.now().isBefore(r.until)) return r.why;
    return _resting = null;
  }

  Track? _next() =>
      _asked.keys.firstOrNull ?? _wishes.where((t) => !_failed.contains(t.id) && pathOf(t.id) == null).firstOrNull;

  Future<void> _work() async {
    if (_working) return;
    _working = true;
    while (!_closed && _refusal == null) {
      final t = _current = _next();
      if (t == null) break;
      try {
        await _bring(t);
        if (pathOf(t.id) case final path?) _asked.remove(t)?.complete(path);
      } catch (e) {
        final f = e is AppFailure ? e : AppFailure(FailureKind.unknown, 'The song could not be fetched.', e);
        if (kDebugMode) debugPrint('Ahead: $f');
        // Without a connection, say, the next song is soon enough to try again.
        f.kind == FailureKind.unavailable ? _failed.add(t.id) : _wishes = const [];
        _asked.remove(t)?.completeError(f);
        if (const {FailureKind.needsVerification, FailureKind.rateLimited, FailureKind.blocked}.contains(f.kind)) {
          _resting = (why: f, until: DateTime.now().add(rest));
        }
      }
    }
    _working = false;
    _current = null;
    if (_refusal case final f?) _giveUp(f);
  }

  void _giveUp(AppFailure f) {
    final asked = [..._asked.values];
    _asked.clear();
    for (final a in asked) {
      a.completeError(f);
    }
  }

  Future<void> _bring(Track t) async {
    final path = _path(t.id), part = File('$path$_unfinished');
    bool stopped() => _closed || !_asked.containsKey(t) && !_wishes.contains(t);
    try {
      await _dir.create(recursive: true);
      await _fetcher.fetch(t.nativeId, part, onProgress: (_) {}, stopped: stopped);
      if (stopped()) return;
      if (!await isSong(part)) throw const AppFailure(FailureKind.unavailable, 'YouTube sent something that is not a song.');
      await renameFile(part, path);
      await _tidy();
    } on FileSystemException catch (e) {
      throw AppFailure(FailureKind.storage, 'The song could not be saved. Check that this device has free space.', e);
    } finally {
      try {
        if (await part.exists()) await part.delete();
      } on FileSystemException {
        // Written over next time.
      }
    }
  }

  /// Keeps the newest, and those that are wanted.
  Future<void> _tidy() async {
    final wanted = {for (final t in [..._wishes, ..._asked.keys, ?_current]) _path(t.id)};
    try {
      final files = [
        await for (final f in _dir.list(followLinks: false))
          if (f is File) (file: f, at: (await f.stat()).modified),
      ]..sort((a, b) => b.at.compareTo(a.at));
      for (final f in files.skip(keep)) {
        if (!wanted.contains(f.file.path)) await f.file.delete();
      }
    } on FileSystemException catch (e) {
      debugPrint('Ahead: $e');
    }
  }

  @override
  Future<void> fetch(String videoId, File to,
      {required void Function(double done) onProgress, required bool Function() stopped, bool picture = false}) async {
    if (picture ? null : pathOf('youtube:$videoId') case final path?) {
      try {
        await File(path).copy(to.path);
        return onProgress(1);
      } on FileSystemException {
        // The system may clear this folder at any time.
      }
    }
    return _fetcher.fetch(videoId, to, onProgress: onProgress, stopped: stopped, picture: picture);
  }

  @override
  void close() {
    _closed = true;
    _soon?.cancel();
    _giveUp(const AppFailure(FailureKind.unknown, 'The app is closing.'));
  }
}
