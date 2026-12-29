// Finds, downloads and plays one song in the real app, silently, to see that its player takes what YouTube hands out:
//   flutter build windows --debug -t tool/download_play_check.dart
//   phonl.exe <empty folder> [title] [artist] [seconds]
// The song is found as bringing in a list does. First only its sound is streamed, then it is downloaded with its video,
// which is shown at the end for 12 seconds.
// On a phone the folder is a new one and the log holds the lines, which begin with CHECK:
//   flutter build apk --release --split-per-abi --target-platform android-x64 -t tool/download_play_check.dart
// When the folder has a downloads folder with a song in it already, that one is played and YouTube is not asked.
// Uses a library of its own in that folder, never the user's. Writes log.txt there and closes by itself.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:phonl/bring/finder.dart';
import 'package:phonl/bring/wanted.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/data/downloads.dart';
import 'package:phonl/desktop/desktop_window.dart';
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

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = Platform.isAndroid ? Directory.systemTemp.createTempSync('phonl_check').path : args[0], log = File('$dir/log.txt');
  void say(String s) {
    log.writeAsStringSync('$s\n', mode: FileMode.append, flush: true);
    // Only what is printed gets into Android's log.
    // ignore: avoid_print
    if (Platform.isAndroid) print('CHECK $s');
  }

  PathProviderPlatform.instance = _Folders(dir);
  FlutterError.onError = (e) => say('ERROR ${e.exceptionAsString()}\n${e.stack.toString().split('\n').take(9).join('\n')}');
  debugPrint = (s, {wrapWidth}) => say('app: $s');
  openDesktopWindow();
  runApp(real.Root(start: () async {
    final app = await real.compose();
    await app.player.setVolume(0);
    unawaited(_run(app, say, args.skip(1).toList()).catchError((Object e) => say('FAILED $e')).whenComplete(() => exit(0)));
    return app;
  }));
}

Future<Track> _find(App app, List<String> song, void Function(String) say) async {
  final f = SongFinder(
      WantedList(title: '', songs: [
        WantedSong(
            title: song.elementAtOrNull(0) ?? 'Never Gonna Give You Up',
            artist: song.elementAtOrNull(1) ?? 'Rick Astley',
            duration: Duration(seconds: int.parse(song.elementAtOrNull(2) ?? '213'))),
      ]),
      app.music)
    ..start();
  while (f.working) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  final t = f.matchOf(0)?.track;
  say('found: ${f.stateOf(0).name}, ${t?.id} | ${t?.title} | ${t?.artist} | ${t?.duration.inSeconds} s');
  return t!;
}

Future<void> _run(App app, void Function(String) say, List<String> song) async {
  final d = app.downloads!;
  void where(String when) {
    final s = app.player.state.value;
    say('$when: ${s.status.name}, in YouTube ${s.inYouTube}, from a file ${s.onDevice}, at '
        '${app.player.position.value.inMilliseconds} ms of ${app.player.duration.value.inSeconds} s ${s.failure ?? ''}');
  }

  final kept = d.songs.firstOrNull, t = kept ?? await _find(app, song, say);
  if (kept == null) {
    final wait = Stopwatch()..start();
    app.play([t], 0);
    while (app.player.position.value < const Duration(milliseconds: 500) && wait.elapsed.inSeconds < 60) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    where('streamed, heard after ${wait.elapsedMilliseconds} ms');
    final ahead = Directory('${Platform.isAndroid ? (await PathProviderPlatform.instance.getApplicationCachePath()) : (await PathProviderPlatform.instance.getApplicationSupportPath())}/ahead');
    if (ahead.existsSync()) say('fetched: ${[for (final f in ahead.listSync()) (f as File).lengthSync()]} bytes');
    await app.player.toggle();
    app.download([t], video: true);
  }
  for (var i = 0; i < 900 && d.coming.isNotEmpty && d.onBreak == null; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  final path = d.pathOf(t.id);
  final film = d.videoOf(t.id);
  say('${t.id} ${t.title}: ${d.stage(t).name}, ${path == null ? 0 : File(path).lengthSync()} bytes, '
      'video ${film == null ? 0 : File(film).lengthSync()} bytes ${d.whyNot(t) ?? ''}');
  if (d.stage(t) != DownloadStage.done) return say('said: ${app.nav.notice.value} ${d.onBreak?.why ?? ''} ${d.whyNot(t)?.cause ?? ''}');
  app.play([t], 0);
  await Future<void>.delayed(const Duration(seconds: 6));
  where('playing');
  await app.player.seek(const Duration(seconds: 120));
  await Future<void>.delayed(const Duration(seconds: 3));
  where('after going to 2:00');
  await app.library.setSetting(showVideo, true);
  await Future<void>.delayed(const Duration(seconds: 12));
  where('with the video ${app.showsPicture ? 'shown' : 'hidden'}');
  await app.close();
  say('done');
}
