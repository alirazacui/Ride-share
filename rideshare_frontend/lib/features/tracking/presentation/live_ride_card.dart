import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../live_tracker.dart';
import 'live_ride_screen.dart';

/// Opens the live map; shown on a booking or ride while it is live.
class LiveRideCard extends StatelessWidget {
  const LiveRideCard({
    super.key,
    required this.tripId,
    required this.asDriver,
    this.onClosed,
  });

  /// Back from the map: things may have changed meanwhile.
  final VoidCallback? onClosed;

  final int tripId;
  final bool asDriver;

  @override
  Widget build(BuildContext context) {
    final tracker = context.watch<LiveTracker?>();
    final sharing = tracker?.tripId == tripId && (tracker?.isSharing ?? false);
    return Material(
      color: AppColors.secondaryContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          await LiveRideScreen.open(context, tripId);
          onClosed?.call();
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.map_outlined, color: AppColors.primaryDeep),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Open live map',
                      style: AppText.headlineSm.copyWith(
                        color: AppColors.primaryDeep,
                      ),
                    ),
                    Text(
                      sharing
                          ? 'You are sharing your location'
                          : asDriver
                          ? 'See your passengers and get directions'
                          : 'See where your driver is',
                      style: AppText.bodyMd.copyWith(
                        color: AppColors.primaryDeep,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.primaryDeep),
            ],
          ),
        ),
      ),
    );
  }
}
