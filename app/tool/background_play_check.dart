// Plays two songs that are not downloaded in the real app and says every three seconds how they are getting on, while
// somebody leaves the app and comes back, whenever a line says 'CHECK leave' or 'CHECK come back'. The first plays by its
// sound alone, the second starts by itself out of sight, YouTube's own player is left alone as well, and at the end the
// first is downloaded with its video, which is shown.
// With a library of its own, never the user's, and without a sound.
//   flutter build apk --release --split-per-abi --target-platform android-x64 -t tool/background_play_check.dart
// With --dart-define=files=true it asks YouTube for nothing: three silent songs of 20 seconds lie there as if fetched,
// which shows that one follows the other out of sight.
// With --dart-define=youtube=true the sound cannot be fetched, so that YouTube's own player has to go on out of sight.
// Lines begin with CHECK.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:phonl/core/contracts.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/main.dart' as real;
import 'package:phonl/screens/app.dart';

class _Folders extends PathProviderPlatform {
  _Folders(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
  @override
  Future<String?> getApplicationCachePath() async => dir;
  @override
  Future<String?> getTemporaryPath() async => dir;
}

const _files = bool.fromEnvironment('files'), _byYouTube = bool.fromEnvironment('youtube');
final _silent = [
  for (final n in [1, 2, 3])
    Track(id: 'youtube:silentsong$n', title: 'Silent $n', artist: '', duration: const Duration(seconds: 20)),
];

/// Where SongsAhead looks for the song: 20 seconds of silence, 8000 samples a second of 16 bits.
void _write(String dir, Track t) {
  const rate = 8000, bytes = rate * 2 * 20;
  final head = ByteData(44);
  void word(int at, String s) => [for (final (i, c) in s.codeUnits.indexed) head.setUint8(at + i, c)];
  word(0, 'RIFF');
  head.setUint32(4, 36 + bytes, Endian.little);
  word(8, 'WAVEfmt ');
  head
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  word(36, 'data');
  head.setUint32(40, bytes, Endian.little);
  File('$dir/ahead/${sha1.convert(utf8.encode(t.id))}.song')
    ..createSync(recursive: true)
    ..writeAsBytesSync([...head.buffer.asUint8List(), ...Uint8List(bytes)]);
}

// Only what is printed gets into Android's log.
// ignore: avoid_print
void say(String s) => print('CHECK $s');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = Directory.systemTemp.createTempSync('phonl_check').path;
  PathProviderPlatform.instance = _Folders(dir);
  // Where the folder should be.
  if (_byYouTube) File('$dir/ahead').createSync();
  for (final t in _files ? _silent : const <Track>[]) {
    _write(dir, t);
  }
  FlutterError.onError = (e) => say('ERROR ${e.exceptionAsString()}');
  debugPrint = (s, {wrapWidth}) => say('app: $s');
  runApp(real.Root(start: () async {
    final app = await real.compose();
    await app.player.setVolume(0);
    unawaited(_run(app).catchError((Object e) => say('FAILED $e')));
    return app;
  }));
}

Future<void> _run(App app) async {
  Track song(String id, String title, int seconds) =>
      Track(id: 'youtube:$id', title: title, artist: 'Rick Astley', duration: Duration(seconds: seconds));
  final clock = Stopwatch()..start();
  void where() {
    final s = app.player.state.value, life = WidgetsBinding.instance.lifecycleState?.name;
    say('${clock.elapsed.inSeconds} s, $life: ${s.current?.title}, ${s.status.name}, ${s.onDevice ? 'file' : 'YouTube'}, '
        'at ${app.player.position.value.inSeconds} s ${s.failure ?? ''}');
  }

  app.player.state.addListener(where);
  app.play(_files ? _silent : [song('dQw4w9WgXcQ', 'Never Gonna Give You Up', 213), song('yPYZpwSpKmA', 'Together Forever', 205)], 0);
  Future<bool> until(String what, bool Function() so, [int seconds = 60]) async {
    for (var i = 0; i < seconds * 5; i++) {
      if (so()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    say('waited in vain for: $what');
    return false;
  }

  Future<void> watch(int seconds) async {
    for (var i = 0; i < seconds ~/ 3; i++) {
      await Future<void>.delayed(const Duration(seconds: 3));
      where();
    }
  }

  bool plays() => app.player.state.value.status == PlayerStatus.playing && app.player.position.value.inMilliseconds > 500;
  bool seen() => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  await until('the first song', plays);
  say('leave');
  await until('leaving', () => !seen(), 20);
  if (_files) return watch(66);
  if (_byYouTube) {
    await watch(36);
    say('come back');
    await until('coming back', seen, 20);
    await watch(6);
    return say('done');
  }
  await watch(12);
  say('to the last seconds of the song');
  await app.player.seek(app.player.duration.value - const Duration(seconds: 5));
  await until('the second song', () => app.player.state.value.index == 1 && plays());
  await watch(6);

  say('come back');
  await until('coming back', seen, 20);
  await app.library.setSetting(showVideo, true);
  await until('YouTube', () => app.player.state.value.inYouTube && plays());
  await watch(6);
  say('leave');
  await until('leaving', () => !seen(), 20);
  await watch(24);

  say('come back');
  await until('coming back', seen, 20);
  final d = app.downloads!, t = app.player.state.value.queue.first;
  await app.player.toggle();
  app.download([t], video: true);
  await until('the download', () => d.coming.isEmpty || d.onBreak != null, 90);
  say('downloaded: sound ${d.pathOf(t.id) != null}, video ${d.videoOf(t.id) != null} ${d.whyNot(t) ?? d.onBreak?.why ?? ''}');
  app.play([t], 0);
  await until('the file', plays);
  await app.player.seek(const Duration(seconds: 120));
  await watch(6);
  say('picture ${app.showsPicture}');
  await watch(6);
  say('done');
}
