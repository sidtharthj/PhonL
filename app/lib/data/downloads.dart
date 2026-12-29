/// Songs from YouTube that are kept on this device, and those on their way.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../bring/other_uploads.dart' show AnotherUpload;
import '../core/models.dart';
import 'codec.dart';
import 'file_tags.dart';
import 'json_store.dart';

abstract interface class SongFetcher {
  /// Writes the sound of the video to [to], or with [picture] only its picture. Throws [AppFailure] only. Returns
  /// early, with the file unfinished, soon after [stopped] says so.
  Future<void> fetch(String videoId, File to,
      {required void Function(double done) onProgress, required bool Function() stopped, bool picture = false});
}

/// Gets the picture at an address.
typedef CoverFetcher = Future<Uint8List> Function(String url);

enum DownloadStage { none, waiting, running, done, failed }

/// [between] two songs, so that YouTube is not hurried. After a refusal and without a connection everything waits,
/// longer each time it happens again: [refused], [offline]. [start] is how long the row from last time waits.
typedef DownloadPaces = ({Duration start, Duration between, List<Duration> refused, List<Duration> offline});

/// Why nothing is fetched just now, and when it goes on by itself.
typedef DownloadBreak = ({AppFailure why, DateTime until});

/// Fetches one song at a time. The files belong to the app and stay on this device: neither the sync nor a backup
/// takes them along.
///
/// A refusal is never argued with. The song goes to the end of the row, and the row waits. It is remembered when the
/// app closes, and so is the wait.
class Downloads extends ChangeNotifier {
  Downloads._(this._dir, this._fetcher, this._another, this._paces, this._cover) {
    _store = JsonStore(_dir, 'index', () => [for (final t in _songs) {...t.toJson(), 'from': ?_from[t.id]?.toJson()}],
        isValid: (x) => x is List);
    _row = JsonStore(_dir, 'waiting', () => _atClose ?? _rowNow(), isValid: (x) => x is Map && x['songs'] is List);
  }

  static const DownloadPaces usual = (
    start: Duration(seconds: 10),
    between: Duration(seconds: 4),
    refused: [
      Duration(minutes: 5), Duration(minutes: 15), Duration(minutes: 30), Duration(hours: 1), Duration(hours: 2), Duration(hours: 4), //
    ],
    offline: [Duration(minutes: 1), Duration(minutes: 2), Duration(minutes: 5), Duration(minutes: 10)],
  );

  /// How often one song may be refused before it counts as failed, and how many of its uploads are tried.
  static const _patience = 6, _uploads = 3;

  final Directory _dir;
  final SongFetcher _fetcher;
  final AnotherUpload? _another;
  final DownloadPaces _paces;
  final CoverFetcher? _cover;
  late final JsonStore _store, _row;

  final _kept = ValueNotifier<List<Track>>(const []);
  Set<Track> _keptSet = const {};
  List<Track> get _songs => _kept.value;
  set _songs(List<Track> all) {
    _keptSet = all.toSet();
    _kept.value = all;
  }

  final _waiting = <Track>[];

  /// Those the user wants with their video, until it is here. A song that is here already may wait for its video.
  final _withVideo = <Track>{};
  final _failed = <Track, AppFailure>{};

  /// Where the sound came from, for songs whose own upload could not be had. By their id.
  final _from = <String, Track>{};
  final _refusals = <Track, int>{};
  DownloadBreak? _break;
  Timer? _goOn, _coversLater;

  /// How many breaks there were in a row, and whether the user is waiting to hear about the next.
  int _breaks = 0;
  bool _tell = true;
  Map<String, Object?>? _atClose;
  Track? _current;
  double _progress = 0;
  bool _stopped = false, _working = false, _closed = false;

  /// Told in a sentence when the songs that were asked for are here, or why they are not.
  void Function(String news)? onNews;

  /// Throws [AppFailure] when [dir] cannot be used.
  static Future<Downloads> open(
      {required Directory dir, required SongFetcher fetcher, AnotherUpload? another, DownloadPaces paces = usual, CoverFetcher? cover}) async {
    final d = Downloads._(dir.absolute, fetcher, another, paces, cover);
    try {
      await dir.create(recursive: true);
      await for (final f in dir.list(followLinks: false)) {
        if (f is! File || !p.basename(f.path).contains(_unfinished)) continue;
        try {
          await f.delete();
        } on PathNotFoundException {
          continue; // gone already, which is just as well
        }
      }
    } on FileSystemException catch (e) {
      throw AppFailure(FailureKind.storage, 'The downloads on this device could not be opened.', e);
    }
    final songs = <Track>{};
    for (final item in (await d._store.load()).items as List? ?? const []) {
      try {
        final t = storedTrack(item);
        if (!t.isYouTube || !File(d._path(t.id)).existsSync()) continue;
        songs.add(t);
        if (item case {'from': final Object from}) d._from[t.id] = storedTrack(from);
      } catch (_) {
        continue; // costs this song, not the whole list
      }
    }
    d._songs = List.unmodifiable(songs);
    d._restoreRow((await d._row.load()).items as Map?);
    unawaited(d._fillCovers());
    return d;
  }

  Map<String, Object?> _rowNow() => {
        'songs': [for (final t in coming) {...t.toJson(), if (_withVideo.contains(t)) 'video': true}],
        // Being offline says nothing about the next start.
        if (_break case final b? when b.why.kind != FailureKind.offline) ...{
          'until': b.until.millisecondsSinceEpoch,
          'breaks': _breaks,
        },
      };

  /// Trouble with it costs the row only, and is no reason to stop.
  void _saveRow() => _row.save().ignore();

  void _restoreRow(Map? row) {
    for (final item in row?['songs'] as List? ?? const []) {
      try {
        final t = storedTrack(item);
        final video = item is Map && item['video'] == true;
        if (!t.isYouTube || _waiting.contains(t) || _songs.contains(t) && !(video && videoOf(t.id) == null)) continue;
        if (video) _withVideo.add(t);
        _waiting.add(t);
      } catch (_) {
        continue;
      }
    }
    if (_waiting.isEmpty) return;
    _tell = false;
    var wait = _paces.start;
    if (row?['until'] case final int ms) {
      final left = DateTime.fromMillisecondsSinceEpoch(ms).difference(DateTime.now());
      // The clock of the device may have been changed meanwhile.
      if (left > wait && left <= _paces.refused.last) {
        wait = left;
        _breaks = row?['breaks'] is int ? (row!['breaks']! as int).clamp(0, _paces.refused.length) : 1;
        _break = (
          why: const AppFailure(FailureKind.rateLimited, 'YouTube refused the last download.'),
          until: DateTime.now().add(left),
        );
      }
    }
    _goOn = Timer(wait, _resume);
  }

  void _resume() {
    _goOn?.cancel();
    _goOn = null;
    _break = null;
    unawaited(_work());
    _notify();
  }

  /// Null while songs are being fetched, or there are none to fetch.
  DownloadBreak? get onBreak => _waiting.isEmpty ? null : _break;

  /// Ends the break, at the user's wish.
  void tryNow() {
    if (_closed || _break == null) return;
    _tell = true;
    _resume();
  }

  /// The upload the sound of [t] is from, when it is not its own.
  Track? from(Track t) => _from[t.id];

  static const _unfinished = '.part';

  /// Ids differ in capitals only at times, which Windows and the Mac do not tell apart in a file name.
  String _path(String trackId) => p.join(_dir.path, '${sha1.convert(utf8.encode(trackId))}.m4a');

  /// The video lies beside the song and has no sound of its own.
  String _videoPath(String trackId) => p.setExtension(_path(trackId), '.mp4');

  /// So that a song has its cover without a connection too.
  String _coverPath(String trackId) => p.setExtension(_path(trackId), '.jpg');

  /// The cover that is kept for the picture at [url], when it belongs to a song on this device.
  String? coverOf(String url) {
    for (final t in _songs) {
      if (t.artUrl != url) continue;
      final path = _coverPath(t.id);
      if (File(path).existsSync()) return path;
    }
    return null;
  }

  /// False when it could not be had just now. A song without its cover is still a song.
  Future<bool> _saveCover(Track t) async {
    final get = _cover, url = t.artUrl, path = _coverPath(t.id);
    if (get == null || url == null) return true;
    final part = File('$path$_unfinished');
    try {
      if (await File(path).exists()) return true;
      final bytes = await get(url);
      final picture = bytes.length > 3 && bytes[0] == 0xff && bytes[1] == 0xd8;
      if (!picture || _closed || !_songs.contains(t)) return true;
      await part.writeAsBytes(bytes, flush: true);
      await renameFile(part, path);
      // It may have been taken off this device meanwhile.
      if (!_songs.contains(t)) await File(path).delete();
      return true;
    } catch (e) {
      debugPrint('A cover could not be kept: $e');
      return false;
    }
  }

  /// For songs that earlier versions downloaded, and those whose cover could not be had at the time.
  Future<void> _fillCovers() async {
    if (_cover == null) return;
    _coversLater?.cancel();
    var troubles = 0;
    for (final t in _songs) {
      if (_closed) return;
      if (await _saveCover(t)) {
        troubles = 0;
      } else if (++troubles == 3) {
        break; // there is no connection, most likely
      }
    }
    if (troubles > 0 && !_closed) _coversLater = Timer(const Duration(minutes: 10), () => unawaited(_fillCovers()));
  }

  /// Newest first.
  List<Track> get songs => _songs;

  /// The same, for those who only want to hear when a song has come or gone.
  ValueListenable<List<Track>> get kept => _kept;
  bool isKept(Track t) => _keptSet.contains(t);

  /// The one being fetched first, then those after it.
  List<Track> get coming => [if (!_stopped) ?_current, ..._waiting];
  List<Track> get failed => [..._failed.keys];
  AppFailure? whyNot(Track t) => _failed[t];

  /// How much of the song being fetched is here, from 0 to 1.
  double get progress => _progress;

  DownloadStage stage(Track t) => t == _current && !_stopped
      ? DownloadStage.running
      : _waiting.contains(t)
          ? DownloadStage.waiting
          : _songs.contains(t)
              ? DownloadStage.done
              : _failed.containsKey(t)
                  ? DownloadStage.failed
                  : DownloadStage.none;

  /// Where the song is on this device, when it is.
  String? pathOf(String trackId) {
    if (!_songs.any((t) => t.id == trackId)) return null;
    final path = _path(trackId);
    return File(path).existsSync() ? path : null;
  }

  /// Where the song's video is, when it was downloaded with it.
  String? videoOf(String trackId) {
    if (pathOf(trackId) == null) return null;
    final path = _videoPath(trackId);
    return File(path).existsSync() ? path : null;
  }

  Set<Track> _fresh(Iterable<Track> tracks, {bool video = false}) => {
        for (final t in tracks)
          if (t.isYouTube)
            if (switch (stage(t)) {
              DownloadStage.none || DownloadStage.failed => true,
              DownloadStage.done => video && videoOf(t.id) == null,
              _ => false,
            })
              t,
      };

  /// How many of [tracks] could still be fetched.
  int missing(Iterable<Track> tracks) => _fresh(tracks).length;

  /// Returns how many of [tracks] will be fetched: not the user's own files, and not what is here or on its way. Only
  /// their sound, unless the user asked for the [video] too.
  int add(Iterable<Track> tracks, {bool video = false}) {
    if (_closed) return 0;
    final fresh = _fresh(tracks, video: video);
    if (fresh.isEmpty) return 0;
    video ? _withVideo.addAll(fresh) : _withVideo.removeAll(fresh);
    fresh.forEach(_failed.remove);
    fresh.forEach(_refusals.remove);
    _waiting.addAll(fresh);
    _tell = true;
    if (_break == null) unawaited(_work());
    _saveRow();
    _notify();
    return fresh.length;
  }

  /// Whether a failed song was to come with its video.
  bool wantedVideo(Track t) => _withVideo.contains(t);

  /// Takes the song off this device, or gives up fetching it. A song that only waits for its video stays.
  Future<void> remove(Track t) async {
    final coming = _waiting.contains(t) || t == _current && !_stopped;
    _failed.remove(t);
    _waiting.remove(t);
    _withVideo.remove(t);
    if (t == _current) _stopped = true;
    _saveRow();
    if (_songs.contains(t) && !coming) {
      try {
        for (final path in [_videoPath(t.id), _path(t.id), _coverPath(t.id)]) {
          if (await File(path).exists()) await File(path).delete();
        }
      } on FileSystemException catch (e) {
        throw AppFailure(FailureKind.storage, 'This song is in use. Play another one, then remove it.', e);
      }
      _songs = List.unmodifiable(_songs.where((x) => x != t));
      _from.remove(t.id);
      _notify();
      await _store.save();
    }
    _notify();
  }

  /// These concern every song, not the one that met them, and pass with time. What the app itself did not accept has
  /// no cause and concerns that song only.
  static bool _passes(AppFailure f) => switch (f.kind) {
        FailureKind.offline || FailureKind.needsVerification || FailureKind.rateLimited => true,
        FailureKind.blocked => f.cause != null,
        _ => false,
      };

  /// Puts [t] back and everything on hold. False when it was refused too often. It goes last, so that one song
  /// YouTube never hands out does not hold up the others for ever.
  bool _hold(Track t, AppFailure f) {
    final offline = f.kind == FailureKind.offline;
    if (!offline || _progress > 0) {
      final n = _refusals[t] = (_refusals[t] ?? 0) + 1;
      if (n >= _patience) return false;
    }
    _waiting.add(t);
    final waits = offline ? _paces.offline : _paces.refused;
    final wait = waits[_breaks < waits.length ? _breaks : waits.length - 1];
    _breaks++;
    _break = (why: f, until: DateTime.now().add(wait));
    _goOn?.cancel();
    _goOn = Timer(wait, _resume);
    return true;
  }

  Future<void> _work() async {
    if (_working) return;
    _working = true;
    _goOn?.cancel();
    var here = 0;
    AppFailure? trouble;
    var first = true;
    while (_waiting.isNotEmpty && !_closed && _break == null) {
      if (!first && _paces.between > Duration.zero) {
        await Future<void>.delayed(_paces.between);
        if (_waiting.isEmpty || _closed) break;
      }
      first = false;
      final t = _current = _waiting.removeAt(0);
      _progress = 0;
      _stopped = false;
      _notify();
      try {
        if (await _fetch(t)) {
          here++;
          _breaks = 0;
          _refusals.remove(t);
        }
      } catch (e) {
        final f = e is AppFailure ? e : AppFailure(FailureKind.unknown, 'The song could not be downloaded. Try again in a moment.', e);
        if (!_stopped && !_closed && !(_passes(f) && _hold(t, f))) {
          _failed[t] = trouble = f;
          if (f.kind == FailureKind.storage) {
            for (final other in _waiting) {
              _failed[other] = f;
            }
            _waiting.clear();
          }
        }
      }
      _current = null;
      if (!_closed) _saveRow();
    }
    _working = _stopped = false;
    _notify();
    if (_closed) return;
    if (_break case final b?) {
      // Said once, and not again each time it is tried by itself.
      if (_tell) onNews?.call('${b.why.message} The downloads go on by themselves at ${timeOfDay(b.until)}.');
      _tell = false;
    } else if (trouble != null) {
      onNews?.call(trouble.message);
    } else if (here > 0) {
      onNews?.call(here == 1 ? 'The song is downloaded.' : '$here songs are downloaded.');
    }
  }

  /// False when it was stopped on the way.
  Future<bool> _fetch(Track t) async {
    bool stopped() => _stopped || _closed;
    // The video is by far the larger part.
    final video = _withVideo.contains(t);
    if (!_songs.contains(t) && !await _fetchSound(t, stopped, video ? 0.1 : 1)) return false;
    await _saveCover(t);
    if (!video) return true;
    if (!await _fetchVideo(t, stopped)) return false;
    _withVideo.remove(t);
    return true;
  }

  void _setProgress(double part) {
    final before = (_progress * 100).floor();
    _progress = part.clamp(0, 1).toDouble();
    if ((_progress * 100).floor() != before) _notify();
  }

  Future<bool> _fetchVideo(Track t, bool Function() stopped) => _keep(_videoPath(t.id), (part) async {
        // It has to fit the sound.
        await _fetcher.fetch((_from[t.id] ?? t).nativeId, part,
            picture: true, stopped: stopped, onProgress: (done) => _setProgress(0.1 + 0.9 * done));
        return !stopped();
      });

  Future<bool> _fetchSound(Track t, bool Function() stopped, double share) {
    final path = _path(t.id);
    late Track from;
    return _keep(path, (part) async {
      from = await _fetchAny(t, part, stopped, share);
      return !stopped();
    }, then: () async {
      _songs = List.unmodifiable([t, ..._songs]);
      if (from != t) _from[t.id] = from;
      try {
        await _store.save();
      } catch (_) {
        _songs = List.unmodifiable(_songs.where((x) => x != t));
        await File(path).delete();
        rethrow;
      }
    });
  }

  /// Has [get] write a file that only takes its place once it is whole. False when it was stopped on the way.
  Future<bool> _keep(String path, Future<bool> Function(File part) get, {Future<void> Function()? then}) async {
    final part = File('$path$_unfinished');
    try {
      if (!await get(part)) return false;
      if (!await isSong(part)) {
        throw const AppFailure(FailureKind.unavailable, 'YouTube sent something that is not a song, so it was not kept.');
      }
      await renameFile(part, path);
      await then?.call();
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

  /// Fetches [t], or another upload of the same song when its own is gone. Answers which it was.
  Future<Track> _fetchAny(Track t, File part, bool Function() stopped, double share) async {
    final tried = <String>{};
    AppFailure? own;
    for (var from = t;;) {
      try {
        await _fetcher.fetch(from.nativeId, part, stopped: stopped, onProgress: (done) => _setProgress(done * share));
        return from;
      } on AppFailure catch (e) {
        if (e.kind != FailureKind.unavailable || _another == null || stopped()) rethrow;
        own ??= e;
        tried.add(from.id);
        Track? other;
        try {
          if (tried.length < _uploads) other = await _another(t, tried);
        } on AppFailure catch (e) {
          if (_passes(e)) rethrow; // the song itself may still be found later
        }
        if (other == null) throw own;
        from = other;
        _progress = 0;
        if (stopped()) return from;
      }
    }
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  /// Gives up what is on its way and saves the list. It cannot be used afterwards.
  Future<void> close() async {
    if (_closed) return;
    _atClose = _rowNow();
    _saveRow();
    _closed = true;
    _goOn?.cancel();
    _coversLater?.cancel();
    try {
      await _store.flush();
      await _row.flush();
    } finally {
      dispose();
    }
  }
}

/// 15:40, as in the corner of the screen.
String timeOfDay(DateTime d) => '${d.hour}:${'${d.minute}'.padLeft(2, '0')}';
