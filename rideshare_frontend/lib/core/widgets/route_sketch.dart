import 'dart:math';

import 'package:latlong2/latlong.dart' show LatLng;

import '../ui.dart';

import '../theme/app_colors.dart';

/// The shape of a route, without a map: north is up, the line draws itself.
class RouteSketch extends StatelessWidget {
  const RouteSketch(this.points, {super.key, this.size = 64});

  final List<LatLng> points;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppColors.brandGradient,
        ),
        borderRadius: BorderRadius.circular(size / 4),
      ),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 1100),
        curve: Curves.easeInOutCubic,
        builder: (_, t, _) => CustomPaint(painter: _SketchPainter(points, t)),
      ),
    ),
  );
}

class _SketchPainter extends CustomPainter {
  _SketchPainter(this.points, this.t);

  final List<LatLng> points;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    // Degrees of longitude are shorter than degrees of latitude.
    final squeeze = cos(points.first.latitude * pi / 180);
    final flat = [
      for (final p in points) Offset(p.longitude * squeeze, -p.latitude),
    ];
    var box = Rect.fromPoints(flat.first, flat.first);
    for (final p in flat) {
      box = box.expandToInclude(Rect.fromPoints(p, p));
    }
    final room = size.width * .5;
    final scale = room / max(max(box.width, box.height), 1e-6);
    Offset place(Offset p) =>
        size.center(Offset.zero) + (p - box.center) * scale;

    final path = Path()..moveTo(place(flat.first).dx, place(flat.first).dy);
    if (flat.length == 2) {
      // Two points would be a dull straight line.
      final a = place(flat.first), b = place(flat.last);
      final side = Offset(-(b - a).dy, (b - a).dx) * .18;
      final m1 = Offset.lerp(a, b, .33)! + side;
      final m2 = Offset.lerp(a, b, .67)! - side;
      path.cubicTo(m1.dx, m1.dy, m2.dx, m2.dy, b.dx, b.dy);
    } else {
      for (final p in flat.skip(1)) {
        path.lineTo(place(p).dx, place(p).dy);
      }
    }
    final metric = path.computeMetrics().firstOrNull;
    if (metric == null) return;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * .06
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = AppColors.accent,
    );
    final dot = size.width * .075;
    canvas.drawCircle(place(flat.first), dot, Paint()..color = Colors.white);
    if (t > .95) {
      canvas.drawCircle(
        place(flat.last),
        dot,
        Paint()..color = const Color(0xFFFFC65C),
      );
    }
  }

  @override
  bool shouldRepaint(_SketchPainter old) => old.t != t || old.points != points;
}
