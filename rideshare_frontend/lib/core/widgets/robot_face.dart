import 'dart:math';

import '../ui.dart';

import '../theme/app_colors.dart';

/// The assistant as a small robot. It pops up, shakes its antenna and blinks once
/// every time [greeting] changes, and then sits still.
class RobotFace extends StatefulWidget {
  const RobotFace({super.key, this.size = 50, this.greeting = 0});

  final double size;
  final int greeting;

  @override
  State<RobotFace> createState() => _RobotFaceState();
}

class _RobotFaceState extends State<RobotFace>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _started = false;

  void _greet() => MediaQuery.disableAnimationsOf(context)
      ? _controller.value = 1
      : _controller.forward(from: 0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) _greet();
    _started = true;
  }

  @override
  void didUpdateWidget(RobotFace old) {
    super.didUpdateWidget(old);
    if (old.greeting != widget.greeting) _greet();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _controller,
      builder: (_, _) => CustomPaint(
        size: Size.square(widget.size),
        painter: _RobotPainter(_controller.value),
      ),
    ),
  );
}

class _RobotPainter extends CustomPainter {
  const _RobotPainter(this.t);

  final double t; // 0..1, the greeting; still at 1

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100); // drawn on a 100 x 100 board
    final fill = Paint()..isAntiAlias = true;

    // Round badge behind the robot.
    canvas.drawCircle(
      const Offset(50, 50),
      49,
      fill
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFD9FFEC), AppColors.accent],
        ).createShader(const Rect.fromLTWH(0, 0, 100, 100)),
    );
    fill.shader = null;

    // The head comes up with a small bounce and nods from side to side.
    final pop = Curves.easeOutBack.transform((t / .35).clamp(0, 1));
    final shake = sin(t * pi * 6) * (1 - t);
    canvas
      ..translate(50, 56 + 14 * (1 - pop))
      ..rotate(shake * .12);

    final dark = fill..color = AppColors.primaryDeep;
    // Antenna, leaning more than the head.
    final tip = Offset(shake * 9, -37);
    canvas
      ..drawLine(
        const Offset(0, -22),
        tip,
        Paint()
          ..color = AppColors.primaryDeep
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      )
      ..drawCircle(tip, 5.5, Paint()..color = AppColors.warning);
    // Ears and head.
    RRect box(double w, double h, double r, [Offset at = Offset.zero]) =>
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: at, width: w, height: h),
          Radius.circular(r),
        );
    canvas
      ..drawRRect(box(72, 16, 7), dark)
      ..drawRRect(box(60, 46, 17), dark)
      ..drawRRect(box(54, 40, 14), Paint()..color = Colors.white)
      ..drawRRect(box(46, 28, 11), dark);

    // Eyes: one blink near the end.
    final blink = t > .7 && t < .86 ? (((t - .78).abs()) / .08) : 1.0;
    final eye = Paint()..color = AppColors.accent;
    for (final x in [-11.0, 11.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x, -3),
          width: 9,
          height: max(11 * blink, 1.5),
        ),
        eye,
      );
    }
    canvas.drawArc(
      const Rect.fromLTWH(-7, -2, 14, 11),
      .25 * pi,
      .5 * pi,
      false,
      Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RobotPainter old) => old.t != t;
}
