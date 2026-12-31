import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/widgets/brand_bar.dart';
import '../../../core/widgets/osm_tiles.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/directions.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/phone_call.dart';
import '../../../core/widgets/error_banner.dart';
import '../../maps/data/geo_service.dart';
import '../../safety/presentation/sos_button.dart';
import '../data/live_ride.dart';
import '../live_tracker.dart';
import '../../chat/presentation/chat_screen.dart';
import 'family_link_sheet.dart';
import 'live_map.dart';

/// Full-screen live map for the driver and for passengers with a seat.
class LiveRideScreen extends StatefulWidget {
  const LiveRideScreen({super.key, required this.tripId});

  static const routeName = '/live-ride';

  /// Tests turn this off so no map tiles are downloaded.
  static bool showTiles = true;

  static Future<void> open(BuildContext context, int tripId) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: routeName),
          builder: (_) => LiveRideScreen(tripId: tripId),
        ),
      );

  final int tripId;

  @override
  State<LiveRideScreen> createState() => _LiveRideScreenState();
}

class _LiveRideScreenState extends State<LiveRideScreen> {
  final _map = MapController();
  late final LiveTracker _tracker = context.read<LiveTracker>();
  bool _mapReady = false;
  bool _following = true;

  // Road from this user to their target.
  List<LatLng> _road = const [];
  LatLng? _roadFrom;
  LatLng? _roadTo;
  DateTime _roadAt = DateTime.fromMillisecondsSinceEpoch(0);

  static const _distance = Distance();

  /// Three buttons share the row on a small phone.
  static const _tight = ButtonStyle(
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
  );

  @override
  void initState() {
    super.initState();
    _tracker
      ..watched = true
      ..addListener(_onTracker);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _tracker.follow(widget.tripId),
    );
  }

  @override
  void dispose() {
    _tracker
      ..watched = false
      ..removeListener(_onTracker);
    _map.dispose();
    super.dispose();
  }

  void _onTracker() {
    if (!mounted) return;
    setState(() {});
    _updateRoad();
    if (_following) _fit(now: false);
  }

  /// Where this user's own journey continues from.
  LatLng? _origin(LiveRide ride) => ride.isDriver || !ride.onBoard
      ? _tracker.me
      : _tracker.me ?? ride.driver.position?.point;

  /// Ask for a road only when it is needed: a new target, or 300 m further on.
  Future<void> _updateRoad() async {
    final ride = _tracker.ride;
    if (ride == null || _tracker.ended) return;
    final from = _origin(ride), to = ride.target.point;
    if (from == null) return;
    final sameTarget = _roadTo == to;
    if (sameTarget &&
        (_distance(from, _roadFrom!) < 300 ||
            DateTime.now().difference(_roadAt).inSeconds < 20)) {
      return;
    }
    _roadFrom = from;
    _roadTo = to;
    _roadAt = DateTime.now();
    if (!sameTarget) _road = const [];
    final road = await context.read<GeoService>().route([from, to]);
    if (mounted && _roadTo == to && road != null) {
      setState(() => _road = road.points);
    }
  }

  /// Keep the car (or me) and the next place in view. The map stays still while
  /// they are comfortably visible: moving it on every position would cancel the
  /// map pictures before they arrive.
  void _fit({bool now = true}) {
    final ride = _tracker.ride;
    if (!_mapReady || ride == null) return;
    final points = [
      ?_tracker.me,
      ?ride.driver.position?.point,
      ride.target.point,
    ];
    if (points.length < 2) points.addAll(_tracker.route?.line ?? const []);
    final fit = CameraFit.coordinates(
      coordinates: points,
      maxZoom: 16.5,
      padding: const EdgeInsets.fromLTRB(64, 80, 64, 64),
    );
    if (!now) {
      final camera = _map.camera;
      final view = (Offset.zero & camera.nonRotatedSize).deflate(32);
      final visible = points.every(
        (p) => view.contains(camera.latLngToScreenOffset(p)),
      );
      if (visible && fit.fit(camera).zoom - camera.zoom < 1) return;
    }
    _map.fitCamera(fit);
  }

  @override
  Widget build(BuildContext context) {
    final mine = _tracker.tripId == widget.tripId;
    final ride = mine ? _tracker.ride : null;
    final route = mine ? _tracker.route : null;
    return Scaffold(
      appBar: BrandBar(
        title: 'Live map',
        actions: const [
          Padding(padding: EdgeInsets.only(right: 12), child: SosButton()),
        ],
      ),
      body: mine && _tracker.ended
          ? _message(
              'This ride is not live any more',
              'It has ended, or your booking was closed. Nobody can see your '
                  'location now.',
            )
          : ride == null || route == null
          ? mine && _tracker.error != null
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: ErrorBanner(
                      _tracker.error!,
                      actionLabel: 'Retry',
                      onAction: _tracker.refresh,
                    ),
                  )
                : const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(child: _mapView(ride, route)),
                _panel(ride),
              ],
            ),
    );
  }

  Widget _message(String title, String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, textAlign: TextAlign.center, style: AppText.headlineSm),
          const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center, style: AppText.bodyMd),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close map'),
          ),
        ],
      ),
    ),
  );

  Widget _mapView(LiveRide ride, LiveRoute route) => Stack(
    children: [
      FlutterMap(
        mapController: _map,
        options: MapOptions(
          initialCameraFit: CameraFit.coordinates(
            coordinates: route.line,
            padding: const EdgeInsets.all(48),
          ),
          onMapReady: () {
            // The map still applies its first view after this call.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              _mapReady = true;
              _fit();
            });
          },
          onPositionChanged: (_, byHand) {
            if (byHand && _following) setState(() => _following = false);
          },
        ),
        children: [
          if (LiveRideScreen.showTiles) const OsmTiles(),
          PolylineLayer(
            polylines: [
              Polyline(
                points: route.line,
                strokeWidth: 6,
                color: AppColors.secondaryFixedDim,
                borderStrokeWidth: 1.5,
                borderColor: Colors.white,
              ),
              if (_road.length >= 2)
                Polyline(
                  points: _road,
                  strokeWidth: 6,
                  color: const Color(0xFF1D4ED8),
                  borderStrokeWidth: 1.5,
                  borderColor: Colors.white,
                ),
            ],
          ),
          MarkerLayer(
            markers: [
              for (final (name, point) in route.stops)
                Marker(
                  point: point,
                  width: 14,
                  height: 14,
                  child: Semantics(
                    label: name,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.outline, width: 2),
                      ),
                    ),
                  ),
                ),
              Marker(
                point: ride.target.point,
                width: 44,
                height: 44,
                alignment: Alignment.topCenter,
                child: Icon(
                  Icons.location_on,
                  size: 44,
                  semanticLabel: ride.target.name,
                  color: ride.target.kind == 'pickup'
                      ? const Color(0xFF2E7D32)
                      : AppColors.error,
                ),
              ),
            ],
          ),
          LiveMarkers(ride: ride, me: _tracker.me),
          SimpleAttributionLayer(
            builder: (_) =>
                const Text('© OpenStreetMap', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
      if (!_following)
        Positioned(
          right: 12,
          top: 12,
          child: FloatingActionButton.small(
            tooltip: tr('Follow the ride'),
            backgroundColor: Colors.white,
            foregroundColor: AppColors.primaryDeep,
            onPressed: () {
              setState(() => _following = true);
              _fit();
            },
            child: const Icon(Icons.my_location),
          ),
        ),
    ],
  );

  /// The one sentence the user needs now.
  (String, String) _headline(LiveRide ride) {
    final place = ride.target.name;
    final eta = ride.etaMinutes, km = ride.distanceKm;
    final away = eta == null || km == null
        ? null
        : eta == 0
        ? 'Arrived'
        : '${Formatters.km(km)}, about ${Formatters.duration(eta)}';
    if (ride.isDriver) {
      final waiting = ride.passengers.where((p) => !p.onBoard).toList();
      final next = waiting
          .where((p) => p.pickup.point == ride.target.point)
          .map((p) => p.person.firstName)
          .join(', ');
      return (
        switch (ride.target.kind) {
          'pickup' => 'Pick up $next',
          'dropoff' => 'Drop off at $place',
          _ => 'Drive to $place',
        },
        [if (ride.target.kind == 'pickup') place, ?away].join(' • '),
      );
    }
    final driver = ride.driver.firstName;
    if (ride.onBoard) {
      return (
        eta == 0 ? 'You have arrived' : 'On the way to $place',
        away ?? 'Waiting for the location of the car',
      );
    }
    if (away == null) {
      return ('Waiting for $driver', '$driver is not sharing a location yet');
    }
    return (
      eta == 0
          ? '$driver is here'
          : '$driver is ${Formatters.duration(eta!)} away',
      eta == 0
          ? 'Look for the car at $place'
          : '${Formatters.km(km!)} from $place',
    );
  }

  Widget _panel(LiveRide ride) {
    final (title, text) = _headline(ride);
    final old = ride.driver.position;
    // The passenger calls the driver; the driver calls whoever is next.
    final phone = ride.isDriver
        ? ride.passengers
              .where((p) => !p.onBoard && p.pickup.point == ride.target.point)
              .firstOrNull
              ?.person
        : ride.driver;
    // The passenger's list holds only their own seat.
    final chatWith = ride.isDriver
        ? ride.passengers
              .where((p) => !p.onBoard && p.pickup.point == ride.target.point)
              .firstOrNull
        : ride.passengers.firstOrNull;
    final waiting =
        ride.isDriver && ride.target.kind == 'pickup' ||
        !ride.isDriver && !ride.onBoard;
    return Material(
      color: Colors.white,
      elevation: 12,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                layoutBuilder: (current, previous) => Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [...previous, ?current],
                ),
                child: Text(
                  title,
                  key: ValueKey(title),
                  style: AppText.headlineLgMobile,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                text,
                style: AppText.bodyMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
              if (!ride.isDriver && old != null && old.isOld)
                Text(
                  'Last seen ${old.secondsAgo ~/ 60} min ago',
                  style: AppText.bodyMd.copyWith(color: AppColors.error),
                ),
              if (_tracker.error != null) ...[
                const SizedBox(height: 10),
                ErrorBanner(_tracker.error!),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  if (waiting) ...[
                    Expanded(
                      child: FilledButton(
                        style: _tight,
                        // The code lives on the screen this map was opened from.
                        onPressed: () => Navigator.pop(context),
                        child: Text(
                          ride.isDriver ? 'Enter code' : 'Pickup code',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (ride.isDriver || !ride.onBoard)
                    Expanded(
                      child: OutlinedButton(
                        style: _tight,
                        onPressed: () =>
                            openDirections(context, ride.target.point),
                        child: const Text('Directions'),
                      ),
                    ),
                  if (chatWith != null) ...[
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip:
                          'Chat with '
                          '${(ride.isDriver ? chatWith.person : ride.driver).firstName}',
                      constraints: const BoxConstraints.tightFor(
                        width: 54,
                        height: 54,
                      ),
                      onPressed: () => ChatScreen(
                        bookingId: chatWith.bookingId,
                        asDriver: ride.isDriver,
                        name: (ride.isDriver ? chatWith.person : ride.driver)
                            .name,
                      ).open(context),
                      icon: const Icon(Icons.chat_bubble_outline),
                    ),
                  ],
                  if (phone?.phone != null) ...[
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: tr('Call ${phone!.firstName}'),
                      constraints: const BoxConstraints.tightFor(
                        width: 54,
                        height: 54,
                      ),
                      onPressed: () => callNumber(context, phone.phone!),
                      icon: const Icon(Icons.call),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              const _SharingSwitch(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Share with family', style: AppText.labelLg),
                subtitle: const Text(
                  'A link to follow this ride in the browser',
                  style: AppText.bodySm,
                ),
                trailing: const Icon(
                  Icons.ios_share,
                  color: AppColors.primaryDeep,
                ),
                onTap: () =>
                    showFamilyLink(context, _tracker.repository, widget.tripId),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SharingSwitch extends StatelessWidget {
  const _SharingSwitch();

  @override
  Widget build(BuildContext context) {
    final tracker = context.watch<LiveTracker>();
    final driver = tracker.ride?.isDriver ?? false;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: tracker.isSharing,
      onChanged: (on) => on ? tracker.share() : tracker.stopSharing(),
      title: const Text('Share my location', style: AppText.labelLg),
      subtitle: Text(
        tracker.isSharing
            ? 'Your ${driver ? 'passengers' : 'driver'} and our team can see '
                  'you until the ride ends'
            : tracker.locationOff
            ? 'Turn on GPS and allow location for Ride Share, then try again'
            : 'Off. ${driver ? 'Your passengers' : 'Your driver'} cannot see you',
        style: AppText.bodySm,
      ),
    );
  }
}
