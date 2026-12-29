// Plays two YouTube songs in the real app, very quietly, and minimises it, to see that they go on and follow each other:
//   flutter build windows --debug -t tool/hidden_play_check.dart
//   phonl.exe <empty folder>
// Uses a library of its own in that folder, never the user's. Writes log.txt there and closes by itself.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:phonl/core/models.dart';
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

const _songs = [
  Track(id: 'youtube:5CSNv9MNEC4', title: 'Don\'t say "lazy"', artist: '放課後ティータイム', duration: Duration(seconds: 264)),
  Track(id: 'youtube:dQw4w9WgXcQ', title: 'Never Gonna Give You Up', artist: 'Rick Astley', duration: Duration(seconds: 213)),
];

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final log = File('${args[0]}/log.txt');
  void say(String s) => log.writeAsStringSync('$s\n', mode: FileMode.append, flush: true);
  PathProviderPlatform.instance = _Folders(args[0]);
  FlutterError.onError = (e) => say('ERROR ${e.exceptionAsString()}');
  openDesktopWindow();
  runApp(real.Root(start: () async {
    final app = await real.compose();
    // A page that is not heard at all is slowed down more, which would not be a fair try.
    await app.player.setVolume(0.02);
    unawaited(_run(app, say).catchError((Object e) => say('FAILED $e')).whenComplete(() => exit(0)));
    return app;
  }));
}

Future<void> _run(App app, void Function(String) say) async {
  void where(String when) {
    final s = app.player.state.value;
    say('$when: ${s.status.name}, song ${s.index + 1}, at ${app.player.position.value.inSeconds} s, '
        'window ${WidgetsBinding.instance.lifecycleState?.name}, video ${app.showsPicture ? 'shown' : 'hidden'} ${s.failure ?? ''}');
  }

  Future<void> wait(int seconds) => Future<void>.delayed(Duration(seconds: seconds));
  final clock = Stopwatch()..start();
  AppLifecycleListener(onStateChange: (l) => say('  ${clock.elapsedMilliseconds} ms: window ${l.name}'));
  var song = -1;
  app.player.state.addListener(() {
    final i = app.player.state.value.index;
    if (i != song) say('  ${clock.elapsedMilliseconds} ms: song ${(song = i) + 1}');
  });
  await wait(2);
  app.play(_songs, 0);
  await wait(10);
  where('cover on screen');
  app.toggleVideo();
  await wait(4);
  where('video on screen');
  app.toggleVideo();
  await wait(2);
  desktopHousing!.minimise();
  await wait(15);
  where('minimised for 15 s');
  await app.player.seek(const Duration(seconds: 255));
  await wait(25);
  where('minimised, past the end of the first');
  await app.player.toggle();
  await wait(2);
  where('minimised, paused');
  await app.player.toggle();
  await wait(4);
  where('minimised, playing again');
  await app.close();
  say('done');
}
