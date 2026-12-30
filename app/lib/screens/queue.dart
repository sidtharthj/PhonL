library;

import 'package:flutter/widgets.dart';

import '../audio/similar_queue.dart';
import '../core/contracts.dart';
import '../device/pixel.dart';
import '../device/skin.dart';
import '../device/wheel_list.dart';
import 'app.dart';
import 'mixtapes.dart';
import 'tracks.dart';

class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context), skin = SkinScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([app.player.state, app.similar.asking, app.similar.trouble, app.downloads?.kept]),
      builder: (_, _) {
        final s = app.player.state.value;
        if (s.queue.isEmpty) {
          return WheelList(
            header: MessagePanel(
                glyph: Glyph.play, title: 'The queue is empty', text: 'Press a song and choose Add to queue.'),
            rows: [WheelRow('Search for music', chevron: true, onSelect: app.openSearch)],
          );
        }
        final trouble = app.similar.trouble.value;
        return WheelList(
          initial: s.index + 1,
          header: s.sourceLabel == null
              ? null
              : Padding(
                  padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
                  child: Text(trouble ?? (SimilarQueue.isLabel(s.sourceLabel) ? s.sourceLabel! : 'From ${s.sourceLabel}'),
                      style: readingText(skin.soft), maxLines: trouble == null ? 1 : 4, overflow: TextOverflow.ellipsis),
                ),
          rows: [
            WheelRow('Save as a mixtape', glyph: Glyph.plus, chevron: true, onSelect: () => saveAsMixtape(app, s.queue, s.sourceLabel)),
            for (var i = 0; i < s.queue.length; i++)
              queueRow(app, s, i),
            if (app.similar.asking.value) WheelRow('Looking for more like it', quiet: true, onSelect: () {}),
          ],
        );
      },
    );
  }
}

/// One song of the queue. The same song can be queued twice, so the marker follows the place, not the song.
WheelRow queueRow(App app, PlayerSnapshot s, int i) {
  final t = s.queue[i];
  final row = trackRow(app, t, play: () => app.attempt(() => app.player.jumpTo(i)), extra: [
    WheelRow('Remove from queue', onSelect: () {
      app.nav.pop();
      // The queue may have moved on while the options were open.
      final now = app.player.state.value.queue;
      final at = i < now.length && now[i] == t ? i : now.indexOf(t);
      if (at >= 0) app.attempt(() => app.player.removeAt(at), done: 'Removed from the queue.');
    }),
  ]);
  return WheelRow(row.label,
      sub: row.sub, mark: row.mark, detail: row.detail, playing: i == s.index, onSelect: row.onSelect, onMore: row.onMore);
}
