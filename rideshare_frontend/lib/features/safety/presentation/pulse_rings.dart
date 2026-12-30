import 'package:material_ui/material_ui.dart';

/// Rings that spread out from [child], like a signal being sent.
/// Quicker while [urgent]. Still when the phone asks for less motion.
class PulseRings extends StatefulWidget {
  const PulseRings({
    super.key,
    required this.child,
    required this.size,
    required this.color,
    this.urgent = false,
  });

  final Widget child;

  /// Of the child; the rings reach 1.45 times as far.
  final double size;
  final Color color;
  final bool urgent;

  @override
  State<PulseRings> createState() => _PulseRingsState();
}

class _PulseRingsState extends State<PulseRings>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this);

  void _start() {
    _controller.duration = Duration(milliseconds: widget.urgent ? 1000 : 2600);
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = .4;
    } else {
      _controller.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start();
  }

  @override
  void didUpdateWidget(PulseRings old) {
    super.didUpdateWidget(old);
    if (old.urgent != widget.urgent) _start();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size * 1.45,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _RingsPainter(_controller, widget.color, widget.size),
            ),
          ),
        ),
        widget.child,
      ],
    ),
  );
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.wave, this.color, this.size) : super(repaint: wave);

  final Animation<double> wave;
  final Color color;
  final double size;

  @override
  void paint(Canvas canvas, Size area) {
    for (var i = 0; i < 3; i++) {
      final t = (wave.value + i / 3) % 1;
      canvas.drawCircle(
        area.center(Offset.zero),
        size / 2 * (1 + .45 * t),
        Paint()..color = color.withValues(alpha: .3 * (1 - t)),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.color != color || old.size != size;
}
