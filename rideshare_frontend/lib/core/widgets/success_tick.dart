import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// A tick that draws itself while small pieces fly out, once.
class SuccessTick extends StatefulWidget {
  const SuccessTick({super.key, this.size = 104});

  final double size;

  @override
  State<SuccessTick> createState() => _SuccessTickState();
}

class _SuccessTickState extends State<SuccessTick>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Center(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _TickPainter(_controller),
      ),
    ),
  );
}

class _TickPainter extends CustomPainter {
  _TickPainter(this.time) : super(repaint: time);

  final Animation<double> time;

  static const _colors = [
    AppColors.accent,
    AppColors.secondary,
    AppColors.warning,
  ];

  double _part(double from, double to, Curve curve) =>
      curve.transform(((time.value - from) / (to - from)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), r = size.width * .29;
    final fly = _part(.25, 1, Curves.easeOutCubic);
    if (fly > 0 && fly < 1) {
      for (var i = 0; i < 14; i++) {
        final angle = i * math.pi / 7 + .2;
        final far = r + r * (i.isEven ? .7 : .5) * fly;
        canvas.drawCircle(
          center + Offset(math.cos(angle), math.sin(angle)) * far,
          (i.isEven ? 3.5 : 2.5) * (1 - fly),
          Paint()..color = _colors[i % 3],
        );
      }
    }
    canvas.drawCircle(
      center,
      r * _part(0, .45, Curves.easeOutBack),
      Paint()..color = AppColors.primary,
    );
    final tick = Path()
      ..moveTo(center.dx - r * .42, center.dy + r * .02)
      ..lineTo(center.dx - r * .1, center.dy + r * .34)
      ..lineTo(center.dx + r * .46, center.dy - r * .3);
    final line = tick.computeMetrics().first;
    canvas.drawPath(
      line.extractPath(0, line.length * _part(.35, .7, Curves.easeOutCubic)),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = r * .17,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => false;
}
