import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/stars.dart';
import '../../bookings/data/booking.dart';

/// On a finished booking: asks for a rating, or shows the one already given.
class RatingCard extends StatelessWidget {
  const RatingCard({super.key, required this.booking, required this.onRate});

  final Booking booking;
  final VoidCallback onRate;

  static bool shownFor(Booking b) => b.canRate || b.myScore != null;

  @override
  Widget build(BuildContext context) {
    final name = booking.other.fullName.split(' ').first;
    final score = booking.myScore;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: score == null ? AppColors.amberTint : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: score == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'How was your ride with $name?',
                  style: AppText.headlineSm,
                ),
                const SizedBox(height: 2),
                const Text(
                  'Your rating helps others choose safe rides.',
                  style: AppText.bodyMd,
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: onRate, child: Text('Rate $name')),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('You rated $name', style: AppText.labelLg),
                const SizedBox(height: 6),
                Stars(score, size: 24),
                if (booking.myComment.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(booking.myComment, style: AppText.bodyMd),
                ],
              ],
            ),
    );
  }
}
