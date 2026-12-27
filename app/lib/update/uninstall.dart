/// Takes the app off the device, with everything it has kept there.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/app_folder.dart';
import '../desktop/desktop_window.dart' show desktopHousing;

abstract interface class Remover {
  /// What the user will see of it, as a sentence.
  String get how;

  /// Whether the app has to forget YouTube's pages itself, because nobody else takes them away.
  bool get forgetsPages;

  /// Hands over to the system. On a computer the app closes for it. After [close], nothing writes any more.
  Future<void> remove(Future<void> Function() close);
}

/// Null where the app was not installed, such as a copy started from some folder.
Remover? systemRemover() {
  if (Platform.isAndroid) return const AndroidRemover();
  if (Platform.isMacOS) return const MacRemover();
  if (!Platform.isWindows) return null;
  final uninstaller = File(p.join(p.dirname(Platform.resolvedExecutable), 'unins000.exe'));
  return uninstaller.existsSync() ? WindowsRemover(uninstaller) : null;
}

const _channel = MethodChannel('phonl/remove');

/// The uninstaller waits until the app has closed. With ALL it takes the data as well; see packaging/windows.iss.
class WindowsRemover implements Remover {
  const WindowsRemover(this.uninstaller);
  final File uninstaller;
  @override
  String get how => 'PhonL closes and is gone a few seconds later.';
  @override
  bool get forgetsPages => false;
  @override
  Future<void> remove(Future<void> Function() close) async {
    await Process.start(uninstaller.path, const ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/ALL=1'],
        mode: ProcessStartMode.detached);
    desktopHousing?.quit();
  }
}

/// Android asks the user, and takes the app's own storage away with it.
class AndroidRemover implements Remover {
  const AndroidRemover();
  @override
  String get how => 'Your phone asks once more.';
  @override
  bool get forgetsPages => false;
  @override
  Future<void> remove(Future<void> Function() close) => _channel.invokeMethod<void>('remove');
}

/// The app is shut in, for safety. It can empty its own folders, but the Mac does not let it put itself in the Trash.
/// Finder shows it instead, and the user drags it there.
class MacRemover implements Remover {
  const MacRemover();
  @override
  String get how => 'PhonL closes and Finder shows it. Drag it to the Trash there.';
  @override
  bool get forgetsPages => true;
  @override
  Future<void> remove(Future<void> Function() close) async {
    // All of it before the app asks to be closed: from then on the Mac may end it at any moment.
    await close();
    await emptyMacFolders(await appFolder(), await getApplicationCacheDirectory());
    await _channel.invokeMethod<void>('remove');
    desktopHousing?.quit();
  }
}

/// [support] and [caches] are the app's own. When they lie in the app's container, so is all of its Library folder, and
/// what the system has put there for the app goes too. Outside, that folder is the user's.
Future<void> emptyMacFolders(Directory support, Directory caches) async {
  final library = support.parent.parent.path;
  final contained = p.split(library).contains('Containers');
  for (final path in [
    support.path,
    caches.path,
    if (contained) ...[
      p.join(p.dirname(library), 'tmp'),
      for (final name in const ['Caches', 'WebKit', 'HTTPStorages', 'Cookies', 'Preferences', 'Saved Application State'])
        p.join(library, name),
    ],
  ]) {
    // A link would lead to a folder of the user's.
    if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.directory) continue;
    try {
      await for (final one in Directory(path).list(followLinks: false)) {
        try {
          await one.delete(recursive: true);
        } on FileSystemException {
          // Still in use. The rest can go all the same.
        }
      }
      await Directory(path).delete();
    } on FileSystemException {
      // The system keeps some of its folders, empty.
    }
  }
}
