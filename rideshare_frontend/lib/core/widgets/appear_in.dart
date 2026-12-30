import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Fades and lifts its child into place once, when it is first shown.
/// Give list items their [index] so they follow each other.
class AppearIn extends StatefulWidget {
  const AppearIn({super.key, this.index = 0, required this.child});

  final int index;
  final Widget child;

  @override
  State<AppearIn> createState() => _AppearInState();
}

class _AppearInState extends State<AppearIn>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  late final _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final _lift = Tween(
    begin: const Offset(0, 18),
    end: Offset.zero,
  ).animate(_curve);
  Timer? _wait;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_wait != null || _controller.value > 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    // Later items do not wait longer: they only appear while scrolling.
    final step = widget.index.clamp(0, 5);
    _wait = Timer(Duration(milliseconds: 55 * step), _controller.forward);
  }

  @override
  void dispose() {
    _wait?.cancel();
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve,
    child: AnimatedBuilder(
      animation: _lift,
      builder: (_, child) =>
          Transform.translate(offset: _lift.value, child: child),
      child: widget.child,
    ),
  );
}
