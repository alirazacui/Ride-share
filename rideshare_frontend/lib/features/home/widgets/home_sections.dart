import 'dart:ui';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../auth/data/app_user.dart';
import '../../notifications/presentation/notifications_screen.dart';
import '../../rides/data/ride.dart';

/// Frosted top bar: logo + name, SOS and the user's avatar.
class HomeHeader extends StatelessWidget implements PreferredSizeWidget {
  const HomeHeader({super.key, required this.user, required this.onAvatarTap});

  final AppUser? user;
  final VoidCallback onAvatarTap;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  void _showSos(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: AppColors.errorContainer,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.emergency_outlined,
                  size: 32,
                  color: AppColors.onErrorContainer,
                ),
              ),
              const SizedBox(height: 16),
              const Text('Emergency help', style: AppText.headlineSm),
              const SizedBox(height: 8),
              Text(
                'During a live ride, SOS will alert your emergency contact and '
                'our team with your location.\n\nIn an emergency right now, call '
                '15 (Police) or 1122 (Rescue).',
                textAlign: TextAlign.center,
                style: AppText.bodyMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photo = user?.profilePhoto;
    final initial = (user?.firstName.isNotEmpty ?? false)
        ? user!.firstName[0].toUpperCase()
        : '?';
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface.withValues(alpha: 0.85),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A000000),
                blurRadius: 8,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 64,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Image.asset('assets/logo_icon.png', height: 30),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Ride Share',
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.headlineSm.copyWith(
                                    color: AppColors.primaryDeep,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.secondaryFixed,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  'PK',
                                  style: AppText.labelSm.copyWith(
                                    color: const Color(0xFF002019),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Text(
                            'Shared Commute • Explore',
                            overflow: TextOverflow.ellipsis,
                            style: AppText.labelSm,
                          ),
                        ],
                      ),
                    ),
                    Material(
                      color: AppColors.errorContainer,
                      borderRadius: BorderRadius.circular(99),
                      elevation: 2,
                      shadowColor: const Color(0x4DBA1A1A),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: () => _showSos(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.emergency_outlined,
                                size: 18,
                                color: AppColors.onErrorContainer,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'SOS',
                                style: AppText.labelSm.copyWith(
                                  color: AppColors.onErrorContainer,
                                  letterSpacing: 1,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const NotificationBell(),
                    Semantics(
                      button: true,
                      label: 'Your profile',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onAvatarTap,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: CircleAvatar(
                            radius: 17,
                            backgroundColor: AppColors.primaryContainer,
                            foregroundImage: photo == null
                                ? null
                                : NetworkImage(photo),
                            child: Text(
                              initial,
                              style: AppText.labelLg.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Section title row above the ride list.
class RidesSectionHeader extends StatelessWidget {
  const RidesSectionHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.count,
    this.onClear,
  });

  final String title;
  final String subtitle;
  final int? count;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: AppColors.secondaryContainer,
            borderRadius: BorderRadius.circular(6),
          ),
          child: const Icon(
            Icons.hub_outlined,
            size: 16,
            color: Color(0xFF00705C),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppText.headlineSm.copyWith(height: 1.2)),
              Text(
                subtitle,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodySm,
              ),
            ],
          ),
        ),
        if (onClear != null)
          TextButton(
            onPressed: onClear,
            child: Text(
              'Clear',
              style: AppText.labelSm.copyWith(color: AppColors.secondary),
            ),
          )
        else if (count != null)
          Text(
            '$count ride${count == 1 ? '' : 's'}',
            style: AppText.labelSm.copyWith(color: AppColors.secondary),
          ),
      ],
    );
  }
}

/// Small map with the pickup points of upcoming rides.
class MapPreviewCard extends StatelessWidget {
  const MapPreviewCard({super.key, required this.rides});

  final List<Ride> rides;

  /// Tests turn this off so no map tiles are downloaded.
  static bool showTiles = true;

  @override
  Widget build(BuildContext context) {
    if (rides.isEmpty) return const SizedBox.shrink();
    // Show the area around the first ride (rides in other cities are left out).
    final origin = rides.first.stops.first.position;
    const distance = Distance();
    final nearby = rides
        .where(
          (r) =>
              distance.as(
                LengthUnit.Kilometer,
                origin,
                r.stops.first.position,
              ) <
              40,
        )
        .toList();
    final points = [for (final r in nearby) r.from.position];

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Icon(
                  Icons.map_outlined,
                  size: 20,
                  color: AppColors.secondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Rides on the map', style: AppText.labelLg),
                      Text(
                        'Pickup points of upcoming rides near ${nearby.first.from.name}',
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodySm,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 144,
            child: Stack(
              children: [
                FlutterMap(
                  options: MapOptions(
                    initialCameraFit: points.length > 1
                        ? CameraFit.coordinates(
                            coordinates: points,
                            padding: const EdgeInsets.all(28),
                            maxZoom: 14,
                          )
                        : null,
                    initialCenter: points.first,
                    initialZoom: 13,
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.none,
                    ),
                  ),
                  children: [
                    if (showTiles)
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName:
                            'com.rideshare.rideshare_frontend',
                      ),
                    MarkerLayer(
                      markers: [
                        for (final r in nearby)
                          Marker(
                            point: r.from.position,
                            width: 26,
                            height: 26,
                            child: Container(
                              decoration: BoxDecoration(
                                color: r.isWomenOnly
                                    ? AppColors.rose
                                    : AppColors.secondary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x33000000),
                                    blurRadius: 4,
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.directions_car,
                                size: 13,
                                color: Colors.white,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.center,
                          colors: [Color(0x80000000), Color(0x00000000)],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  bottom: 12,
                  right: 12,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppColors.secondary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${nearby.length} ride${nearby.length == 1 ? '' : 's'} '
                              'starting in this area',
                              overflow: TextOverflow.ellipsis,
                              style: AppText.labelSm.copyWith(
                                color: AppColors.primaryDeep,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Positioned(
                  right: 6,
                  bottom: 2,
                  child: Text(
                    '© OpenStreetMap',
                    style: TextStyle(fontSize: 9, color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Safe Commute Promise" card.
class SafetyPromiseCard extends StatelessWidget {
  const SafetyPromiseCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: const LinearGradient(
          colors: [AppColors.surfaceHigh, AppColors.surfaceContainer],
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: AppColors.secondary,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.health_and_safety_outlined,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ride Share Safe Commute Promise',
                  style: AppText.labelLg.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    text:
                        "Every driver's CNIC, driving license and vehicle papers are "
                        'checked by our team before they can offer a ride. Choose '
                        'women-only rides and ',
                    children: [
                      TextSpan(
                        text: 'share petrol costs',
                        style: AppText.bodySm.copyWith(
                          color: AppColors.primaryDeep,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const TextSpan(text: ' with people on your route.'),
                    ],
                  ),
                  style: AppText.bodySm.copyWith(height: 1.5),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    for (final (icon, label) in const [
                      (Icons.verified_outlined, 'CNIC checked'),
                      (Icons.female, 'Women-only rides'),
                    ])
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 16, color: AppColors.primaryDeep),
                          const SizedBox(width: 4),
                          Text(
                            label,
                            style: AppText.labelSm.copyWith(
                              color: AppColors.primaryDeep,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Floating "Driving alone to work? — Offer Ride" bar.
class OfferRideBar extends StatelessWidget {
  const OfferRideBar({super.key, required this.onOffer});

  final VoidCallback onOffer;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.primaryContainer.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(99),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              const SizedBox(width: 4),
              Container(
                width: 32,
                height: 32,
                decoration: const BoxDecoration(
                  color: AppColors.secondaryFixed,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.directions_car,
                  size: 18,
                  color: Color(0xFF002019),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Driving alone to work?',
                      overflow: TextOverflow.ellipsis,
                      style: AppText.labelSm.copyWith(color: Colors.white),
                    ),
                    Text(
                      'Cover your monthly petrol expense',
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodySm.copyWith(
                        color: AppColors.secondaryFixed,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: onOffer,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.secondary,
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: const StadiumBorder(),
                  textStyle: AppText.labelSm,
                ),
                icon: const Icon(Icons.add_location_alt_outlined, size: 16),
                label: const Text('Offer Ride'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown when no rides match (or the database is empty).
class NoRidesCard extends StatelessWidget {
  const NoRidesCard({
    super.key,
    required this.searching,
    required this.onOffer,
  });

  final bool searching;
  final VoidCallback onOffer;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.surfaceContainer),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.directions_car_outlined,
            size: 44,
            color: AppColors.outline,
          ),
          const SizedBox(height: 12),
          Text(
            searching ? 'No rides match this search' : 'No upcoming rides yet',
            style: AppText.labelLg,
          ),
          const SizedBox(height: 6),
          Text(
            searching
                ? 'Try a nearby landmark, another day, or fewer filters.'
                : 'Be the first to share your daily route.',
            textAlign: TextAlign.center,
            style: AppText.bodySm,
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onOffer,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
            icon: const Icon(Icons.add_location_alt_outlined, size: 18),
            label: const Text('Offer a ride'),
          ),
        ],
      ),
    );
  }
}

class LoadErrorCard extends StatelessWidget {
  const LoadErrorCard({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.errorSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          const Icon(Icons.wifi_off_rounded, color: AppColors.error, size: 32),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppText.bodyMd.copyWith(color: AppColors.error),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}

/// Grey placeholder cards while rides load.
class RideCardSkeleton extends StatelessWidget {
  const RideCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.surfaceContainer,
        borderRadius: BorderRadius.circular(6),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bar(120, 16),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: AppColors.surfaceContainer,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bar(140, 14),
                    const SizedBox(height: 8),
                    bar(100, 12),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          bar(double.infinity, 64),
        ],
      ),
    );
  }
}
