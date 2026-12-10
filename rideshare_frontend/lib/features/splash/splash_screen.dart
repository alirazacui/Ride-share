import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_logo.dart';
import 'logo_paths.dart';
import 'tagline_paths.dart';
import 'traced_art_painter.dart';

/// Animated splash:
///   1. the logo's lines draw themselves and combine into the solid logo,
///   2. the catchword "Safe, Affordable, Route Matched" is drawn the same way,
///   3. a thin loading line fills, then [onFinished] is called.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const _total = Duration(milliseconds: 5600);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _total,
  );

  // Timeline (fractions of the total duration).
  late final Animation<double> _logoIcon = _interval(0.00, 0.36);
  late final Animation<double> _logoText = _interval(0.18, 0.45);
  late final Animation<double> _logoFill = _interval(0.40, 0.53);
  late final Animation<double> _settle = _interval(
    0.40,
    0.58,
    Curves.easeOutBack,
  );
  late final Animation<double> _taglineLines = _interval(0.52, 0.80);
  late final Animation<double> _taglineFill = _interval(0.78, 0.88);
  late final Animation<double> _loader = _interval(
    0.80,
    1.00,
    Curves.easeInOut,
  );

  ui.Image? _logo;

  Animation<double> _interval(
    double begin,
    double end, [
    Curve curve = Curves.linear,
  ]) => CurvedAnimation(
    parent: _controller,
    curve: Interval(begin, end, curve: curve),
  );

  @override
  void initState() {
    super.initState();
    _loadLogo();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onFinished();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating || _controller.isCompleted) return;
    // Respect the system "remove animations" accessibility setting.
    if (MediaQuery.of(context).disableAnimations) _controller.value = 0.9;
    _controller.forward();
  }

  Future<void> _loadLogo() async {
    final data = await rootBundle.load('assets/logo_transparent.png');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    if (!mounted) {
      frame.image.dispose();
      return;
    }
    setState(() => _logo = frame.image);
  }

  @override
  void dispose() {
    _controller.dispose();
    _logo?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final logoWidth = (width * 0.72).clamp(220.0, 420.0);
    final taglineWidth = logoWidth * 0.95;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: const Color(0x00000000),
      ),
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            // Slight zoom-in that settles when the lines turn into the solid logo.
            final scale = 0.94 + 0.06 * _settle.value;
            return Stack(
              children: [
                // Soft mint glow behind the logo, grows with the fill.
                Center(
                  child: Opacity(
                    opacity: 0.35 * _logoFill.value,
                    child: Container(
                      width: logoWidth * 1.3,
                      height: logoWidth * 1.3,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [AppColors.accent, Color(0x0084F4BC)],
                        ),
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Transform.scale(
                        scale: scale,
                        child: Hero(
                          tag: AppLogo.heroTag,
                          child: CustomPaint(
                            size: Size(logoWidth, logoWidth / logoAspectRatio),
                            painter: TracedArtPainter(
                              strokes: logoStrokes,
                              groupProgress: [_logoIcon.value, _logoText.value],
                              fillProgress: _logoFill.value,
                              fillImage: _logo,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Semantics(
                        label: taglineText,
                        child: CustomPaint(
                          size: Size(
                            taglineWidth,
                            taglineWidth / taglineAspectRatio,
                          ),
                          painter: TracedArtPainter(
                            strokes: taglineStrokes,
                            groupProgress: [_taglineLines.value],
                            fillProgress: _taglineFill.value,
                            strokeScale: 0.55,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Thin progress line at the bottom.
                Positioned(
                  left: width * 0.3,
                  right: width * 0.3,
                  bottom: 56 + MediaQuery.paddingOf(context).bottom,
                  child: Opacity(
                    opacity: _loader.value > 0 ? 1 : 0,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: _loader.value,
                        minHeight: 3,
                        backgroundColor: AppColors.accent.withValues(
                          alpha: 0.25,
                        ),
                        valueColor: const AlwaysStoppedAnimation(
                          AppColors.primary,
                        ),
                      ),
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
}
