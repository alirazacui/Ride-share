import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Where a tapped point lands on a route line.
class RouteSnap {
  const RouteSnap({
    required this.point,
    required this.kmAlong,
    required this.offRouteKm,
  });

  /// The point moved onto the line.
  final LatLng point;

  /// Distance along the line from its start (km).
  final double kmAlong;

  /// How far the tap was from the line (km).
  final double offRouteKm;
}

/// Snaps points onto a route line — same maths as the backend
/// (common/geo.py: project_on_path), so the app's fare preview matches.
class RouteProjector {
  RouteProjector(this.path)
    : assert(path.isNotEmpty),
      _cumulative = _cumulativeKm(path);

  final List<LatLng> path;
  final List<double> _cumulative;
  static const _distance = Distance();

  double get lengthKm => _cumulative.last;

  static List<double> _cumulativeKm(List<LatLng> path) {
    final result = <double>[0];
    for (var i = 1; i < path.length; i++) {
      result.add(
        result.last +
            _distance.as(LengthUnit.Meter, path[i - 1], path[i]) / 1000,
      );
    }
    return result;
  }

  RouteSnap snap(LatLng p) {
    if (path.length == 1) {
      return RouteSnap(
        point: path.first,
        kmAlong: 0,
        offRouteKm: _distance.as(LengthUnit.Meter, p, path.first) / 1000,
      );
    }
    final kmLat = 110.574;
    final kmLng = 111.320 * math.cos(p.latitude * math.pi / 180);
    (double, double) xy(LatLng q) => (
      (q.longitude - p.longitude) * kmLng,
      (q.latitude - p.latitude) * kmLat,
    );

    RouteSnap? best;
    for (var i = 0; i < path.length - 1; i++) {
      final a = path[i], b = path[i + 1];
      final (ax, ay) = xy(a);
      final (bx, by) = xy(b);
      final dx = bx - ax, dy = by - ay;
      final lengthSq = dx * dx + dy * dy;
      final t = lengthSq == 0
          ? 0.0
          : (-(ax * dx + ay * dy) / lengthSq).clamp(0.0, 1.0);
      final px = ax + t * dx, py = ay + t * dy;
      final off = math.sqrt(px * px + py * py);
      if (best == null || off < best.offRouteKm) {
        best = RouteSnap(
          point: LatLng(
            a.latitude + t * (b.latitude - a.latitude),
            a.longitude + t * (b.longitude - a.longitude),
          ),
          kmAlong: _cumulative[i] + t * (_cumulative[i + 1] - _cumulative[i]),
          offRouteKm: off,
        );
      }
    }
    return best!;
  }

  /// The part of the line between two distances (to highlight the ride segment).
  List<LatLng> slice(double fromKm, double toKm) {
    final points = <LatLng>[];
    LatLng at(int i, double km) {
      final span = _cumulative[i + 1] - _cumulative[i];
      final t = span == 0 ? 0.0 : (km - _cumulative[i]) / span;
      final a = path[i], b = path[i + 1];
      return LatLng(
        a.latitude + t * (b.latitude - a.latitude),
        a.longitude + t * (b.longitude - a.longitude),
      );
    }

    for (var i = 0; i < path.length - 1; i++) {
      final start = _cumulative[i], end = _cumulative[i + 1];
      if (end < fromKm || start > toKm) continue;
      if (points.isEmpty) points.add(at(i, math.max(fromKm, start)));
      points.add(end <= toKm ? path[i + 1] : at(i, toKm));
    }
    return points;
  }
}
