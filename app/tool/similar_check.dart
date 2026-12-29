// Searches for a song in the real app, silently, and drives it by the wheel alone: the press that opens the menu, Play,
// the songs like it that fill the queue, one more added while it plays, and the small keys.
//   flutter build windows --debug -t tool/similar_check.dart
//   phonl.exe <empty folder> [words to search for]
// Uses a library of its own in that folder, never the user's. Writes log.txt and pictures there and closes by itself.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:phonl/core/contracts.dart';
import 'package:phonl/desktop/desktop_window.dart';
import 'package:phonl/main.dart' as real;
import 'package:phonl/screens/app.dart';
import 'package:phonl/screens/queue.dart';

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
  final dir = args[0], log = File('$dir/log.txt'), from = Stopwatch()..start();
  void say(String s) =>
      log.writeAsStringSync('${(from.elapsedMilliseconds / 1000).toStringAsFixed(1)} $s\n', mode: FileMode.append, flush: true);
  PathProviderPlatform.instance = _Folders(dir);
  FlutterError.onError = (e) => say('ERROR ${e.exceptionAsString()}');
  debugPrint = (s, {wrapWidth}) => say('app: $s');
  openDesktopWindow();
  runApp(real.Root(start: () async {
    final app = await real.compose();
    await app.player.setVolume(0);
    unawaited(_run(app, dir, say, args.elementAtOrNull(1) ?? 'linkin park in the end')
        .catchError((Object e, StackTrace s) => say('FAILED $e\n$s'))
        .whenComplete(() => exit(0)));
    return app;
  }));
}

Future<void> _run(App app, String dir, void Function(String) say, String words) async {
  Future<void> rest([int ms = 700]) => Future.delayed(Duration(milliseconds: ms));
  Future<bool> until(bool Function() there, int seconds) async {
    for (var i = 0; i < seconds * 10 && !there(); i++) {
      await rest(100);
    }
    return there();
  }

  Future<void> picture(String name) async {
    final view = WidgetsBinding.instance.renderViews.first;
    // ignore: invalid_use_of_protected_member
    final image = await (view.layer! as OffsetLayer).toImage(Offset.zero & view.size * view.flutterView.devicePixelRatio);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  }

  PlayerSnapshot now() => app.player.state.value;
  String page() => app.nav.top.title.value;
  await rest(3000);
  app.openSearch();
  await rest();
  // Typing is the keyboard's; everything after it is the wheel's.
  final field = _find<EditableTextState>();
  field.updateEditingValue(TextEditingValue(text: words));
  await rest(5000);
  await picture('1_search');
  app.input.select();
  await rest();
  say('a press opens: ${page()}, plays: ${now().current?.title}');
  await picture('2_menu');
  app.input.select();
  await rest();
  say('Play opens: ${page()}, plays: ${now().current?.title}, ${now().status.name}');
  say('others there: ${await until(() => now().queue.length > 1, 20)}');
  say('playing: ${await until(() => now().status == PlayerStatus.playing, 40)}');
  await rest(2000);
  await picture('3_playing');
  say('${now().sourceLabel}: ${now().queue.length} songs');
  for (final t in now().queue.take(16)) {
    say('   ${t.title} | ${t.artist}');
  }
  app.input.menu();
  await rest();
  app.input.step(1);
  await rest(200);
  app.input.options();
  await rest();
  final before = now().current;
  say('the options key opens: ${page()}');
  app.input.step(1);
  app.input.step(1);
  app.input.select();
  await rest();
  say('${app.nav.notice.value} Still playing the same: ${now().current == before && now().status == PlayerStatus.playing}. '
      'Next: ${now().queue[1].title} | ${now().queue[1].artist}');
  unawaited(app.nav.push<void>('Queue', (_) => const QueueScreen()));
  await rest();
  await picture('4_queue');
  await app.player.next();
  say('the next one plays: ${await until(() => now().index == 1 && now().status == PlayerStatus.playing, 40)}, ${now().current?.title}');
  await app.player.jumpTo(now().queue.length - 2);
  final length = now().queue.length;
  say('more near the end: ${await until(() => now().queue.length > length, 20)}, ${now().queue.length} songs');
}

T _find<T extends State>() {
  T? found;
  void visit(Element e) {
    if (e is StatefulElement && e.state is T) found = e.state as T;
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(visit);
  return found!;
}
