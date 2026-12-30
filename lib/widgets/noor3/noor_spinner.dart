import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// An arc that turns while something loads. Only put it on the screen while
/// that is so: it keeps the screen awake.
class NoorSpinner extends StatefulWidget {
  const NoorSpinner(
      {super.key, required this.size, required this.color, this.line});

  final double size;
  final Color color;

  /// How thick the arc is, when it runs along the very edge of [size]. Left
  /// out it is a small icon.
  final double? line;

  @override
  State<NoorSpinner> createState() => _NoorSpinnerState();
}

class _NoorSpinnerState extends State<NoorSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn =
      AnimationController(vsync: this, duration: const Duration(seconds: 1));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Less motion asked by the phone: the arc stands still.
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn.stop();
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: RotationTransition(
          turns: _turn,
          child: CustomPaint(
              size: Size.square(widget.size),
              painter: _Arc(widget.color, widget.line)),
        ),
      );
}

class _Arc extends CustomPainter {
  const _Arc(this.color, this.line);
  final Color color;
  final double? line;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    final wide = line ?? 2 * k;
    final radius = line == null ? 9 * k : (size.width - wide) / 2;
    canvas.drawArc(
        Rect.fromCircle(center: size.center(Offset.zero), radius: radius),
        -math.pi / 2,
        // Along an edge a third of the way round is enough.
        (line == null ? 289 : 120) / 180 * math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = wide
          ..color = color);
  }

  @override
  bool shouldRepaint(_Arc old) => old.color != color || old.line != line;
}
