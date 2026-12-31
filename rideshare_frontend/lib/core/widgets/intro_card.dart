import 'dart:math';

import '../ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';

/// Opens a form page: what this page is for, next to a small moving picture.
class IntroCard extends StatelessWidget {
  const IntroCard({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    this.around = const [],
    this.colors = const [Color(0xFFC9F7E0), Color(0xFFE9FFF4)],
    this.color = AppColors.primary,
  });

  final IconData icon;
  final String title;
  final String text;

  /// Small icons that circle around the big one.
  final List<IconData> around;
  final List<Color> colors;
  final Color color;

  static const danger = [Color(0xFFFFDAD6), Color(0xFFFFF3F1)];
  static const sun = [Color(0xFFFFE4C4), Color(0xFFFFF6EA)];

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 16, 10, 16),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: Colors.white, width: 1.5),
      boxShadow: AppColors.softShadow,
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppText.headlineSm.copyWith(color: color)),
              const SizedBox(height: 4),
              Text(text, style: AppText.bodyMd),
            ],
          ),
        ),
        const SizedBox(width: 6),
        ExcludeSemantics(
          child: _Orbit(icon: icon, around: around, color: color),
        ),
      ],
    ),
  );
}

class _Orbit extends StatefulWidget {
  const _Orbit({required this.icon, required this.around, required this.color});

  final IconData icon;
  final List<IconData> around;
  final Color color;

  @override
  State<_Orbit> createState() => _OrbitState();
}

class _OrbitState extends State<_Orbit> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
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
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: 104,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final pop = Curves.elasticOut.transform(
            (_controller.value / .8).clamp(0, 1),
          );
          final turn = Curves.easeOutCubic.transform(_controller.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              for (final (size, alpha) in const [(100.0, .10), (76.0, .16)])
                Container(
                  width: size * turn,
                  height: size * turn,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: alpha),
                  ),
                ),
              Transform.scale(
                scale: pop,
                child: Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: AppColors.softShadow,
                  ),
                  child: Icon(widget.icon, color: Colors.white, size: 28),
                ),
              ),
              for (final (i, icon) in widget.around.indexed)
                Transform.translate(
                  offset: Offset.fromDirection(
                    -pi * .75 + i * 2 * pi / widget.around.length + turn * pi,
                    42 * turn,
                  ),
                  child: Opacity(
                    opacity: turn,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: AppColors.softShadow,
                      ),
                      child: Icon(icon, size: 16, color: widget.color),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}
