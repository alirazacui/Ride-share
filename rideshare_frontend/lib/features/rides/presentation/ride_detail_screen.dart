import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../ratings/presentation/reviews_screen.dart';
import '../../../core/geo/route_projector.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/text_input_dialog.dart';
import '../../auth/auth_controller.dart';
import '../../bookings/data/bookings_repository.dart';
import '../../bookings/presentation/booking_screen.dart';
import '../../home/widgets/ride_card.dart';
import '../../maps/data/geo_service.dart';
import '../data/ride.dart';
import '../data/ride_detail.dart';
import '../data/rides_repository.dart';
import 'ride_gates.dart';

enum _Picking { pickup, dropoff }

/// A chosen pickup / drop-off: snapped onto the route.
class _Point {
  _Point({
    required this.position,
    required this.km,
    required this.name,
    this.stopId,
  });

  final LatLng position;
  final double km;
  String name;
  final int? stopId;
  bool resolving = false;

  PointChoice get choice => stopId != null
      ? PointChoice.stop(stopId!, name)
      : PointChoice.point(position, name);
}

/// Ride details + booking: the route on a map, pick where you get on and off
/// (anywhere on the route), seats, fare for your part, then request or offer.
class RideDetailScreen extends StatefulWidget {
  const RideDetailScreen({super.key, required this.ride});

  static const routeName = '/ride';

  /// Tests turn this off so no map tiles are downloaded.
  static bool showTiles = true;

  /// The card's ride (shown immediately; details load in the background).
  final Ride ride;

  @override
  State<RideDetailScreen> createState() => _RideDetailScreenState();
}

class _RideDetailScreenState extends State<RideDetailScreen> {
  static const _stopSnapKm = 0.15; // a tap this close to a stop uses the stop

  final _map = MapController();
  final _note = TextEditingController();

  RideDetail? _detail;
  RouteProjector? _projector;
  String? _loadError;

  _Point? _pickup;
  _Point? _dropoff;
  _Picking _picking = _Picking.pickup;

  int _men = 0;
  int _women = 0;

  bool _sending = false;
  String? _error;

  Ride get _ride => _detail?.ride ?? widget.ride;

  @override
  void initState() {
    super.initState();
    final gender = context.read<AuthController>().user?.gender;
    if (_ride.isWomenOnly || (gender == 'FEMALE' && !_ride.isMenOnly)) {
      _women = 1;
    } else {
      _men = 1;
    }
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final detail = await context.read<RidesRepository>().rideDetail(
        widget.ride.id,
      );
      if (!mounted) return;
      final sameRoute = listEquals(detail.path, _detail?.path);
      final projector = RouteProjector(detail.path);
      setState(() {
        _detail = detail;
        if (sameRoute) return; // refreshed: keep the points already chosen
        _projector = projector;
        // Start with the stops matched by the search (or the whole route).
        _pickup = _fromStop(detail.ride.pickupStop ?? widget.ride.from);
        _dropoff = _fromStop(detail.ride.dropoffStop ?? widget.ride.to);
        _picking = _Picking.pickup;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  _Point _fromStop(RideStop stop) {
    final snap = _projector!.snap(stop.position);
    return _Point(
      position: stop.position,
      km: snap.kmAlong,
      name: stop.name,
      stopId: stop.id,
    );
  }

  // -------------------------------------------------------------------
  // Choosing points
  // -------------------------------------------------------------------
  Future<void> _onMapTap(LatLng tap) async {
    final detail = _detail, projector = _projector;
    if (detail == null || projector == null) return;
    final snap = projector.snap(tap);
    if (snap.offRouteKm > detail.maxOffRouteKm) {
      _toast(
        'Tap on the ride\'s route line (within ${(detail.maxOffRouteKm * 1000).round()} m).',
      );
      return;
    }
    // Close to a stop? Use the stop (its name and exact position).
    final nearStop = _ride.stops.where((s) {
      final d =
          const Distance().as(LengthUnit.Meter, s.position, snap.point) / 1000;
      return d <= _stopSnapKm;
    }).firstOrNull;
    final point = nearStop != null
        ? _fromStop(nearStop)
        : (_Point(
            position: snap.point,
            km: snap.kmAlong,
            name: 'Finding place name…',
          )..resolving = true);
    _assign(point);
    if (nearStop == null) {
      final place = await context.read<GeoService>().reverse(snap.point);
      if (!mounted) return;
      setState(() {
        point
          ..name = place.name
          ..resolving = false;
      });
    }
  }

  void _assign(_Point point) {
    setState(() {
      _error = null;
      if (_picking == _Picking.pickup) {
        _pickup = point;
        _picking = _Picking.dropoff; // next tap sets the drop-off
      } else {
        _dropoff = point;
      }
    });
  }

  String? get _pointsProblem {
    final p = _pickup, d = _dropoff;
    if (p == null) return 'Choose where you get on.';
    if (d == null) return 'Choose where you get off.';
    if (d.km - p.km < 0.05) {
      return 'Drop-off must come after pickup — this ride goes '
          '${_ride.stops.first.name} → ${_ride.stops.last.name}.';
    }
    return null;
  }

  int? get _farePerSeat {
    final detail = _detail;
    if (detail == null || _pointsProblem != null) return null;
    // Same scaling as the backend: line length -> stored route length.
    final scale = _projector!.lengthKm > 0
        ? _ride.distanceKm / _projector!.lengthKm
        : 1.0;
    return detail.fareFor(_pickup!.km * scale, _dropoff!.km * scale);
  }

  int get _seats => _men + _women;

  // -------------------------------------------------------------------
  // Booking
  // -------------------------------------------------------------------
  Future<void> _send({int? proposedFare}) async {
    final user = context.read<AuthController>().user;
    if (user == null || !user.canBook) {
      await openBooking(context, _ride); // explains what is missing
      return;
    }
    final problem =
        _pointsProblem ??
        (_pickup!.resolving || _dropoff!.resolving
            ? 'Finding place names, one moment…'
            : null) ??
        (_seats < 1 ? 'Choose at least one seat.' : null);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final booking = await context.read<BookingsRepository>().request(
        tripId: _ride.id,
        pickup: _pickup!.choice,
        dropoff: _dropoff!.choice,
        maleSeats: _men,
        femaleSeats: _women,
        specialRequest: _note.text.trim(),
        proposedFarePerSeat: proposedFare,
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: BookingScreen.routeName),
          builder: (_) => BookingScreen(
            bookingId: booking.id,
            asDriver: false,
            justSent: true,
          ),
        ),
      );
    } on ApiException catch (e) {
      setState(() => _error = e.fieldErrors.values.firstOrNull ?? e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _offerFare() async {
    final listed = _farePerSeat;
    final detail = _detail;
    if (listed == null || detail == null) {
      setState(() => _error = _pointsProblem);
      return;
    }
    final fare = await showFareOfferDialog(
      context,
      title: 'Offer a different fare',
      message:
          'The driver asks ${Formatters.rupees(listed)} per seat for your part of the '
          'route. Offer your price — the driver can accept, decline or counter.',
      min: detail.minFare,
      max: listed,
    );
    if (fare != null) await _send(proposedFare: fare);
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  // -------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: Stack(
        children: [
          SizedBox(height: height * 0.5, child: _mapView()),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            left: 12,
            child: Material(
              color: Colors.white,
              shape: const CircleBorder(),
              elevation: 3,
              child: IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
          DraggableScrollableSheet(
            initialChildSize: 0.55,
            minChildSize: 0.35,
            maxChildSize: 0.95,
            builder: (context, controller) => Container(
              decoration: const BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                boxShadow: [
                  BoxShadow(color: Color(0x29000000), blurRadius: 20),
                ],
              ),
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  controller: controller,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: _sheet(),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _actions(),
    );
  }

  Widget _mapView() {
    final projector = _projector;
    final path = _detail?.path ?? [for (final s in _ride.stops) s.position];
    final p = _pickup, d = _dropoff;
    final segment = projector != null && p != null && d != null && d.km > p.km
        ? projector.slice(p.km, d.km)
        : const <LatLng>[];
    final rose = _ride.isWomenOnly;

    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCameraFit: path.length > 1
            ? CameraFit.coordinates(
                coordinates: path,
                padding: const EdgeInsets.fromLTRB(40, 80, 40, 40),
              )
            : null,
        initialCenter: path.first,
        initialZoom: 13,
        onTap: (_, point) => _onMapTap(point),
      ),
      children: [
        if (RideDetailScreen.showTiles)
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.rideshare.rideshare_frontend',
          ),
        PolylineLayer(
          polylines: [
            Polyline(
              points: path,
              strokeWidth: 6,
              color: (rose ? AppColors.roseLine : AppColors.secondaryFixedDim),
              borderStrokeWidth: 1.5,
              borderColor: Colors.white,
            ),
            if (segment.length >= 2)
              Polyline(
                points: segment,
                strokeWidth: 7,
                color: rose ? AppColors.rose : AppColors.primaryDeep,
              ),
          ],
        ),
        MarkerLayer(
          markers: [
            for (final s in _ride.stops)
              Marker(
                point: s.position,
                width: 14,
                height: 14,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.outline, width: 2),
                  ),
                ),
              ),
            if (p != null) _pin(p.position, const Color(0xFF2E7D32), 'P'),
            if (d != null) _pin(d.position, const Color(0xFFC62828), 'D'),
          ],
        ),
      ],
    );
  }

  Marker _pin(LatLng at, Color color, String label) => Marker(
    point: at,
    width: 36,
    height: 44,
    alignment: Alignment.topCenter,
    child: Stack(
      alignment: Alignment.topCenter,
      children: [
        Icon(
          Icons.location_on,
          size: 40,
          color: color,
          shadows: const [Shadow(color: Colors.black38, blurRadius: 6)],
        ),
        Positioned(
          top: 8,
          child: Text(
            label,
            style: AppText.labelSm.copyWith(color: Colors.white, fontSize: 12),
          ),
        ),
      ],
    ),
  );

  List<Widget> _sheet() {
    final ride = _ride;
    final accent = ride.isWomenOnly ? AppColors.rose : AppColors.primaryDeep;
    final fare = _farePerSeat;
    return [
      Center(
        child: Container(
          width: 40,
          height: 4,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: AppColors.outlineVariant,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
      // Driver + price
      Row(
        children: [
          DriverAvatar(driver: ride.driver, badgeColor: accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(ride.driver.fullName, style: AppText.labelLg),
                    InkWell(
                      onTap: ride.driver.ratingCount == 0
                          ? null
                          : () => ReviewsScreen(
                              userId: ride.driver.id,
                              title: ride.driver.fullName,
                              asDriver: true,
                              rating: ride.driver.rating,
                              count: ride.driver.ratingCount,
                            ).open(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            RatingChip(driver: ride.driver),
                            if (ride.driver.ratingCount > 0) ...[
                              const SizedBox(width: 6),
                              Text(
                                'See reviews',
                                style: AppText.labelSm.copyWith(
                                  color: AppColors.secondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                Text(ride.vehicle.summary, style: AppText.bodySm),
                Text(
                  Formatters.dayTime(ride.departureTime),
                  style: AppText.labelSm.copyWith(color: AppColors.tertiary),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                fare == null ? '—' : Formatters.rupees(fare),
                style: AppText.headlineSm.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Text('per seat', style: AppText.bodySm),
            ],
          ),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          _tag(
            Icons.airline_seat_recline_extra,
            '${ride.availableSeats} seats left',
          ),
          if (ride.isWomenOnly) _tag(Icons.female, 'Women only', rose: true),
          if (ride.isMenOnly) _tag(Icons.male, 'Men only'),
          if (ride.isNegotiable)
            _tag(Icons.handshake_outlined, 'Fare negotiable'),
          _tag(Icons.route, '${Formatters.km(ride.distanceKm)} full route'),
        ],
      ),
      if (_loadError != null) ...[
        const SizedBox(height: 12),
        ErrorBanner(_loadError!, actionLabel: 'Retry', onAction: _load),
      ],
      const SizedBox(height: 16),
      const Text('Your trip', style: AppText.labelLg),
      const SizedBox(height: 4),
      Text(
        _detail == null ? 'Loading the route…' : 'Tap the route on the map, or a stop below, to set where you get on and off.',
        style: AppText.bodySm,
      ),
      const SizedBox(height: 8),
      _pointRow(_Picking.pickup, _pickup, const Color(0xFF2E7D32), 'Pickup'),
      const SizedBox(height: 6),
      _pointRow(
        _Picking.dropoff,
        _dropoff,
        const Color(0xFFC62828),
        'Drop-off',
      ),
      if (_pointsProblem != null &&
          _detail != null &&
          _pickup != null &&
          _dropoff != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            _pointsProblem!,
            style: AppText.bodySm.copyWith(color: AppColors.error),
          ),
        ),
      const SizedBox(height: 10),
      SizedBox(
        height: 36,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: ride.stops.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final stop = ride.stops[i];
            return ActionChip(
              avatar: const Icon(Icons.place_outlined, size: 16),
              label: Text(stop.name),
              onPressed: _projector == null
                  ? null
                  : () => _assign(_fromStop(stop)),
            );
          },
        ),
      ),
      const SizedBox(height: 18),
      const Text('Seats', style: AppText.labelLg),
      const SizedBox(height: 8),
      if (!ride.isMenOnly)
        _seatStepper(
          'Women',
          Icons.woman_outlined,
          _women,
          (v) => setState(() => _women = v),
        ),
      if (!ride.isWomenOnly && !ride.isMenOnly) const SizedBox(height: 6),
      if (!ride.isWomenOnly)
        _seatStepper(
          'Men',
          Icons.man_outlined,
          _men,
          (v) => setState(() => _men = v),
        ),
      const SizedBox(height: 18),
      _fareSummary(fare),
      const SizedBox(height: 16),
      TextField(
        controller: _note,
        maxLength: 200,
        maxLines: 2,
        minLines: 1,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Message for the driver (optional)',
          hintText: 'e.g. I\'ll wait at the bus stop',
        ),
      ),
      if (ride.notes.isNotEmpty) ...[
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surfaceLow,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.sticky_note_2_outlined,
                size: 18,
                color: AppColors.secondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Driver\'s note: ${ride.notes}',
                  style: AppText.bodySm,
                ),
              ),
            ],
          ),
        ),
      ],
    ];
  }

  Widget _tag(IconData icon, String label, {bool rose = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: rose ? AppColors.roseTint : AppColors.surfaceContainer,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 14,
          color: rose ? AppColors.rose : AppColors.onSurfaceVariant,
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: AppText.labelSm.copyWith(color: rose ? AppColors.rose : null),
        ),
      ],
    ),
  );

  Widget _pointRow(_Picking which, _Point? point, Color color, String label) {
    final active = _picking == which;
    return Material(
      color: active
          ? AppColors.secondaryContainer.withValues(alpha: 0.35)
          : Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _picking = which),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? AppColors.secondary : AppColors.outlineVariant,
              width: active ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label.toUpperCase(), style: AppText.fieldLabel),
                    Text(
                      point?.name ?? 'Tap the route to choose',
                      overflow: TextOverflow.ellipsis,
                      style: AppText.labelLg.copyWith(
                        color: point == null || point.resolving
                            ? AppColors.outline
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                active ? 'Tap map' : 'Change',
                style: AppText.labelSm.copyWith(color: AppColors.secondary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _seatStepper(
    String label,
    IconData icon,
    int value,
    ValueChanged<int> onChanged,
  ) {
    final max = _ride.availableSeats;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.primaryDeep),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: AppText.labelLg)),
          IconButton(
            tooltip: 'Fewer $label',
            onPressed: value > 0 ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove_circle_outline),
          ),
          SizedBox(
            width: 28,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: AppText.headlineSm,
            ),
          ),
          IconButton(
            tooltip: 'More $label',
            onPressed: _seats < max ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
    );
  }

  Widget _fareSummary(int? fare) {
    final p = _pickup, d = _dropoff;
    final scale = (_projector?.lengthKm ?? 0) > 0
        ? _ride.distanceKm / _projector!.lengthKm
        : 1.0;
    final km = p != null && d != null ? (d.km - p.km) * scale : null;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          _fareRow(
            'Your part of the route',
            km == null || km <= 0
                ? '—'
                : '${Formatters.km(km)} of ${Formatters.km(_ride.distanceKm)}',
          ),
          _fareRow(
            'Fare per seat',
            fare == null ? '—' : Formatters.rupees(fare),
          ),
          _fareRow('Seats', '$_seats'),
          const Divider(height: 18),
          _fareRow(
            'Total',
            fare == null ? '—' : Formatters.rupees(fare * _seats),
            bold: true,
          ),
          const SizedBox(height: 4),
          Text(
            'You pay the driver after the ride (cash or bank transfer).',
            style: AppText.bodySm.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _fareRow(String label, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: bold ? AppText.labelLg : AppText.bodySm),
        ),
        Text(
          value,
          style: (bold ? AppText.headlineSm : AppText.labelMd).copyWith(
            color: bold ? AppColors.primaryDeep : null,
          ),
        ),
      ],
    ),
  );

  Widget _actions() {
    final detail = _detail;
    final fare = _farePerSeat;
    final accent = _ride.isWomenOnly ? AppColors.rose : AppColors.primaryDeep;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 12,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              ErrorBanner(_error!),
              const SizedBox(height: 8),
            ],
            if (detail?.myBookingId != null)
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => BookingScreen(
                      bookingId: detail.myBookingId!,
                      asDriver: false,
                    ),
                  ),
                ),
                icon: const Icon(Icons.receipt_long_outlined),
                label: Text(
                  detail!.myBookingStatus == 'ACCEPTED'
                      ? 'You\'re booked on this ride — view'
                      : 'You requested this ride — view',
                ),
              )
            else ...[
              FilledButton(
                onPressed: _sending || detail == null ? null : () => _send(),
                style: FilledButton.styleFrom(backgroundColor: accent),
                child: _sending
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        fare == null
                            ? 'Request booking'
                            : 'Request booking • ${Formatters.rupees(fare * _seats)}',
                      ),
              ),
              if (_ride.isNegotiable) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _sending || detail == null ? null : _offerFare,
                  icon: const Icon(Icons.handshake_outlined),
                  label: const Text('Offer a different fare'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Asks for a fare per seat between [min] and [max]. Returns null if cancelled.
Future<int?> showFareOfferDialog(
  BuildContext context, {
  required String title,
  required String message,
  required int min,
  required int max,
}) async {
  final text = await showTextInputDialog(
    context,
    title: title,
    message: message,
    confirmLabel: 'Send offer',
    label: 'Fare per seat',
    prefixText: 'Rs. ',
    helper: 'Between ${Formatters.rupees(min)} and ${Formatters.rupees(max)}',
    numeric: true,
    allowEmpty: false,
    validator: (value) {
      final fare = int.tryParse(value);
      return fare == null || fare < min || fare > max
          ? 'Enter between ${Formatters.rupees(min)} and ${Formatters.rupees(max)}'
          : null;
    },
  );
  return text == null ? null : int.parse(text);
}
