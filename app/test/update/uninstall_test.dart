/// What is taken away on a Mac, where the app has to do it itself. In a folder of the test's own.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phonl/update/uninstall.dart';

void main() {
  late Directory home;
  setUp(() => home = Directory.systemTemp.createTempSync('phonl_gone'));
  tearDown(() => home.deleteSync(recursive: true));

  void put(String path) => File(p.join(home.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync('x');
  bool there(String path) => FileSystemEntity.typeSync(p.join(home.path, path), followLinks: false) != FileSystemEntityType.notFound;
  Future<void> empty(String library) => emptyMacFolders(
      Directory(p.join(home.path, library, 'Application Support', 'phonl')), Directory(p.join(home.path, library, 'Caches', 'phonl')));

  test('in its container, all that the app and the system have kept for it goes', () async {
    const library = 'Library/Containers/phonl/Data/Library';
    for (final f in ['Application Support/phonl/library/liked.json', 'Caches/phonl/update/a.dmg', 'Caches/other/b', 'WebKit/c/d', 'Cookies/e', 'Preferences/f', '../tmp/g']) {
      put('$library/$f');
    }
    put('Music/song.mp3');
    put('Library/Preferences/other');
    await empty(library);
    for (final gone in ['Application Support/phonl', 'Caches', 'WebKit', 'Cookies', 'Preferences', '../tmp']) {
      expect(there('$library/$gone'), isFalse, reason: gone);
    }
    expect([there('Music/song.mp3'), there('Library/Preferences/other')], [true, true]);
  });

  test('outside a container, only its own two folders go', () async {
    for (final f in ['Application Support/phonl/a', 'Application Support/other/a', 'Caches/phonl/b', 'Caches/other/b', 'Preferences/c', 'Cookies/d']) {
      put('Library/$f');
    }
    await empty('Library');
    expect([there('Library/Application Support/phonl'), there('Library/Caches/phonl')], [false, false]);
    for (final stays in ['Application Support/other/a', 'Caches/other/b', 'Preferences/c', 'Cookies/d']) {
      expect(there('Library/$stays'), isTrue, reason: stays);
    }
  });

  test('a folder that leads elsewhere is not followed', () async {
    put('Music/song.mp3');
    put('Library/Containers/phonl/Data/Library/Application Support/phonl/a');
    final to = p.join(home.path, 'Music'), at = p.join(home.path, 'Library', 'Containers', 'phonl', 'Data', 'Library');
    // A junction, since Windows lets only administrators make links.
    for (final from in [p.join(at, 'WebKit'), p.join(at, 'Application Support', 'phonl', 'music')]) {
      if (Platform.isWindows) {
        expect(Process.runSync('cmd', ['/c', 'mklink', '/J', from, to]).exitCode, 0);
      } else {
        Link(from).createSync(to);
      }
    }
    await empty('Library/Containers/phonl/Data/Library');
    expect(there('Music/song.mp3'), isTrue);
    expect(there('Library/Containers/phonl/Data/Library/Application Support/phonl'), isFalse);
  });
}
