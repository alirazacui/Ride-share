import '../ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';

/// Header of every page inside the app: brand green with round lower corners,
/// and a road that draws itself once behind the title.
class BrandBar extends StatelessWidget implements PreferredSizeWidget {
  const BrandBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.leading,
    this.bottom,
    this.colors = AppColors.brandGradient,
  });

  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final Widget? leading;
  final PreferredSizeWidget? bottom;
  final List<Color> colors;

  static const _height = 68.0;
  static const _shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
  );

  @override
  Size get preferredSize =>
      Size.fromHeight(_height + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      // Text buttons in the bar are light, whatever the page uses.
      data: theme.copyWith(
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.accent,
            textStyle: AppText.labelLg,
          ),
        ),
      ),
      child: AppBar(
        toolbarHeight: _height,
        backgroundColor: colors.first,
        foregroundColor: Colors.white,
        shape: _shape,
        clipBehavior: Clip.antiAlias,
        elevation: 0,
        leading: leading,
        actions: actions == null
            ? null
            : [...actions!, const SizedBox(width: 8)],
        bottom: bottom,
        flexibleSpace: _BarArt(colors: colors),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.headlineSm.copyWith(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodySm.copyWith(color: AppColors.onBrandSoft),
              ),
          ],
        ),
      ),
    );
  }
}

class _BarArt extends StatefulWidget {
  const _BarArt({required this.colors});

  final List<Color> colors;

  @override
  State<_BarArt> createState() => _BarArtState();
}

class _BarArtState extends State<_BarArt> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  late final _draw = CurvedAnimation(
    parent: _controller,
    curve: const Interval(.15, 1, curve: Curves.easeInOutCubic),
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
    _draw.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: widget.colors,
          ),
        ),
        child: CustomPaint(
          painter: _BarPainter(_draw),
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.draw) : super(repaint: draw);

  final Animation<double> draw;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final soft = Paint()..color = const Color(0x14FFFFFF);
    canvas.drawCircle(Offset(w * .93, h * .05), h * .75, soft);
    canvas.drawCircle(Offset(w * .7, h * 1.25), h * .55, soft);

    final road = Path()
      ..moveTo(w * .4, h + 6)
      ..cubicTo(w * .55, h * .62, w * .7, h * 1.02, w * .8, h * .7)
      ..cubicTo(w * .87, h * .45, w * .93, h * .52, w + 8, h * .28);
    final line = road.computeMetrics().first;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4
      ..color = const Color(0x6684F4BC);
    for (var d = 0.0; d < line.length * draw.value; d += 11) {
      canvas.drawPath(line.extractPath(d, d + 5), paint);
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => false;
}
