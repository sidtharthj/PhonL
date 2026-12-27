/// Settings, Uninstall PhonL.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/core/models.dart';
import 'package:phonl/screens/settings.dart';
import 'package:phonl/screens/uninstall.dart';
import 'package:phonl/sync/google_sync.dart';
import 'package:phonl/update/uninstall.dart';

import 'fakes.dart';
import 'support.dart';
import 'sync_test.dart' show FakeSync, choose, labels, offline, on;

class FakeRemover implements Remover {
  FakeRemover(this.calls);
  final List<String> calls;
  AppFailure? failure;
  @override
  String get how => 'PhonL closes and is gone a few seconds later.';
  @override
  bool get forgetsPages => false;
  @override
  Future<void> remove() async {
    if (failure case final f?) throw f;
    calls.add('remove');
  }

  @override
  Future<void> afterwards() async => calls.add('afterwards');
}

void main() {
  setUpAll(loadFonts);

  Future<(Rig, FakeSync, FakeRemover)> open(WidgetTester t, {bool synced = true}) async {
    final sync = FakeSync(synced ? on : const SyncState()), remover = FakeRemover(sync.calls);
    final r = Rig(sync: sync, remover: remover);
    await show(t, r);
    unawaited(r.app.nav.push<void>('Settings', (_) => const SettingsScreen()));
    await settle(t);
    expect(labels(t).last, 'Uninstall PhonL');
    await choose(t, 'Uninstall PhonL');
    return (r, sync, remover);
  }

  testWidgets('it is not there where the app cannot remove itself', (t) async {
    final r = Rig();
    await show(t, r);
    unawaited(r.app.nav.push<void>('Settings', (_) => const SettingsScreen()));
    await settle(t);
    expect(labels(t).last, 'About');
  });

  testWidgets('asks first, then deletes the copy at Google before the app goes', (t) async {
    final (r, sync, _) = await open(t);
    await shoot(t, 'uninstall');
    expect(labels(t).first, 'Go back');
    expect(sync.calls, isEmpty);
    await choose(t, 'Go back');
    expect(find.byType(UninstallScreen), findsNothing);
    expect(sync.calls, isEmpty);
    await choose(t, 'Uninstall PhonL');
    await choose(t, 'Uninstall');
    expect(sync.calls, ['delete', 'remove']);
    expect(r.app.removing, isTrue);
  });

  testWidgets('the copy at Google can stay', (t) async {
    final (_, sync, _) = await open(t);
    await choose(t, 'Copy in Google Drive');
    expect(find.textContaining('stays for your other devices'), findsOneWidget);
    await choose(t, 'Uninstall');
    expect(sync.calls, ['remove']);
  });

  testWidgets('without a sync there is no word of Google', (t) async {
    final (_, sync, _) = await open(t, synced: false);
    expect(labels(t), ['Go back', 'Save a backup first', 'Uninstall']);
    expect(find.textContaining('Google'), findsNothing);
    await choose(t, 'Uninstall');
    expect(sync.calls, ['remove']);
  });

  testWidgets('when Google cannot be reached nothing is removed until the user says so', (t) async {
    final (r, sync, _) = await open(t);
    sync.failure = offline;
    await choose(t, 'Uninstall');
    await shoot(t, 'uninstall_offline');
    expect(sync.calls, isEmpty);
    expect(r.app.removing, isFalse);
    expect(labels(t).take(2), ['Try again', 'Uninstall, leave that copy']);
    await choose(t, 'Uninstall, leave that copy');
    expect(sync.calls, ['remove']);
  });

  testWidgets('when the system refuses, the app stays and says so', (t) async {
    final (r, _, remover) = await open(t, synced: false);
    remover.failure = const AppFailure(FailureKind.unknown, 'No.');
    await choose(t, 'Uninstall');
    expect(find.text('That did not work'), findsOneWidget);
    expect(r.app.removing, isFalse);
    expect(labels(t), isNot(contains('Uninstall, leave that copy')));
  });
}
