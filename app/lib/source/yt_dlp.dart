/// Brings the sound of a YouTube song onto this device with yt-dlp, a free program that keeps up with YouTube's changes.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../core/models.dart';
import '../data/codec.dart' show isYouTubeId;
import '../data/downloads.dart';
import '../data/json_store.dart' show renameFile;
import 'source_http.dart';
import 'webm_opus.dart';

/// yt-dlp on this system. Throws [AppFailure] only.
abstract interface class YtDlp {
  /// Makes sure that it is there. With [newer], that it is the newest one too. True when it is another one than before.
  Future<bool> prepare({bool newer = false});

  /// Runs it once and answers what it had to complain about, or null when all went well. [onLine] hears what it says
  /// meanwhile, and it ends soon after [stopped] says so.
  Future<String?> run(List<String> args, {required void Function(String line) onLine, required bool Function() stopped});
}

/// The one for this system, or null where there is none yet.
YtDlp? systemYtDlp(Future<Directory> Function() folder) => Platform.isWindows
    ? WindowsYtDlp(folder: folder)
    : Platform.isAndroid
        ? const AndroidYtDlp()
        : null;

/// As yt-dlp comes, without anybody's account. When YouTube refuses all the same, that is the answer, once an older
/// yt-dlp has made way for the newest.
class YtDlpFetcher implements SongFetcher {
  YtDlpFetcher(this._tool, {bool Function()? better}) : _better = better ?? (() => false);
  final YtDlp _tool;

  /// Whether the user wants the better sound, which takes about twice the space.
  final bool Function() _better;

  /// Looked for once each time the app runs, and only when something went wrong.
  bool _newest = false;

  static const _mark = 'PHONL';
  static final _brokeOff = RegExp(r'\[SSL\]|\[SSL: (?!CERTIFICATE)|EOF occurred|IncompleteRead|connection (was )?(reset|aborted)', caseSensitive: false);

  @override
  Future<void> fetch(String videoId, File to,
      {required void Function(double done) onProgress, required bool Function() stopped, bool picture = false}) async {
    if (!isYouTubeId(videoId)) throw const AppFailure(FailureKind.unavailable, 'This song could not be found.');
    await _tool.prepare();
    if (stopped()) return;
    final format = picture ? pictureFormat : soundFormat(better: _better());
    var trouble = await _try(videoId, format, to, onProgress, stopped);
    // The connection broke off halfway, which says nothing about the song or yt-dlp.
    if (trouble != null && _brokeOff.hasMatch(trouble) && !stopped()) {
      trouble = await _try(videoId, format, to, onProgress, stopped);
    }
    if (trouble == null || stopped()) return;
    final f = ytDlpFailure(trouble);
    if (_newest || f.kind == FailureKind.offline || f.kind == FailureKind.unavailable) throw f;
    _newest = true;
    try {
      if (!await _tool.prepare(newer: true)) throw f;
    } on AppFailure {
      throw f;
    }
    if (stopped()) return;
    final again = await _try(videoId, format, to, onProgress, stopped);
    if (again != null && !stopped()) throw ytDlpFailure(again);
  }

  /// yt-dlp has ideas of its own about names that end in '.part', so it gets another one.
  Future<String?> _try(String id, String format, File to, void Function(double) onProgress, bool Function() stopped) async {
    final own = File('${to.path}.got'), ogg = File('${to.path}.ogg');
    try {
      final trouble = await _tool.run(arguments(id, format, own.path), stopped: stopped, onLine: (line) {
        if (progressOf(line) case final done?) onProgress(done);
      });
      if (trouble != null || stopped()) return trouble;
      final webm = await isWebm(own);
      if (webm) await oggFromWebm(own, ogg);
      await renameFile(webm ? ogg : own, to.path);
      return null;
    } on FormatException catch (e) {
      throw AppFailure(FailureKind.unavailable, 'YouTube sent this song in a form this app does not know.', e);
    } on FileSystemException catch (e) {
      throw AppFailure(FailureKind.storage, 'The song could not be saved. Check that this device has free space.', e);
    } finally {
      for (final f in [own, ogg]) {
        try {
          if (await f.exists()) await f.delete();
        } on FileSystemException {
          // The next start clears it away.
        }
      }
    }
  }

  @visibleForTesting
  static String soundFormat({required bool better}) => [
        // Opus sounds better than AAC in little space. YouTube has it for nearly every video, and AAC for the others.
        if (!better) ...['bestaudio[acodec=opus][abr<=100]', 'bestaudio[ext=m4a][acodec^=mp4a][abr<=100]'],
        'bestaudio[acodec=opus]',
        'bestaudio[ext=m4a][acodec^=mp4a]',
      ].join('/');

  /// Without its sound: YouTube keeps the two apart. Of the kind that every system shows, and no larger than the app.
  @visibleForTesting
  static const pictureFormat = 'bestvideo[ext=mp4][vcodec^=avc1][height<=720]';

  @visibleForTesting
  static List<String> arguments(String id, String format, String path) => [
        '--ignore-config',
        '--no-playlist',
        '--no-warnings',
        '--format', format,
        '--fixup', 'never',
        '--no-part', '--force-overwrites', '--no-mtime',
        '--socket-timeout', '20',
        '--extractor-retries', '0',
        '--newline', '--progress',
        '--progress-template', 'download:$_mark %(progress.downloaded_bytes)s %(progress.total_bytes)s',
        '--output', path.replaceAll('%', '%%'),
        'https://www.youtube.com/watch?v=$id',
      ];

  /// From 0 to 1, or null when [line] is about something else.
  @visibleForTesting
  static double? progressOf(String line) {
    final m = RegExp('$_mark (\\d+) (\\d+)').firstMatch(line);
    final got = int.tryParse(m?[1] ?? ''), all = int.tryParse(m?[2] ?? '');
    return got == null || all == null || all <= 0 ? null : (got / all).clamp(0, 1).toDouble();
  }
}

/// What yt-dlp complains about, in plain words. What it said itself goes along as the cause.
AppFailure ytDlpFailure(String said) {
  bool has(String words) => RegExp(words, caseSensitive: false).hasMatch(said);
  if (has(r'not a bot|sign in to confirm you')) {
    return AppFailure(FailureKind.needsVerification,
        'YouTube wants a sign-in or robot check first, so it did not answer.', said);
  }
  if (has(r'HTTP Error 429|too many requests')) return statusFailure('YouTube', 429, said);
  if (has(r'HTTP Error 403')) return statusFailure('YouTube', 403, said);
  if (has(r'HTTP Error 5\d\d')) return AppFailure(FailureKind.offline, 'YouTube is having trouble right now.', said);
  if (has(r'getaddrinfo|resolve host|unreachable|timed out|connection (was )?(refused|reset|aborted)|no address associated')) {
    return AppFailure(FailureKind.offline, 'YouTube could not be reached, so check your internet connection.', said);
  }
  if (has(r'no space left|not enough space')) {
    return AppFailure(FailureKind.storage, 'The song could not be saved. Check that this device has free space.', said);
  }
  if (has(r'requested format is not available')) {
    return AppFailure(FailureKind.unavailable, 'YouTube does not offer this song in a form this app can keep.', said);
  }
  if (has(r'unavailable|not available|private video|been removed|terminated|confirm your age|members.only|blocked it|copyright')) {
    return AppFailure(FailureKind.unavailable, 'YouTube does not offer this song.', said);
  }
  return AppFailure(FailureKind.unknown, 'The song could not be downloaded. Try again in a moment.', said);
}

/// The program as its makers publish it on GitHub, kept in a folder of the app. It is fetched the first time a song is
/// downloaded, compared with the checksum GitHub gives, and renewed now and then.
class WindowsYtDlp implements YtDlp {
  WindowsYtDlp({required this.folder, http.Client Function()? client, this.now = DateTime.now})
      : _client = client ?? http.Client.new;

  final Future<Directory> Function() folder;
  final http.Client Function() _client;
  final DateTime Function() now;

  static const renewAfter = Duration(days: 14);
  static const _service = 'GitHub', _name = 'yt-dlp.exe', _most = 100 * 1024 * 1024;
  static final _releases = Uri.https('github.com', '/yt-dlp/yt-dlp/releases/');
  static const _odd = AppFailure(FailureKind.unavailable, 'The downloader could not be found on GitHub. Try again later.');

  File? _exe;
  Future<bool>? _preparing;

  /// The song that plays and a download may both ask at the same time.
  @override
  Future<bool> prepare({bool newer = false}) async {
    while (_preparing != null) {
      await _preparing!.then((_) {}, onError: (_) {});
    }
    try {
      return await (_preparing = _prepare(newer: newer));
    } finally {
      _preparing = null;
    }
  }

  Future<bool> _prepare({required bool newer}) async {
    if (_exe != null && !newer) return false;
    final dir = await folder(), exe = File(p.join(dir.path, _name)), note = File(p.join(dir.path, 'yt-dlp.json'));
    var about = const <String, Object?>{};
    try {
      if (jsonDecode(await note.readAsString()) case final Map<String, Object?> m) about = m;
    } catch (_) {
      // Not there yet, or damaged. It is written anew.
    }
    final here = await exe.exists() && about['version'] is String;
    final looked = DateTime.fromMillisecondsSinceEpoch(about['looked'] is int ? about['looked']! as int : 0);
    if (here && !newer && now().difference(looked).abs() < renewAfter) {
      _exe = exe;
      return false;
    }
    final client = _client();
    try {
      final next = await _look(client), other = !here || next.version != about['version'];
      if (other) await _fetch(client, next, exe);
      await note.writeAsString(jsonEncode({'version': next.version, 'looked': now().millisecondsSinceEpoch}), flush: true);
      _exe = exe;
      return other;
    } catch (e) {
      // The one that is here may well still do.
      if (here) {
        _exe = exe;
        return false;
      }
      throw e is FileSystemException
          ? AppFailure(FailureKind.storage, 'The downloader could not be saved. Check that this device has free space.', e)
          : errorFailure(_service, e);
    } finally {
      client.close();
    }
  }

  /// From the page people download it from. GitHub's interface for programs answers only 60 times an hour, for
  /// everything on the same connection together.
  Future<({String version, String sum})> _look(http.Client client) async {
    final r = await client.send(http.Request('GET', _releases.resolve('latest'))
      ..followRedirects = false
      ..headers['User-Agent'] = 'PhonL').timeout(const Duration(seconds: 15));
    r.stream.drain<void>().ignore();
    final version = RegExp(r'^https://github\.com/yt-dlp/yt-dlp/releases/tag/(\d{4}\.\d\d\.\d\d(\.\d+)?)$')
        .firstMatch(r.headers['location'] ?? '')?[1];
    if (version == null && r.statusCode >= 400) throw statusFailure(_service, r.statusCode);
    if (version == null) throw _odd;
    final sums = await client.get(_releases.resolve('download/$version/SHA2-256SUMS'), headers: const {
      'User-Agent': 'PhonL',
    }).timeout(const Duration(seconds: 15));
    if (sums.statusCode != 200) throw statusFailure(_service, sums.statusCode);
    final sum = RegExp('^([0-9a-f]{64}) [ *]${RegExp.escape(_name)}\r?\$', multiLine: true).firstMatch(sums.body)?[1];
    if (sum == null) throw _odd;
    return (version: version, sum: sum);
  }

  Future<void> _fetch(http.Client client, ({String version, String sum}) next, File exe) async {
    await exe.parent.create(recursive: true);
    final part = File('${exe.path}.part');
    try {
      final r = await client.send(http.Request('GET', _releases.resolve('download/${next.version}/$_name'))..headers['User-Agent'] = 'PhonL').timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw statusFailure(_service, r.statusCode);
      final out = part.openWrite();
      var got = 0;
      try {
        await out.addStream(r.stream.timeout(const Duration(seconds: 30)).map((bytes) {
          got += bytes.length;
          if (got > _most) throw const HttpException('far too long');
          return bytes;
        }));
      } finally {
        await out.close();
      }
      if ((await sha256.bind(part.openRead()).first).toString() != next.sum) {
        throw const AppFailure(FailureKind.unavailable, 'The downloader was damaged on the way, so it was not used. Try again.');
      }
      if (await exe.exists()) await exe.delete();
      await part.rename(exe.path);
    } finally {
      try {
        if (await part.exists()) await part.delete();
      } on FileSystemException {
        // Written over next time.
      }
    }
  }

  @override
  Future<String?> run(List<String> args, {required void Function(String line) onLine, required bool Function() stopped}) async {
    final exe = _exe;
    if (exe == null) throw StateError('prepare() comes first');
    final Process process;
    try {
      process = await Process.start(exe.path, ['--encoding', 'utf-8', ...args]);
    } on ProcessException catch (e) {
      _exe = null;
      throw AppFailure(FailureKind.unknown, 'Windows did not let the downloader start.', e.message);
    }
    // It starts a second process, which has to end with it.
    final watch = Timer.periodic(const Duration(milliseconds: 200), (t) {
      if (!stopped()) return;
      t.cancel();
      Process.run('taskkill', ['/T', '/F', '/PID', '${process.pid}']).ignore();
    });
    try {
      final said = StringBuffer();
      Stream<String> lines(Stream<List<int>> from) =>
          from.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter());
      await Future.wait([
        lines(process.stdout).forEach(onLine),
        lines(process.stderr).forEach((l) => said.length < 4000 ? said.writeln(l) : null),
      ]);
      return await process.exitCode == 0 ? null : '$said';
    } finally {
      watch.cancel();
    }
  }
}

/// Built into the app, as Android runs no programs from elsewhere. See MainActivity.kt.
class AndroidYtDlp implements YtDlp {
  const AndroidYtDlp();
  static const _channel = MethodChannel('phonl/ytdlp');
  static int _runs = 0;
  static final _heard = <int, void Function(String line)>{};

  static Future<Object?> _onCall(MethodCall call) async {
    if (call.arguments case {'run': final int run, 'line': final String line}) _heard[run]?.call(line);
    return null;
  }

  @override
  Future<bool> prepare({bool newer = false}) async {
    _channel.setMethodCallHandler(_onCall);
    try {
      return await _channel.invokeMethod<bool>('prepare', newer) ?? false;
    } on PlatformException catch (e) {
      throw AppFailure(FailureKind.unknown, 'The downloader could not be started. Try again in a moment.', e.message);
    }
  }

  @override
  Future<String?> run(List<String> args, {required void Function(String line) onLine, required bool Function() stopped}) async {
    final run = ++_runs;
    _heard[run] = onLine;
    final watch = Timer.periodic(const Duration(milliseconds: 200), (t) {
      if (!stopped()) return;
      t.cancel();
      _channel.invokeMethod<void>('stop', run).ignore();
    });
    try {
      return await _channel.invokeMethod<String>('run', {'run': run, 'args': args});
    } on PlatformException catch (e) {
      return e.message ?? 'unknown';
    } finally {
      watch.cancel();
      _heard.remove(run);
    }
  }
}
