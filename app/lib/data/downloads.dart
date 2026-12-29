/// Songs from YouTube that are kept on this device, and those on their way.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/models.dart';
import 'codec.dart';
import 'file_tags.dart';
import 'json_store.dart';

abstract interface class SongFetcher {
  /// Writes the sound of the video to [to]. Throws [AppFailure] only. Returns early, with the file unfinished, soon
  /// after [stopped] says so.
  Future<void> fetch(String videoId, File to,
      {required void Function(double done) onProgress, required bool Function() stopped});
}

enum DownloadStage { none, waiting, running, done, failed }

/// Fetches one song at a time. The files belong to the app and stay on this device: neither the sync nor a backup
/// takes them along. What is still waiting when the app closes is not remembered.
class Downloads extends ChangeNotifier {
  Downloads._(this._dir, this._fetcher) {
    _store = JsonStore(_dir, 'index', () => [for (final t in _songs) t.toJson()], isValid: (x) => x is List);
  }

  final Directory _dir;
  final SongFetcher _fetcher;
  late final JsonStore _store;

  List<Track> _songs = const [];
  final _waiting = <Track>[];
  final _failed = <Track, AppFailure>{};
  Track? _current;
  double _progress = 0;
  bool _stopped = false, _working = false, _closed = false;

  /// Told in a sentence when the songs that were asked for are here, or why they are not.
  void Function(String news)? onNews;

  /// Throws [AppFailure] when [dir] cannot be used.
  static Future<Downloads> open({required Directory dir, required SongFetcher fetcher}) async {
    final d = Downloads._(dir.absolute, fetcher);
    try {
      await dir.create(recursive: true);
      await for (final f in dir.list(followLinks: false)) {
        if (f is File && f.path.endsWith(_unfinished)) await f.delete();
      }
    } on FileSystemException catch (e) {
      throw AppFailure(FailureKind.storage, 'The downloads on this device could not be opened.', e);
    }
    final songs = <Track>{};
    for (final item in (await d._store.load()).items as List? ?? const []) {
      try {
        final t = storedTrack(item);
        if (t.isYouTube && File(d._path(t.id)).existsSync()) songs.add(t);
      } catch (_) {
        continue; // costs this song, not the whole list
      }
    }
    d._songs = List.unmodifiable(songs);
    return d;
  }

  static const _unfinished = '.part';

  /// Ids differ in capitals only at times, which Windows and the Mac do not tell apart in a file name.
  String _path(String trackId) => p.join(_dir.path, '${sha1.convert(utf8.encode(trackId))}.m4a');

  /// Newest first.
  List<Track> get songs => _songs;

  /// The one being fetched first, then those after it.
  List<Track> get coming => [if (!_stopped) ?_current, ..._waiting];
  List<Track> get failed => [..._failed.keys];

  /// How much of the song being fetched is here, from 0 to 1.
  double get progress => _progress;

  DownloadStage stage(Track t) => _songs.contains(t)
      ? DownloadStage.done
      : t == _current && !_stopped
          ? DownloadStage.running
          : _waiting.contains(t)
              ? DownloadStage.waiting
              : _failed.containsKey(t)
                  ? DownloadStage.failed
                  : DownloadStage.none;

  /// Where the song is on this device, when it is.
  String? pathOf(String trackId) {
    if (!_songs.any((t) => t.id == trackId)) return null;
    final path = _path(trackId);
    return File(path).existsSync() ? path : null;
  }

  Set<Track> _fresh(Iterable<Track> tracks) => {
        for (final t in tracks)
          if (t.isYouTube && const {DownloadStage.none, DownloadStage.failed}.contains(stage(t))) t,
      };

  /// How many of [tracks] could still be fetched.
  int missing(Iterable<Track> tracks) => _fresh(tracks).length;

  /// Returns how many of [tracks] will be fetched: not the user's own files, and not what is here or on its way.
  int add(Iterable<Track> tracks) {
    if (_closed) return 0;
    final fresh = _fresh(tracks);
    if (fresh.isEmpty) return 0;
    fresh.forEach(_failed.remove);
    _waiting.addAll(fresh);
    unawaited(_work());
    _notify();
    return fresh.length;
  }

  /// Takes the song off this device, or gives up fetching it.
  Future<void> remove(Track t) async {
    _failed.remove(t);
    _waiting.remove(t);
    if (t == _current) _stopped = true;
    if (_songs.contains(t)) {
      try {
        final file = File(_path(t.id));
        if (await file.exists()) await file.delete();
      } on FileSystemException catch (e) {
        throw AppFailure(FailureKind.storage, 'This song is in use. Play another one, then remove it.', e);
      }
      _songs = List.unmodifiable(_songs.where((x) => x != t));
      _notify();
      await _store.save();
    }
    _notify();
  }

  /// These concern every song, not the one that met them, so the others are not even tried.
  static const _forAll = {
    FailureKind.offline, FailureKind.needsVerification, FailureKind.blocked, FailureKind.rateLimited, FailureKind.storage, //
  };

  Future<void> _work() async {
    if (_working) return;
    _working = true;
    var here = 0;
    AppFailure? trouble;
    while (_waiting.isNotEmpty && !_closed) {
      final t = _current = _waiting.removeAt(0);
      _progress = 0;
      _stopped = false;
      _notify();
      try {
        if (await _fetch(t)) here++;
      } catch (e) {
        final f = e is AppFailure ? e : AppFailure(FailureKind.unknown, 'The song could not be downloaded. Try again in a moment.', e);
        if (!_stopped) {
          _failed[t] = trouble = f;
          if (_forAll.contains(f.kind)) {
            for (final other in _waiting) {
              _failed[other] = f;
            }
            _waiting.clear();
          }
        }
      }
      _current = null;
    }
    _working = _stopped = false;
    _notify();
    if (_closed) return;
    if (trouble != null) {
      onNews?.call(trouble.message);
    } else if (here > 0) {
      onNews?.call(here == 1 ? 'The song is downloaded.' : '$here songs are downloaded.');
    }
  }

  /// False when it was stopped on the way.
  Future<bool> _fetch(Track t) async {
    final path = _path(t.id), part = File('$path$_unfinished');
    bool stopped() => _stopped || _closed;
    try {
      await _fetcher.fetch(t.nativeId, part, stopped: stopped, onProgress: (done) {
        final before = (_progress * 100).floor();
        _progress = done.clamp(0, 1).toDouble();
        if ((_progress * 100).floor() != before) _notify();
      });
      if (stopped()) return false;
      if (!await isSong(part)) {
        throw const AppFailure(FailureKind.unavailable, 'YouTube sent something that is not a song, so it was not kept.');
      }
      await renameFile(part, path);
      _songs = List.unmodifiable([t, ..._songs]);
      try {
        await _store.save();
      } catch (_) {
        _songs = List.unmodifiable(_songs.where((x) => x != t));
        await File(path).delete();
        rethrow;
      }
      return true;
    } on FileSystemException catch (e) {
      throw AppFailure(FailureKind.storage, 'The song could not be saved. Check that this device has free space.', e);
    } finally {
      try {
        if (await part.exists()) await part.delete();
      } on FileSystemException {
        // The next start clears it away.
      }
    }
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  /// Gives up what is on its way and saves the list. It cannot be used afterwards.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _store.flush();
    } finally {
      dispose();
    }
  }
}
