import '../ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'city_scene.dart';

/// The app's signature: a small car drives a dashed road to its pin, once.
/// Decoration only, so screen readers skip it.
class RouteDrive extends StatefulWidget {
  const RouteDrive({
    super.key,
    this.height = 64,
    this.color = AppColors.primary,
    this.carColor = AppColors.accent,
  });

  final double height;
  final Color color;
  final Color carColor;

  @override
  State<RouteDrive> createState() => _RouteDriveState();
}

class _RouteDriveState extends State<RouteDrive>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );
  late final _drive = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOutCubic,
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
    _drive.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(
          painter: _RoutePainter(_drive, widget.color, widget.carColor),
        ),
      ),
    ),
  );
}

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.drive, this.color, this.carColor) : super(repaint: drive);

  final Animation<double> drive;
  final Color color;
  final Color carColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final road = Path()
      ..moveTo(10, h * .74)
      ..cubicTo(w * .28, h * 1.05, w * .3, h * .08, w * .54, h * .36)
      ..cubicTo(w * .72, h * .58, w * .78, h * .86, w - 20, h * .42);
    final line = road.computeMetrics().first;
    final done = line.length * drive.value;

    final dash = Paint()
      ..color = color.withValues(alpha: .35)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5;
    for (var d = done; d < line.length; d += 10) {
      canvas.drawPath(line.extractPath(d, d + 4), dash);
    }
    canvas.drawPath(
      line.extractPath(0, done),
      Paint()
        ..color = carColor
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.5,
    );
    canvas.drawCircle(Offset(10, h * .74), 5, Paint()..color = carColor);

    // The pin drops in when the car is nearly there.
    final arrive = Curves.elasticOut.transform(
      ((drive.value - .8) / .2).clamp(0.0, 1.0),
    );
    if (arrive > 0) {
      final tip = Offset(w - 20, h * .42), r = 8 * arrive;
      final head = tip.translate(0, -r * 1.7);
      final pin = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(head.dx - r * .85, head.dy + r * .5)
        ..lineTo(head.dx + r * .85, head.dy + r * .5)
        ..close()
        ..addOval(Rect.fromCircle(center: head, radius: r));
      canvas.drawPath(pin, Paint()..color = carColor);
      canvas.drawCircle(head, r * .38, Paint()..color = AppColors.primaryDeep);
    }

    final at = line.getTangentForOffset(done.clamp(0, line.length - 14))!;
    canvas.save();
    canvas.translate(at.position.dx, at.position.dy);
    canvas.rotate(-at.angle);
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 24, height: 13),
      const Radius.circular(5),
    );
    canvas.drawRRect(
      body.shift(const Offset(0, 1.5)),
      Paint()..color = const Color(0x33000000),
    );
    canvas.drawRRect(body, Paint()..color = Colors.white);
    final glass = Paint()..color = AppColors.primaryDeep;
    for (final (x, width) in const [(4.0, 4.0), (-6.5, 3.0)]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, 0), width: width, height: 9),
          const Radius.circular(1.5),
        ),
        glass,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RoutePainter old) =>
      old.color != color || old.carColor != carColor;
}

/// Friendly "nothing here yet" page.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.message,
    this.action,
  });

  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
    child: Column(
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(28)),
            boxShadow: AppColors.softShadow,
          ),
          child: CityScene(),
        ),
        const SizedBox(height: 24),
        Text(title, textAlign: TextAlign.center, style: AppText.headlineSm),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: AppText.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
        ),
        if (action != null) ...[const SizedBox(height: 20), action!],
      ],
    ),
  );
}
