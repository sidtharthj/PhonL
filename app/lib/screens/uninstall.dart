/// Settings, Uninstall PhonL.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/models.dart';
import '../device/pixel.dart';
import '../device/wheel_list.dart';
import '../update/uninstall.dart';
import 'app.dart';
import 'settings.dart';

class UninstallScreen extends StatefulWidget {
  const UninstallScreen({super.key});
  @override
  State<UninstallScreen> createState() => _UninstallScreenState();
}

class _UninstallScreenState extends State<UninstallScreen> {
  late final App _app = AppScope.of(context);
  late final Remover _remover = _app.remover!;
  bool _keep = false, _busy = false;
  Object? _error;

  /// The copy at Google could not be deleted, so the user may go on without that.
  bool _google = false;

  Future<void> _remove() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _google = false;
      _error = null;
    });
    try {
      final sync = _app.sync;
      if (sync != null && sync.state.value.on && !_keep) {
        _google = true;
        await sync.deleteCopies();
        _google = false;
      }
      // Somebody who has gone back has thought better of it.
      if (!mounted) return;
      if (_remover.forgetsPages) {
        try {
          await _app.youtube?.signOut().timeout(const Duration(seconds: 5));
        } catch (e) {
          debugPrint('YouTube: ${e.runtimeType}'); // its folder is emptied later as well
        }
        if (!mounted) return;
      }
      _app.removing = true;
      await _remover.remove();
    } catch (e) {
      _app.removing = false;
      if (e is! AppFailure) debugPrint('$e');
      _error = e;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_app.sync?.state]),
        builder: (context, _) {
          final synced = _app.sync?.state.value.on ?? false;
          if (_busy) {
            return const WheelList(
                key: ValueKey('busy'), header: MessagePanel(busy: true, title: 'One moment', text: 'Taking PhonL off this device.'), rows: []);
          }
          if (_error case final e?) {
            return WheelList(
              key: const ValueKey('error'),
              header: MessagePanel(
                  glyph: Glyph.warn,
                  title: 'That did not work',
                  text: _google ? 'The copy in your Google Drive could not be deleted. ${plain(e)} PhonL is still here.' : plain(e)),
              rows: [
                WheelRow('Try again', onSelect: _remove),
                if (_google)
                  WheelRow('Uninstall, leave that copy', onSelect: () {
                    _keep = true;
                    _remove();
                  }),
              ],
            );
          }
          return WheelList(
            header: MessagePanel(
              glyph: Glyph.warn,
              title: 'Uninstall PhonL?',
              text: 'This removes the app and everything it keeps on this device: mixtapes, likes, settings and sign-ins. Your own music '
                  'files stay where you have them. '
                  '${!synced ? '' : _keep ? 'The copy in your Google Drive stays for your other devices. ' : 'The PhonL folder in your Google Drive goes too. A device that still syncs would put it back. '}'
                  '${_remover.how}',
            ),
            back: false,
            rows: [
              WheelRow('Go back', onSelect: () => _app.nav.pop()),
              WheelRow('Save a backup first', chevron: true, onSelect: () => _app.nav.push<void>('Backup', (_) => const BackupScreen())),
              if (synced)
                WheelRow('Copy in Google Drive', detail: _keep ? 'Keep' : 'Delete', onSelect: () => setState(() => _keep = !_keep)),
              WheelRow('Uninstall', onSelect: _remove),
            ],
          );
        },
      );
}
