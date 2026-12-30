import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';

const starColor = Color(0xFFE67E22);

/// 1 to 5 stars, for reading.
class Stars extends StatelessWidget {
  const Stars(this.score, {super.key, this.size = 18});

  final int score;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$score of 5 stars',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            i <= score ? Icons.star_rounded : Icons.star_outline_rounded,
            size: size,
            color: starColor,
          ),
      ],
    ),
  );
}

/// Average and number of ratings, e.g. "4.8 ★ (12)", or "New".
class RatingSummary extends StatelessWidget {
  const RatingSummary({super.key, required this.rating, required this.count});

  final double rating;
  final int count;

  @override
  Widget build(BuildContext context) => count == 0
      ? const Text('No ratings yet', style: AppText.bodySm)
      : Semantics(
          label:
              '${rating.toStringAsFixed(1)} of 5 from $count '
              'rating${count == 1 ? '' : 's'}',
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.star_rounded, size: 16, color: starColor),
              const SizedBox(width: 2),
              Text(
                '${rating.toStringAsFixed(1)} ($count)',
                style: AppText.labelMd.copyWith(
                  color: AppColors.onTertiaryFixed,
                ),
              ),
            ],
          ),
        );
}
