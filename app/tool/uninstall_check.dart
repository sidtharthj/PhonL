// Presses Settings > Uninstall PhonL > Uninstall in the real app, with its real folders. Only for a computer that is
// thrown away afterwards; .github/workflows/mac.yml looks at what is left.
import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';
import 'package:phonl/desktop/desktop_window.dart';
import 'package:phonl/device/wheel_list.dart';
import 'package:phonl/main.dart' as real;
import 'package:phonl/screens/app.dart';
import 'package:phonl/screens/settings.dart';

Future<void> main() async {
  if (Platform.environment['GITHUB_ACTIONS'] != 'true') {
    stdout.writeln('CHECK FAILED this would remove the library of whoever uses this computer');
    exit(1);
  }
  WidgetsFlutterBinding.ensureInitialized();
  debugPrint = (s, {wrapWidth}) => stdout.writeln('CHECK app: $s');
  openDesktopWindow();
  runApp(real.Root(start: () async {
    final app = await real.compose();
    unawaited(_run(app).catchError((Object e) => stdout.writeln('CHECK FAILED $e')));
    return app;
  }));
}

Future<void> _run(App app) async {
  // Asked after the app's own, and slow about it: a Mac that does not wait for the answer gives itself away.
  AppLifecycleListener(onExitRequested: () async {
    await Future<void>.delayed(const Duration(seconds: 2));
    stdout.writeln('CHECK closed properly');
    await stdout.flush();
    return AppExitResponse.exit;
  });
  await Future<void>.delayed(const Duration(seconds: 3));
  await app.library.setSetting('skin', 1);
  unawaited(app.nav.push<void>('Settings', (_) => const SettingsScreen()));
  for (final label in ['Uninstall PhonL', 'Uninstall']) {
    await Future<void>.delayed(const Duration(seconds: 2));
    WheelList? shown;
    void look(Element e) {
      if (e.widget case final WheelList w) shown = w;
      e.visitChildren(look);
    }

    look(WidgetsBinding.instance.rootElement!);
    stdout.writeln('CHECK pressing $label');
    shown!.rows.firstWhere((r) => r.label == label).onSelect!();
  }
}
