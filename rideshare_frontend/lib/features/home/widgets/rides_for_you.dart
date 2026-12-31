import '../../../core/ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/appear_in.dart';
import '../../rides/data/ride.dart';
import '../../rides/data/rides_repository.dart';

/// Rides our trained model expects this user to like, side by side.
class RidesForYou extends StatelessWidget {
  const RidesForYou({super.key, required this.data, required this.onOpen});

  final RidesForUser data;
  final ValueChanged<Ride> onOpen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              data.personal ? 'Rides for you' : 'Good rides to start with',
              style: AppText.headlineSm,
            ),
            Text(
              data.personal
                  ? 'Chosen from your rides and searches'
                  : 'They become personal after your first rides',
              style: AppText.bodySm,
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, item) in data.rides.indexed)
                AppearIn(
                  key: ValueKey(item.ride.id),
                  index: i,
                  child: Padding(
                    padding: EdgeInsets.only(left: i == 0 ? 0 : 12),
                    child: RideTile(
                      ride: item.ride,
                      reasons: item.reasons,
                      first: i == 0,
                      onTap: () => onOpen(item.ride),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// A ride in short, for lists that scroll sideways.
class RideTile extends StatelessWidget {
  const RideTile({
    super.key,
    required this.ride,
    this.reasons = const [],
    this.first = false,
    required this.onTap,
  });

  final Ride ride;
  final List<String> reasons;

  /// The best match is the dark one.
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = first ? Colors.white : AppColors.onSurface;
    final soft = first ? AppColors.accent : AppColors.secondary;
    Widget stop(IconData icon, String name) => Row(
      children: [
        Icon(icon, size: 16, color: soft),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.labelLg.copyWith(color: ink),
          ),
        ),
      ],
    );
    return SizedBox(
      width: 256,
      child: Material(
        color: first ? AppColors.primary : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: first
              ? BorderSide.none
              : const BorderSide(color: AppColors.surfaceHigh),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (reasons.isNotEmpty) ...[
                  Text(
                    reasons.join(', '),
                    style: AppText.labelMd.copyWith(color: soft),
                  ),
                  const SizedBox(height: 10),
                ],
                stop(Icons.trip_origin, ride.from.name),
                Padding(
                  padding: const EdgeInsets.only(left: 7),
                  child: Container(
                    width: 2,
                    height: 12,
                    color: soft.withValues(alpha: .5),
                  ),
                ),
                stop(Icons.place, ride.to.name),
                const SizedBox(height: 14),
                const Spacer(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            Formatters.dayTime(ride.departureTime),
                            style: AppText.bodySm.copyWith(color: ink),
                          ),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  ride.driver.fullName.split(' ').first,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.bodySm.copyWith(color: ink),
                                ),
                              ),
                              if (ride.driver.ratingCount > 0) ...[
                                const SizedBox(width: 6),
                                Icon(Icons.star_rounded, size: 15, color: soft),
                                Text(
                                  ride.driver.rating.toStringAsFixed(1),
                                  style: AppText.bodySm.copyWith(color: ink),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    Text(
                      Formatters.rupees(ride.displayFare),
                      style: AppText.headlineSm.copyWith(color: ink),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
