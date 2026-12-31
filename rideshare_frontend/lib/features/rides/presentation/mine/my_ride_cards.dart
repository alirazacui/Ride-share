import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/status_pill.dart';
import '../../../bookings/data/booking.dart';
import '../../data/ride.dart';

/// White card with a tap effect, shared by the "My Rides" lists.
class TapCard extends StatelessWidget {
  const TapCard({super.key, required this.child, required this.onTap});

  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(12),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );
}

/// From → to, one under the other.
class FromTo extends StatelessWidget {
  const FromTo({super.key, required this.from, required this.to});

  final String from;
  final String to;

  @override
  Widget build(BuildContext context) {
    Widget line(IconData icon, Color color, String name) => Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.labelLg,
          ),
        ),
      ],
    );
    return Column(
      children: [
        line(Icons.trip_origin, AppColors.secondary, from),
        const SizedBox(height: 8),
        line(Icons.location_on, AppColors.primaryDeep, to),
      ],
    );
  }
}

class _TopRow extends StatelessWidget {
  const _TopRow({required this.departure, required this.pill});

  final DateTime departure;
  final Widget pill;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          Formatters.dayTime(departure),
          overflow: TextOverflow.ellipsis,
          style: AppText.labelMd.copyWith(color: AppColors.onSurfaceVariant),
        ),
      ),
      const SizedBox(width: 8),
      pill,
    ],
  );
}

/// A seat I booked on somebody's ride.
class MyBookingCard extends StatelessWidget {
  const MyBookingCard({super.key, required this.booking, required this.onTap});

  final Booking booking;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    return TapCard(
      onTap: onTap,
      child: Column(
        children: [
          _TopRow(
            departure: b.departureTime,
            pill: b.mustPay
                ? b.paymentStatus == 'PENDING'
                      ? const StatusPill(
                          label: 'Pay your driver',
                          color: AppColors.tertiary,
                        )
                      : const StatusPill(
                          label: 'Payment not received',
                          color: AppColors.error,
                        )
                : b.canRate
                ? const StatusPill(
                    label: 'Rate your driver',
                    color: AppColors.tertiary,
                  )
                : StatusPill.booking(
                    b.status,
                    waitingForMe: b.waitingFor == 'PASSENGER',
                  ),
          ),
          const SizedBox(height: 12),
          FromTo(from: b.pickup.name, to: b.dropoff.name),
          const Divider(height: 28, color: AppColors.surfaceContainer),
          Row(
            children: [
              Expanded(
                child: Text(
                  'With ${b.other.fullName} • '
                  '${b.seats} seat${b.seats == 1 ? '' : 's'}',
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodySm,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                Formatters.rupees(b.totalFare),
                style: AppText.headlineSm.copyWith(
                  color: AppColors.primaryDeep,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A ride I offer as the driver.
class OfferedRideCard extends StatelessWidget {
  const OfferedRideCard({super.key, required this.ride, required this.onTap});

  final Ride ride;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final waiting = ride.status == 'SCHEDULED' ? ride.pendingRequests : 0;
    return TapCard(
      onTap: onTap,
      child: Column(
        children: [
          _TopRow(
            departure: ride.departureTime,
            pill: waiting > 0
                ? StatusPill(
                    label: '$waiting new request${waiting == 1 ? '' : 's'}',
                    color: AppColors.tertiary,
                  )
                : StatusPill.ride(ride.status),
          ),
          const SizedBox(height: 12),
          if (ride.repeats) ...[
            Row(
              children: [
                const Icon(
                  Icons.event_repeat,
                  size: 16,
                  color: AppColors.secondary,
                ),
                const SizedBox(width: 10),
                Text(
                  'Repeated ride',
                  style: AppText.labelMd.copyWith(color: AppColors.secondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          FromTo(from: ride.stops.first.name, to: ride.stops.last.name),
          const Divider(height: 28, color: AppColors.surfaceContainer),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${ride.bookedSeats} of ${ride.totalSeats} seats taken • '
                  '${Formatters.km(ride.distanceKm)}',
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodySm,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                Formatters.rupees(ride.farePerSeat),
                style: AppText.headlineSm.copyWith(
                  color: AppColors.primaryDeep,
                ),
              ),
              const Text(' / seat', style: AppText.bodySm),
            ],
          ),
        ],
      ),
    );
  }
}
