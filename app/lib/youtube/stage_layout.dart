/// Finds a place for YouTube's picture on Now playing, for those who want to see it.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../core/contracts.dart';
import '../device/skin.dart';
import 'youtube_stage.dart';

/// How much of Now playing is left below the picture.
enum StageRoom {
  /// Title, artist, progress and times.
  full(12, 135),

  /// One line for the title, and the progress bar.
  tight(4, 88),

  /// The title only. YouTube's own bar shows the progress.
  title(2, 49),

  /// A small window: nothing but the picture. The title is in the status strip.
  bare(0, 0);

  const StageRoom(this.above, this.below);

  /// Space over the picture, in screen units.
  final double above;

  /// Everything but the picture, at normal text size.
  final double below;
}

/// Where the framed picture goes, from the screen's top left corner.
typedef StageSpot = ({Rect frame, StageRoom room});

/// Below 200 YouTube's player has no room for its own controls. The frame around it is ours.
const stageMin = 200.0, stageFrame = 5.0;

double _least(double shrink) => (stageMin / shrink).ceilToDouble() + 2 * stageFrame;

/// The height the dot screen needs on Now playing for the smallest picture, in its own units.
double stageLeastHeight({required double strip, required double shrink}) {
  final least = _least(shrink);
  // Above 400 the screen enlarges its strip along with everything else.
  return math.max(strip + least, least / (1 - strip / 400)).ceilToDouble();
}

/// Null when there is no room for a picture worth showing. Pure, so tests can check it.
/// [scale] is how much the dot screen is enlarged, [strip] the height of the status strip in its units,
/// and [shrink] how much the whole device is reduced to fit a small window.
StageSpot? stageSpot(
  Size screen, {
  required double scale,
  required double strip,
  required TextScaler text,
  double shrink = 1,
}) {
  final least = _least(shrink);
  final area = screen.height - strip * scale;
  final grow = text.scale(20) / 20;
  double shaped(double width, double most) =>
      ((width - 2 * stageFrame) * 9 / 16 + 2 * stageFrame).clamp(least, most).floorToDouble();
  for (final room in StageRoom.values) {
    // The title alone is no taller than its buttons, whatever the text size.
    final most = area - room.below * (room == StageRoom.title ? 1 : grow) * scale;
    // The volume bar keeps its place to the right. A bare picture is as wide as it can be, which leaves
    // the least black above and below a film.
    final bare = room == StageRoom.bare, left = bare ? 4 * scale : 14 * scale;
    final width = bare ? screen.width - 2 * left : screen.width - 68 * scale;
    if (most < least || width < least) continue;
    return (
      frame: Rect.fromLTWH(left, (strip + room.above) * scale, width.floorToDouble(), shaped(width, most)),
      room: room,
    );
  }
  return null;
}

/// Whether YouTube's picture has a song to show.
bool stageShowing(YouTubeStage? stage, Player player) =>
    (stage?.active.value ?? false) && player.state.value.inYouTube;

/// Tells Now playing how much height the picture takes, in screen units.
class StageScope extends InheritedWidget {
  const StageScope({super.key, required this.spot, required this.height, required super.child});
  final StageSpot? spot;
  final double height;
  static StageScope? of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<StageScope>();
  @override
  bool updateShouldNotify(StageScope old) => old.spot != spot || old.height != height;
}

/// The picture in its bezel. While it is not [shown] it goes on playing somewhere behind the screen: some systems stop
/// a page that is nowhere at all.
class StageView extends StatefulWidget {
  const StageView({super.key, required this.child, required this.label, required this.shown});

  /// YouTube's player, or a downloaded video.
  final Widget child;
  final String label;
  final bool shown;

  /// Where it lies when nobody sees it. Small, so that YouTube sends a small picture along.
  static const hiddenAt = Rect.fromLTWH(0, 0, stageMin + 2 * stageFrame, stageMin + 2 * stageFrame);
  @override
  State<StageView> createState() => _StageViewState();
}

class _StageViewState extends State<StageView> {
  @override
  Widget build(BuildContext context) {
    final skin = SkinScope.of(context);
    return IgnorePointer(
      ignoring: !widget.shown,
      child: ExcludeSemantics(
        excluding: !widget.shown,
        child: Semantics(
          container: true,
          label: widget.label,
          child: Container(
            padding: const EdgeInsets.all(stageFrame),
            decoration: BoxDecoration(
              // Black glass, as around the screen itself.
              color: mix(skin.shellShadow, const Color(0xFF101114), 0.86),
              borderRadius: BorderRadius.circular(4),
            ),
            // Keys go back to the device as soon as something else is touched.
            child: TapRegion(
              onTapOutside: (_) {
                if (FocusScope.of(context).focusedChild?.context?.findAncestorStateOfType<_StageViewState>() == this) {
                  FocusScope.of(context).focusedChild?.unfocus();
                }
              },
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
