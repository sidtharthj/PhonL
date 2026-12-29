/// Songs kept on this device, and what can be done about one.
library;

import 'package:flutter/widgets.dart';

import '../core/models.dart';
import '../data/downloads.dart';
import '../device/pixel.dart';
import '../device/wheel_list.dart';
import 'app.dart';
import 'tracks.dart';

/// Download, cancel or remove, whichever fits [t] now. Null for the user's own files, which are here already.
WheelRow? downloadRow(App app, Track t) {
  final d = app.downloads;
  if (d == null || !t.isYouTube) return null;
  void remove(String done) => app.attempt(() => d.remove(t), done: done);
  return switch (d.stage(t)) {
    DownloadStage.none => WheelRow('Download', glyph: Glyph.down, onSelect: () => app.download([t])),
    DownloadStage.failed =>
      WheelRow('Download', glyph: Glyph.down, detail: 'Failed, try again', onSelect: () => app.download([t])),
    DownloadStage.waiting => WheelRow('Cancel download', detail: 'Waiting', onSelect: () => remove('Cancelled.')),
    DownloadStage.running =>
      WheelRow('Cancel download', detail: percent(d.progress), onSelect: () => remove('Cancelled.')),
    DownloadStage.done => WheelRow('Remove download',
        glyph: Glyph.check, onSelect: () => remove('Removed from this device. It still plays from YouTube.')),
  };
}

String percent(double part) => '${(part * 100).floor()}%';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context), d = app.downloads!;
    return ListenableBuilder(
      listenable: Listenable.merge([d, app.player.state]),
      builder: (_, _) {
        final songs = d.songs, coming = d.coming, failed = d.failed;
        WheelRow other(Track t, String detail, VoidCallback act) => WheelRow(t.title,
            sub: t.artist, detail: detail, glyph: Glyph.down, onSelect: act, onMore: () => openSongOptions(app, t));
        return WheelList(
          header: songs.isEmpty && coming.isEmpty && failed.isEmpty
              ? const MessagePanel(
                  glyph: Glyph.down,
                  title: 'No downloads yet',
                  text: 'Choose Download in the options of a song. It then plays without a connection, on this device.')
              : null,
          rows: [
            for (final t in coming)
              other(t, d.stage(t) == DownloadStage.running ? percent(d.progress) : 'Waiting', () => openSongOptions(app, t)),
            if (failed.length > 1) WheelRow('Try all again', glyph: Glyph.loop, onSelect: () => app.download(failed)),
            for (final t in failed) other(t, 'Failed', () => app.download([t])),
            for (final (i, t) in songs.indexed) trackRow(app, t, onSelect: () => app.play(songs, i, label: 'Downloads')),
            if (songs.isEmpty) WheelRow('Search for music', chevron: true, onSelect: app.openSearch),
          ],
        );
      },
    );
  }
}
