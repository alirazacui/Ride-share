import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../data/live_ride.dart';

/// The moving parts of the live map: the car, waiting passengers and "me".
/// Positions arrive every 5 seconds; markers glide between them.
class LiveMarkers extends StatefulWidget {
  const LiveMarkers({super.key, required this.ride, this.me});

  final LiveRide ride;
  final LatLng? me;

  @override
  State<LiveMarkers> createState() => _LiveMarkersState();
}

class _LiveMarkersState extends State<LiveMarkers>
    with TickerProviderStateMixin {
  late final _glide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );
  Map<String, LatLng> _from = {};
  Map<String, LatLng> _to = {};
  double _heading = 0;

  @override
  void initState() {
    super.initState();
    _to = _from = _targets();
    _heading = _carHeading() ?? 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void didUpdateWidget(LiveMarkers old) {
    super.didUpdateWidget(old);
    final next = _targets();
    final moved =
        next.length != _to.length ||
        next.entries.any((e) => _to[e.key] != e.value);
    if (!moved) return;
    _from = {for (final e in next.entries) e.key: _at(e.key) ?? e.value};
    _to = next;
    _heading = _carHeading() ?? _heading;
    MediaQuery.disableAnimationsOf(context)
        ? _glide.value = 1
        : _glide.forward(from: 0);
  }

  @override
  void dispose() {
    _glide.dispose();
    _pulse.dispose();
    super.dispose();
  }

  /// My own car follows my phone directly, without the trip to the server.
  LatLng? get _car => widget.ride.isDriver && widget.me != null
      ? widget.me
      : widget.ride.driver.position?.point;

  Map<String, LatLng> _targets() => {
    'car': ?_car,
    if (!widget.ride.onBoard) 'me': ?widget.me,
    if (widget.ride.isDriver)
      for (final p in widget.ride.passengers)
        '${p.person.id}': ?p.person.position?.point,
  };

  double? _carHeading() {
    final sent = widget.ride.driver.position?.heading;
    if (sent != null) return sent * pi / 180;
    final a = _from['car'], b = _car;
    if (a == null || b == null) return null;
    const distance = Distance();
    return distance(a, b) < 8 ? null : distance.bearing(a, b) * pi / 180;
  }

  LatLng? _at(String key) {
    final a = _from[key], b = _to[key];
    if (a == null || b == null) return b;
    final t = Curves.easeInOut.transform(_glide.value);
    return LatLng(
      a.latitude + (b.latitude - a.latitude) * t,
      a.longitude + (b.longitude - a.longitude) * t,
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _glide,
    builder: (context, _) => MarkerLayer(
      markers: [
        for (final p in widget.ride.passengers)
          if (_at('${p.person.id}') case final LatLng at)
            Marker(
              point: at,
              width: 40,
              height: 40,
              child: _Initial(p.person, old: p.person.position!.isOld),
            ),
        if (_at('me') case final LatLng at)
          Marker(
            point: at,
            width: 48,
            height: 48,
            child: _MyDot(pulse: _pulse),
          ),
        if (_at('car') case final LatLng at)
          Marker(
            point: at,
            width: 52,
            height: 52,
            child: _CarMarker(
              heading: _heading,
              old:
                  !(widget.ride.isDriver && widget.me != null) &&
                  (widget.ride.driver.position?.isOld ?? false),
            ),
          ),
      ],
    ),
  );
}

class _CarMarker extends StatelessWidget {
  const _CarMarker({required this.heading, required this.old});

  final double heading;
  final bool old;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'The car',
    child: Opacity(
      opacity: old ? 0.55 : 1,
      child: Container(
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppColors.primaryDeep,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [
            BoxShadow(
              color: Color(0x4D000000),
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Transform.rotate(
          angle: heading,
          child: const Icon(
            Icons.navigation_rounded,
            size: 24,
            color: AppColors.accent,
          ),
        ),
      ),
    ),
  );
}

class _MyDot extends StatelessWidget {
  const _MyDot({required this.pulse});

  final Animation<double> pulse;

  static const _blue = Color(0xFF1D4ED8);

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'You',
    child: Stack(
      alignment: Alignment.center,
      children: [
        FadeTransition(
          opacity: Tween(begin: 0.4, end: 0.0).animate(pulse),
          child: ScaleTransition(
            scale: Tween(begin: 0.35, end: 1.0).animate(pulse),
            child: const DecoratedBox(
              decoration: BoxDecoration(color: _blue, shape: BoxShape.circle),
              child: SizedBox.expand(),
            ),
          ),
        ),
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: _blue,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
          ),
        ),
      ],
    ),
  );
}

class _Initial extends StatelessWidget {
  const _Initial(this.person, {required this.old});

  final LivePerson person;
  final bool old;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${person.name} is waiting',
    child: Opacity(
      opacity: old ? 0.55 : 1,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.warning,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
        ),
        child: ExcludeSemantics(
          child: Text(
            person.name.isEmpty ? '?' : person.name[0].toUpperCase(),
            style: AppText.labelLg.copyWith(color: AppColors.onTertiaryFixed),
          ),
        ),
      ),
    ),
  );
}
