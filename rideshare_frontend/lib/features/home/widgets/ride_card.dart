import '../../../core/ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../rides/data/ride.dart';

/// Ride card from the Home design: badge row, driver header with price,
/// route timeline, then seats + actions. Women-only rides use the rose style.
class RideCard extends StatelessWidget {
  const RideCard({
    super.key,
    required this.ride,
    required this.onBook,
    required this.onDetails,
    this.isRouteMatch = false,
  });

  final Ride ride;
  final VoidCallback onBook;
  final VoidCallback onDetails;

  /// The ride came from a pickup/drop-off search.
  final bool isRouteMatch;

  @override
  Widget build(BuildContext context) {
    final rose = ride.isWomenOnly;
    final accent = rose ? AppColors.rose : AppColors.primaryDeep;

    return Container(
      decoration: BoxDecoration(
        color: rose ? AppColors.roseCard : Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: rose
                ? AppColors.rose.withValues(alpha: 0.08)
                : AppColors.onSurface.withValues(alpha: 0.06),
            blurRadius: rose ? 16 : 12,
            offset: Offset(0, rose ? 4 : 2),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onDetails,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BadgeRow(ride: ride, isRouteMatch: isRouteMatch),
                const SizedBox(height: 12),
                _DriverHeader(ride: ride, accent: accent),
                const SizedBox(height: 12),
                RouteTimeline(ride: ride),
                const SizedBox(height: 12),
                _Footer(
                  ride: ride,
                  accent: accent,
                  onBook: onBook,
                  onDetails: onDetails,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: AppText.labelSm.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}

class _BadgeRow extends StatelessWidget {
  const _BadgeRow({required this.ride, required this.isRouteMatch});

  final Ride ride;
  final bool isRouteMatch;

  @override
  Widget build(BuildContext context) {
    final mint = AppColors.secondaryContainer.withValues(alpha: 0.4);
    final Widget badge;
    if (ride.isWomenOnly) {
      badge = _Pill(
        icon: Icons.female,
        label: isRouteMatch ? 'Women-only • Route match' : 'Women-only ride',
        background: AppColors.roseTint,
        foreground: AppColors.rose,
      );
    } else if (ride.isMenOnly) {
      badge = _Pill(
        icon: Icons.male,
        label: isRouteMatch ? 'Men-only • Route match' : 'Men-only ride',
        background: AppColors.surfaceContainer,
        foreground: AppColors.primaryDeep,
      );
    } else if (isRouteMatch) {
      badge = _Pill(
        icon: Icons.auto_awesome,
        label: 'Matches your route',
        background: mint,
        foreground: AppColors.secondary,
      );
    } else {
      badge = _Pill(
        icon: Icons.route,
        label:
            '${Formatters.km(ride.distanceKm)} • ${Formatters.duration(ride.durationMinutes)}',
        background: mint,
        foreground: AppColors.secondary,
      );
    }

    final countdown = Formatters.departsIn(ride.departureTime);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // The badge takes the space it needs; only shrinks on very narrow screens.
        Flexible(child: badge),
        const SizedBox(width: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              countdown != null ? Icons.timer_outlined : Icons.schedule,
              size: 16,
              color: countdown != null
                  ? AppColors.tertiary
                  : AppColors.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text(
              countdown ?? Formatters.dayTime(ride.departureTime),
              style: AppText.labelSm.copyWith(
                color: countdown != null
                    ? AppColors.tertiary
                    : AppColors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DriverHeader extends StatelessWidget {
  const _DriverHeader({required this.ride, required this.accent});

  final Ride ride;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final driver = ride.driver;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DriverAvatar(driver: driver, badgeColor: accent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(driver.fullName, style: AppText.labelLg),
                  RatingChip(driver: driver),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                ride.vehicle.summary,
                style: AppText.bodySm,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(Icons.verified_user_outlined, size: 13, color: accent),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'CNIC & license checked',
                      overflow: TextOverflow.ellipsis,
                      style: AppText.labelSm.copyWith(
                        color: ride.isWomenOnly
                            ? AppColors.rose
                            : AppColors.secondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              Formatters.rupees(ride.displayFare),
              style: AppText.headlineSm.copyWith(
                color: accent,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text('per seat', style: AppText.bodySm),
            if (ride.isNegotiable)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Negotiable',
                  style: AppText.labelSm.copyWith(color: AppColors.secondary),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Driver photo (or initials) with a small verified badge.
class DriverAvatar extends StatelessWidget {
  const DriverAvatar({
    super.key,
    required this.driver,
    this.badgeColor = AppColors.secondary,
    this.size = 48,
  });

  final RideDriver driver;
  final Color badgeColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = Center(
      child: Text(
        driver.initials,
        style: AppText.labelLg.copyWith(color: Colors.white),
      ),
    );
    return SizedBox(
      width: size + 4,
      height: size + 4,
      child: Stack(
        children: [
          Container(
            width: size,
            height: size,
            clipBehavior: Clip.antiAlias,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primaryContainer,
            ),
            child: driver.photoUrl == null
                ? initials
                : Image.network(
                    driver.photoUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => initials,
                  ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: badgeColor,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: const Icon(Icons.verified, size: 11, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class RatingChip extends StatelessWidget {
  const RatingChip({super.key, required this.driver});

  final RideDriver driver;

  @override
  Widget build(BuildContext context) {
    final isNew = driver.ratingCount == 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: isNew ? AppColors.surfaceContainer : AppColors.tertiaryFixed,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            isNew ? 'New' : driver.rating.toStringAsFixed(1),
            style: AppText.labelSm.copyWith(color: AppColors.onTertiaryFixed),
          ),
          if (!isNew) ...[
            const SizedBox(width: 2),
            const Icon(Icons.star, size: 12, color: Color(0xFFE67E22)),
          ],
        ],
      ),
    );
  }
}

/// Pickup → (via stops) → drop-off, joined by a vertical line.
class RouteTimeline extends StatelessWidget {
  const RouteTimeline({
    super.key,
    required this.ride,
    this.showAllStops = false,
  });

  final Ride ride;

  /// Detailed view lists every stop instead of a "Via …" summary line.
  final bool showAllStops;

  @override
  Widget build(BuildContext context) {
    final rose = ride.isWomenOnly;
    final lineColor = rose ? AppColors.roseLine : AppColors.secondaryFixedDim;
    final startDot = rose ? AppColors.rose : AppColors.secondary;
    final endDot = rose ? AppColors.rose : AppColors.primaryDeep;
    final via = ride.viaStops;

    final rows = <Widget>[
      _node(ride.from.name, startDot),
      if (showAllStops)
        for (final stop in via) _node(stop.name, lineColor, small: true)
      else
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Icon(
                via.isEmpty ? Icons.navigation_outlined : Icons.alt_route,
                size: 14,
                color: rose ? AppColors.rose : AppColors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  via.isEmpty
                      ? 'Direct route • ${Formatters.km(ride.distanceKm)}'
                      : 'Via ${_viaText(via)}',
                  overflow: TextOverflow.ellipsis,
                  style: AppText.labelSm,
                ),
              ),
            ],
          ),
        ),
      _node(ride.to.name, endDot),
    ];

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: rose
            ? AppColors.surfaceLow.withValues(alpha: 0.6)
            : AppColors.surfaceLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Stack(
        children: [
          PositionedDirectional(
            start: 4,
            top: 8,
            bottom: 8,
            child: Container(width: 2, color: lineColor),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                rows[i],
              ],
            ],
          ),
        ],
      ),
    );
  }

  static String _viaText(List<RideStop> via) {
    final names = via.map((s) => s.name).toList();
    if (names.length <= 2) return names.join(' • ');
    return '${names.take(2).join(' • ')} +${names.length - 2} more';
  }

  Widget _node(String name, Color dot, {bool small = false}) {
    return Row(
      children: [
        SizedBox(
          width: 10,
          child: Center(
            child: Container(
              width: small ? 7 : 10,
              height: small ? 7 : 10,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            name,
            overflow: TextOverflow.ellipsis,
            style: small ? AppText.bodySm : AppText.labelMd,
          ),
        ),
      ],
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.ride,
    required this.accent,
    required this.onBook,
    required this.onDetails,
  });

  final Ride ride;
  final Color accent;
  final VoidCallback onBook;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final rose = ride.isWomenOnly;
    final seats = ride.availableSeats;
    final seatsText = rose && seats == 1
        ? '1 exclusive seat left'
        : seats == 1
        ? '1 seat left'
        : '$seats seats left';

    return Row(
      children: [
        Icon(
          rose ? Icons.lock_outline : Icons.airline_seat_recline_extra,
          size: 18,
          color: rose ? AppColors.rose : AppColors.secondary,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            seatsText,
            overflow: TextOverflow.ellipsis,
            style: AppText.labelMd.copyWith(
              fontWeight: FontWeight.w700,
              color: rose ? AppColors.rose : AppColors.secondary,
            ),
          ),
        ),
        Material(
          color: rose ? AppColors.roseTint : AppColors.surfaceContainer,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onDetails,
            child: SizedBox.square(
              dimension: 40,
              child: Icon(
                Icons.info_outline,
                size: 20,
                semanticLabel: tr('Ride details'),
                color: rose ? AppColors.rose : AppColors.onSurfaceVariant,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 40,
          child: FilledButton(
            onPressed: onBook,
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: AppText.labelMd.copyWith(fontWeight: FontWeight.w700),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(rose ? 'Reserve Seat' : 'Book Seat'),
                const SizedBox(width: 4),
                const Icon(Icons.arrow_forward, size: 16),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
