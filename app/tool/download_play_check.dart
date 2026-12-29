// Finds, downloads and plays one song in the real app, silently, to see that its player takes what YouTube hands out:
//   flutter build windows --debug -t tool/download_play_check.dart
//   phonl.exe <empty folder>
// When the folder has a downloads folder with a song in it already, that one is played and YouTube is not asked.
// Uses a library of its own in that folder, never the user's. Writes log.txt there and closes by itself.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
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
  final dir = args[0], log = File('$dir/log.txt');
  void say(String s) => log.writeAsStringSync('$s\n', mode: FileMode.append, flush: true);
  PathProviderPlatform.instance = _Folders(dir);
  FlutterError.onError = (e) => say('ERROR ${e.exceptionAsString()}');
  debugPrint = (s, {wrapWidth}) => say('app: $s');
  openDesktopWindow();
  runApp(real.Root(start: () async {
    final app = await real.compose();
    await app.player.setVolume(0);
    unawaited(_run(app, say).catchError((Object e) => say('FAILED $e')).whenComplete(() => exit(0)));
    return app;
  }));
}

Future<void> _run(App app, void Function(String) say) async {
  final d = app.downloads!;
  final t = d.songs.firstOrNull ?? (await app.music.search('Rick Astley Never Gonna Give You Up')).first;
  if (d.songs.isEmpty) app.download([t]);
  for (var i = 0; i < 300 && d.coming.isNotEmpty; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  final path = d.pathOf(t.id);
  say('${t.id} ${t.title}: ${d.stage(t).name}, ${path == null ? 0 : File(path).lengthSync()} bytes');
  if (d.stage(t) != DownloadStage.done) return say('said: ${app.nav.notice.value}');
  app.play([t], 0);
  await Future<void>.delayed(const Duration(seconds: 6));
  void where(String when) {
    final s = app.player.state.value;
    say('$when: ${s.status.name}, from a file ${s.onDevice}, at ${app.player.position.value.inMilliseconds} ms of '
        '${app.player.duration.value.inSeconds} s (listed ${t.duration.inSeconds} s) ${s.failure ?? ''}');
  }

  where('playing');
  await app.player.seek(const Duration(seconds: 120));
  await Future<void>.delayed(const Duration(seconds: 3));
  where('after going to 2:00');
  await app.close();
  say('done');
}
