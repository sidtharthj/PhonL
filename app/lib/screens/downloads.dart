/// Songs kept on this device, and what can be done about one.
library;

import 'package:flutter/widgets.dart';

import '../core/models.dart';
import '../data/downloads.dart';
import '../device/pixel.dart';
import '../device/wheel_list.dart';
import 'app.dart';
import 'tracks.dart';

/// Download, with or without the video, cancel or remove, whichever fits [t] now. None for the user's own files, which
/// are here already.
List<WheelRow> downloadRows(App app, Track t) {
  final d = app.downloads;
  if (d == null || !t.isYouTube) return const [];
  void remove(String done) => app.attempt(() => d.remove(t), done: done);
  WheelRow get(String label, {required bool video, bool failed = false}) => WheelRow(label,
      glyph: Glyph.down, detail: failed ? 'Failed, try again' : null, onSelect: () => app.download([t], video: video));
  final failed = d.whyNot(t) != null, video = d.wantedVideo(t);
  return switch (d.stage(t)) {
    DownloadStage.none || DownloadStage.failed => [
        get('Download', video: false, failed: failed && !video),
        get('Download with video', video: true, failed: failed && video),
      ],
    DownloadStage.waiting => [WheelRow('Cancel download', detail: 'Waiting', onSelect: () => remove('Cancelled.'))],
    DownloadStage.running => [WheelRow('Cancel download', detail: percent(d.progress), onSelect: () => remove('Cancelled.'))],
    DownloadStage.done => [
        WheelRow('Remove download',
            glyph: Glyph.check, onSelect: () => remove('Removed from this device. It still plays from YouTube.')),
        if (d.videoOf(t.id) == null) get('Download the video too', video: true, failed: failed),
      ],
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
        void again(List<Track> all) {
          final videos = all.where(d.wantedVideo).toList(), sounds = all.where((t) => !d.wantedVideo(t)).toList();
          if (videos.isNotEmpty) app.download(videos, video: true);
          if (sounds.isNotEmpty) app.download(sounds);
        }

        return WheelList(
          header: songs.isEmpty && coming.isEmpty && failed.isEmpty
              ? const MessagePanel(
                  glyph: Glyph.down,
                  title: 'No downloads yet',
                  text: 'Choose Download in the options of a song. It then plays without a connection, on this device.')
              : null,
          rows: [
            if (d.onBreak case final b?)
              WheelRow('Try now', glyph: Glyph.loop, sub: b.why.message, detail: 'Or at ${timeOfDay(b.until)}', onSelect: d.tryNow),
            for (final t in coming)
              other(t, d.stage(t) == DownloadStage.running ? percent(d.progress) : 'Waiting', () => openSongOptions(app, t)),
            if (failed.length > 1) WheelRow('Try all again', glyph: Glyph.loop, onSelect: () => again(failed)),
            for (final t in failed) other(t, 'Failed', () => again([t])),
            for (final (i, t) in songs.indexed) trackRow(app, t, onSelect: () => app.play(songs, i, label: 'Downloads')),
            if (songs.isEmpty) WheelRow('Search for music', chevron: true, onSelect: app.openSearch),
          ],
        );
      },
    );
  }
}
