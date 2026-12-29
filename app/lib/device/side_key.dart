/// The two small round keys in the corners beside the wheel: options and back.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../stereo/front_key.dart' show Print, PrintPainter;
import 'click_wheel.dart' show edgePaint;
import 'skin.dart';

/// How large they are and where their centres lie: in the corners of [room], clear of the wheel. Pure, so tests can check it.
({double size, Offset left, Offset right}) sideKeys(Rect room, Offset wheelCentre, double wheel) {
  Offset left(double d) => room.topLeft + Offset(d / 2, d / 2);
  Offset right(double d) => room.topRight + Offset(-d / 2, d / 2);
  var d = (wheel * 0.135).clamp(34.0, 60.0);
  bool clear() => math.min((left(d) - wheelCentre).distance, (right(d) - wheelCentre).distance) >= wheel / 2 + d / 2 + 5;
  while (d > 22 && !clear()) {
    d -= 1;
  }
  return (size: d, left: left(d), right: right(d));
}

class SideKey extends StatefulWidget {
  const SideKey(this.label, {super.key, required this.print, required this.size, required this.onTap, this.onHold});
  final String label;
  final Print print;

  /// Of the key itself. What can be pressed around it is larger, see [area].
  final double size;
  final VoidCallback onTap;
  final VoidCallback? onHold;

  static double area(double size) => math.max(48, size);
  @override
  State<SideKey> createState() => _SideKeyState();
}

class _SideKeyState extends State<SideKey> {
  bool _down = false;
  void _press(bool down) => setState(() => _down = down);

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        label: widget.label,
        onTap: widget.onTap,
        onLongPress: widget.onHold,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _press(true),
          onTapCancel: () => _press(false),
          onTap: () {
            _press(false);
            widget.onTap();
          },
          onLongPress: widget.onHold == null
              ? null
              : () {
                  _press(false);
                  widget.onHold!();
                },
          child: Center(
            child: RepaintBoundary(
              child: CustomPaint(size: Size.square(widget.size), painter: _SideKeyPainter(SkinScope.of(context), widget.print, _down)),
            ),
          ),
        ),
      );
}

const _white = Color(0xFFFFFFFF), _black = Color(0xFF000000);

/// Of the shell's own plastic, set into it like the wheel.
class _SideKeyPainter extends CustomPainter {
  _SideKeyPainter(this.skin, this.print, this.down);
  final Skin skin;
  final Print print;
  final bool down;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2;
    Rect at(double radius) => Rect.fromCircle(center: c, radius: radius);
    canvas.drawCircle(c, r, Paint()..color = mix(skin.shellShadow, _black, 0.55));
    canvas.drawCircle(c, r - 0.75, edgePaint(at(r), mix(skin.shellShadow, _black, 0.65), mix(skin.shell, _white, 0.35), 1.5));
    final k = r - (down ? 3.4 : 2.8);
    canvas.drawCircle(
        c,
        k,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: down
                ? [mix(skin.shell, _black, 0.24), mix(skin.shell, _black, 0.1)]
                : [mix(skin.shell, _white, 0.24), mix(skin.shell, _black, 0.12)],
          ).createShader(at(k)));
    canvas.drawCircle(
        c,
        k - 0.6,
        down
            ? edgePaint(at(k), mix(skin.shell, _black, 0.4), mix(skin.shell, _black, 0.06), 1.2)
            : edgePaint(at(k), mix(skin.shell, _white, 0.5), mix(skin.shell, _black, 0.28), 1.2));
    final mark = size.width * 0.44;
    canvas.translate(c.dx - mark / 2, c.dy - mark / 2 + (down ? 0.6 : 0));
    PrintPainter(print, skin.shellPrint).paint(canvas, Size.square(mark));
  }

  @override
  bool shouldRepaint(_SideKeyPainter o) => o.skin != skin || o.print != print || o.down != down;
}
