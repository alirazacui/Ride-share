import 'dart:math';

import 'package:latlong2/latlong.dart';

import 'ride.dart';

/// A ride as returned by GET /rides/browse/{id}/ — adds the road line,
/// the fare rounding rules and the viewer's own booking (if any).
class RideDetail {
  const RideDetail({
    required this.ride,
    required this.geometry,
    required this.minFare,
    required this.rounding,
    required this.maxOffRouteKm,
    this.myBookingId,
    this.myBookingStatus,
  });

  final Ride ride;

  /// Road line; falls back to straight lines between stops.
  final List<LatLng> geometry;
  final int minFare;
  final int rounding;
  final double maxOffRouteKm;
  final int? myBookingId;
  final String? myBookingStatus;

  List<LatLng> get path => geometry.length >= 2
      ? geometry
      : [for (final s in ride.stops) s.position];

  /// Per-seat fare for a part of the route — same rule as the backend:
  /// share of the distance, rounded, never below the minimum.
  int fareFor(double fromKm, double toKm) {
    final total = ride.distanceKm;
    final full = ride.farePerSeat;
    final segment = toKm - fromKm;
    if (total <= 0 || segment >= total) return full;
    final rounded = ((full * segment / total) / rounding).round() * rounding;
    // Not clamp(): it throws if the ride's own fare is below the minimum.
    return min(full, max(minFare, rounded));
  }

  factory RideDetail.fromJson(Map<String, dynamic> json) {
    final route = json['route'] as Map<String, dynamic>;
    final rules = json['fare_rules'] as Map<String, dynamic>? ?? const {};
    final mine = json['my_booking'] as Map<String, dynamic>?;
    return RideDetail(
      ride: Ride.fromJson(json),
      geometry: [
        for (final p in route['geometry'] as List? ?? const [])
          LatLng(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()),
      ],
      minFare: (rules['min_fare'] as num?)?.toInt() ?? 30,
      rounding: (rules['rounding'] as num?)?.toInt() ?? 5,
      maxOffRouteKm: (rules['max_off_route_km'] as num?)?.toDouble() ?? 0.5,
      myBookingId: mine?['id'] as int?,
      myBookingStatus: mine?['status'] as String?,
    );
  }
}
