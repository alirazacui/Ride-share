import '../ui.dart';

/// Soft mint light behind every page. Pages are see-through and the page
/// transition puts this behind them.
class BrandBackdrop extends StatelessWidget {
  const BrandBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      const Positioned.fill(
        child: ExcludeSemantics(
          child: RepaintBoundary(child: CustomPaint(painter: _LightPainter())),
        ),
      ),
      child,
    ],
  );
}

class _LightPainter extends CustomPainter {
  const _LightPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFDDF8EA), Color(0xFFF6FDF9), Color(0xFFE6F9EF)],
          stops: [0, .5, 1],
        ).createShader(all),
    );
    void glow(Offset at, double radius, Color color) => canvas.drawCircle(
      at,
      radius,
      Paint()
        ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: at, radius: radius)),
    );
    final w = size.width, h = size.height;
    glow(Offset(w * 1.02, h * .22), w * .62, const Color(0x5584F4BC));
    glow(Offset(-w * .08, h * .62), w * .6, const Color(0x40A8F0E0));
    glow(Offset(w * .95, h * .96), w * .55, const Color(0x4DFFE3B8));

    // Two roads far away.
    final road = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round
      ..color = const Color(0x2E84F4BC);
    canvas.drawPath(
      Path()
        ..moveTo(-20, h * .42)
        ..cubicTo(w * .4, h * .34, w * .3, h * .62, w + 20, h * .54),
      road,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * .1, h + 20)
        ..cubicTo(w * .2, h * .8, w * .9, h * .9, w * .8, h * .66),
      road,
    );
  }

  @override
  bool shouldRepaint(_LightPainter old) => false;
}

/// The new page glides in from the side while the old one steps back.
class BrandPageTransitions extends PageTransitionsBuilder {
  const BrandPageTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 420);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final page = BrandBackdrop(child: child);
    if (MediaQuery.disableAnimationsOf(context)) return page;
    final enter = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final leave = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      position: Tween(
        begin: Offset.zero,
        end: const Offset(-.22, 0),
      ).animate(leave),
      child: ScaleTransition(
        scale: Tween(begin: 1.0, end: .94).animate(leave),
        child: SlideTransition(
          position: Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(enter),
          child: AnimatedBuilder(
            animation: enter,
            // Round while it moves, like a card laid on top.
            builder: (_, child) => ClipRRect(
              borderRadius: BorderRadius.circular(36 * (1 - enter.value)),
              clipBehavior: enter.value == 1 ? Clip.none : Clip.antiAlias,
              child: child,
            ),
            child: page,
          ),
        ),
      ),
    );
  }
}
