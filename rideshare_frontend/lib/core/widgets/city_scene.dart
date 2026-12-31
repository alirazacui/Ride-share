import '../ui.dart';

/// A small Pakistani town at sunrise. The sun comes up and a shared car drives
/// through, once. Decoration only.
class CityScene extends StatefulWidget {
  const CityScene({super.key, this.height = 170, this.radius = 28});

  final double height;
  final double radius;

  @override
  State<CityScene> createState() => _CitySceneState();
}

class _CitySceneState extends State<CityScene>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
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
    child: RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: CustomPaint(
          size: Size(double.infinity, widget.height),
          painter: _CityPainter(_controller),
          child: SizedBox(height: widget.height, width: double.infinity),
        ),
      ),
    ),
  );
}

class _CityPainter extends CustomPainter {
  _CityPainter(this.time) : super(repaint: time);

  final Animation<double> time;

  static double _part(double t, double from, double to, Curve curve) =>
      curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, t = time.value;
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF9BEFD0), Color(0xFFD8FBEB), Color(0xFFFFF0D2)],
          stops: [0, .55, .8],
        ).createShader(all),
    );

    final rise = _part(t, 0, .55, Curves.easeOutCubic);
    final sun = Offset(w * .74, h * (.72 - .42 * rise));
    canvas.drawCircle(sun, h * .24, Paint()..color = const Color(0x40FFC65C));
    canvas.drawCircle(sun, h * .15, Paint()..color = const Color(0xFFFFC65C));

    final cloud = Paint()..color = const Color(0xD9FFFFFF);
    for (final (x, y, s) in const [(.18, .2, 1.0), (.5, .13, .7)]) {
      final at = Offset(w * (x + .06 * t), h * y);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: at, width: 52 * s, height: 13 * s),
          const Radius.circular(9),
        ),
        cloud,
      );
      canvas.drawCircle(at.translate(-7 * s, -7 * s), 10 * s, cloud);
      canvas.drawCircle(at.translate(8 * s, -5 * s), 8 * s, cloud);
    }

    final ground = h * .78;
    // Hills, then buildings that grow out of the ground, near ones darker.
    canvas.drawPath(
      Path()
        ..moveTo(0, ground)
        ..quadraticBezierTo(w * .2, h * .42, w * .46, ground)
        ..quadraticBezierTo(w * .72, h * .5, w, ground * .86)
        ..lineTo(w, ground)
        ..close(),
      Paint()..color = const Color(0xFF7FDDB8),
    );
    final town = Paint()..color = const Color(0xFF1F8F70);
    final light = Paint()..color = const Color(0xFFFFE7A8);
    for (final (i, (x, width, height)) in const [
      (.04, .09, .26),
      (.14, .07, .38),
      (.34, .08, .32),
      (.62, .08, .3),
      (.71, .1, .42),
      (.89, .09, .27),
    ].indexed) {
      final up = _part(t, .05 + i * .05, .4 + i * .05, Curves.easeOutBack);
      final top = ground - h * height * up;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(w * x, top, w * (x + width), ground),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        ),
        town,
      );
      if (up < .9) continue;
      for (var row = top + 9; row < ground - 10; row += 13) {
        for (final side in const [.24, .62]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(w * (x + width * side), row, 4.5, 6),
              const Radius.circular(1),
            ),
            light,
          );
        }
      }
    }

    // The mosque in the middle.
    final m = _part(t, .15, .55, Curves.easeOutBack);
    final green = Paint()..color = const Color(0xFF055842);
    final base = ground - h * .17 * m, cx = w * .52;
    canvas.drawRect(
      Rect.fromLTRB(cx - w * .075, base, cx + w * .075, ground),
      green,
    );
    canvas.drawPath(
      Path()
        ..moveTo(cx - w * .055, base)
        ..cubicTo(
          cx - w * .08,
          base - h * .13 * m,
          cx - w * .015,
          base - h * .15 * m,
          cx,
          base - h * .22 * m,
        )
        ..cubicTo(
          cx + w * .015,
          base - h * .15 * m,
          cx + w * .08,
          base - h * .13 * m,
          cx + w * .055,
          base,
        ),
      Paint()..color = const Color(0xFF84F4BC),
    );
    for (final side in const [-1, 1]) {
      final x = cx + side * w * .095;
      canvas.drawRect(
        Rect.fromLTRB(x - 3, ground - h * .38 * m, x + 3, ground),
        green,
      );
      canvas.drawCircle(
        Offset(x, ground - h * .38 * m),
        5 * m,
        Paint()..color = const Color(0xFF84F4BC),
      );
    }

    // Road.
    canvas.drawRect(
      Rect.fromLTRB(0, ground, w, h),
      Paint()..color = const Color(0xFF12382E),
    );
    final mark = Paint()
      ..color = const Color(0x99D9F7EA)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (var x = 8.0; x < w; x += 30) {
      canvas.drawLine(
        Offset(x, (ground + h) / 2 + 3),
        Offset(x + 14, (ground + h) / 2 + 3),
        mark,
      );
    }

    // The car stops a little before the middle.
    final drive = _part(t, .1, 1, Curves.easeOutCubic);
    _car(canvas, Offset(-50 + (w * .3 + 50) * drive, ground + 8), h / 170);
  }

  void _car(Canvas canvas, Offset at, double s) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(s);
    canvas.drawOval(
      const Rect.fromLTWH(-2, 5, 66, 7),
      Paint()..color = const Color(0x40000000),
    );
    canvas.drawPath(
      Path()
        ..moveTo(12, -12)
        ..quadraticBezierTo(18, -26, 28, -26)
        ..lineTo(38, -26)
        ..quadraticBezierTo(47, -25, 53, -12)
        ..close(),
      Paint()..color = const Color(0xFF0F8A6A),
    );
    canvas.drawPath(
      Path()
        ..moveTo(17, -12)
        ..quadraticBezierTo(21, -22, 28, -22)
        ..lineTo(31, -22)
        ..lineTo(31, -12)
        ..close()
        ..moveTo(34, -12)
        ..lineTo(34, -22)
        ..lineTo(38, -22)
        ..quadraticBezierTo(44, -21, 48, -12)
        ..close(),
      Paint()..color = const Color(0xFFE9FFF4),
    );
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        const Rect.fromLTWH(0, -13, 63, 16),
        topLeft: const Radius.circular(7),
        topRight: const Radius.circular(9),
        bottomLeft: const Radius.circular(4),
        bottomRight: const Radius.circular(4),
      ),
      Paint()..color = const Color(0xFF84F4BC),
    );
    canvas.drawCircle(
      const Offset(60, -7),
      2.4,
      Paint()..color = const Color(0xFFFFF3C4),
    );
    for (final x in const [15.0, 48.0]) {
      canvas.drawCircle(
        Offset(x, 4),
        6.5,
        Paint()..color = const Color(0xFF0B1F1A),
      );
      canvas.drawCircle(
        Offset(x, 4),
        2.6,
        Paint()..color = const Color(0xFFD9F7EA),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CityPainter old) => false;
}
