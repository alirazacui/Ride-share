import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../core/theme/app_colors.dart';
import 'traced_stroke.dart';

/// Draws traced artwork as lines that trace themselves in, then "fills" it:
/// either with [fillImage] (pixel-exact logo) or by filling the outlines.
class TracedArtPainter extends CustomPainter {
  TracedArtPainter({
    required this.strokes,
    required this.groupProgress,
    required this.fillProgress,
    this.fillImage,
    this.strokeScale = 1,
  });

  final List<TracedStroke> strokes;

  /// Drawing progress (0..1) for each stroke group, indexed by group number.
  final List<double> groupProgress;

  /// 0..1 — the solid artwork fading in over the lines.
  final double fillProgress;

  /// When set, the fill stage draws this image (stretched to the canvas).
  final ui.Image? fillImage;

  /// Multiplier for the line width (small text needs thinner lines).
  final double strokeScale;

  // Built paths only depend on (artwork, size): cache them.
  static final Map<List<TracedStroke>, (Size, List<_Built>)> _cache = {};

  List<_Built> _built(Size size) {
    final cached = _cache[strokes];
    if (cached != null && cached.$1 == size) return cached.$2;
    final built = [for (final s in strokes) _Built.from(s, size)];
    _cache[strokes] = (size, built);
    return built;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final built = _built(size);
    final strokeWidth = math.max(1.2, size.width / 260) * strokeScale;
    final lineOpacity = 1 - Curves.easeIn.transform(fillProgress);

    if (lineOpacity > 0) {
      for (var g = 0; g < groupProgress.length; g++) {
        final group = built.where((b) => b.stroke.group == g).toList();
        _drawGroup(canvas, group, groupProgress[g], strokeWidth, lineOpacity);
      }
    }

    if (fillProgress <= 0) return;
    final fillOpacity = Curves.easeOut.transform(fillProgress);
    final image = fillImage;
    if (image != null) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Offset.zero & size,
        Paint()
          ..filterQuality = FilterQuality.high
          ..color = Color.fromRGBO(0, 0, 0, fillOpacity),
      );
    } else {
      // Fill each colour's outlines (even-odd keeps letter holes open).
      for (final accent in [false, true]) {
        final path = Path()..fillType = PathFillType.evenOdd;
        for (final b in built.where((b) => b.stroke.isAccent == accent)) {
          path.addPath(b.path, Offset.zero);
        }
        canvas.drawPath(
          path,
          Paint()..color = _color(accent).withValues(alpha: fillOpacity),
        );
      }
    }
  }

  static Color _color(bool accent) =>
      accent ? AppColors.accent : AppColors.primary;

  /// Strokes in a group start one after another (left to right) and overlap,
  /// so the drawing flows across the artwork instead of appearing all at once.
  void _drawGroup(
    Canvas canvas,
    List<_Built> group,
    double progress,
    double strokeWidth,
    double opacity,
  ) {
    if (progress <= 0 || group.isEmpty) return;
    const overlap = 0.55; // share of the timeline each stroke spends drawing
    final n = group.length;

    for (var i = 0; i < n; i++) {
      final start = n == 1 ? 0.0 : (i / (n - 1)) * (1 - overlap);
      final local = ((progress - start) / overlap).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final t = Curves.easeInOutCubic.transform(local);
      final color = _color(group[i].stroke.isAccent);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color.withValues(alpha: opacity);

      for (final metric in group[i].metrics) {
        final length = metric.length * t;
        canvas.drawPath(metric.extractPath(0, length), paint);

        // A soft glowing "pen tip" while the line is still being drawn.
        if (t < 1) {
          final tangent = metric.getTangentForOffset(length);
          if (tangent != null) {
            canvas.drawCircle(
              tangent.position,
              strokeWidth * 2.6,
              Paint()
                ..color = AppColors.accent.withValues(alpha: 0.85 * opacity)
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
            );
            canvas.drawCircle(
              tangent.position,
              strokeWidth * 0.9,
              Paint()..color = color.withValues(alpha: opacity),
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(TracedArtPainter old) =>
      old.fillProgress != fillProgress ||
      old.fillImage != fillImage ||
      old.strokes != strokes ||
      !_listEquals(old.groupProgress, groupProgress);

  static bool _listEquals(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _Built {
  _Built(this.stroke, this.path, this.metrics);

  factory _Built.from(TracedStroke stroke, Size size) {
    final p = stroke.points;
    final path = Path()..moveTo(p[0] * size.width, p[1] * size.height);
    for (var i = 2; i < p.length; i += 2) {
      path.lineTo(p[i] * size.width, p[i + 1] * size.height);
    }
    path.close();
    return _Built(stroke, path, path.computeMetrics().toList());
  }

  final TracedStroke stroke;
  final Path path;
  final List<ui.PathMetric> metrics;
}
