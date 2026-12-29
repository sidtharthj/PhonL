/// Every typeface from somebody else comes with its licence, which goes along in `assets/`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('each typeface has its licence beside it', () {
    final families = [
      for (final m in RegExp(r'- family: (.+)').allMatches(File('pubspec.yaml').readAsStringSync())) m[1]!.trim(),
    ]..remove('Pocket Digits'); // Drawn for this app.
    expect(families, contains('Righteous'));
    for (final family in families) {
      expect(File('assets/OFL-${family.replaceAll(' ', '')}.txt').readAsStringSync(), contains('SIL Open Font License'));
    }
  });
}
