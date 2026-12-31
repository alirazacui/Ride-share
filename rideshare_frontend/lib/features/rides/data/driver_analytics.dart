import 'package:latlong2/latlong.dart';

/// What a driver did so far (GET /rides/mine/analytics/).
class DriverAnalytics {
  const DriverAnalytics({
    required this.rides,
    required this.cancelled,
    required this.passengers,
    required this.km,
    required this.earned,
    required this.perRide,
    required this.seatsFilledPercent,
    required this.co2SavedKg,
    required this.weekdays,
    required this.routes,
  });

  final int rides;
  final int cancelled;
  final int passengers;
  final int km;
  final int earned;
  final int perRide;
  final int seatsFilledPercent;
  final int co2SavedKg;

  /// Finished rides per weekday, Monday first.
  final List<int> weekdays;

  /// Most driven first.
  final List<DrivenRoute> routes;

  factory DriverAnalytics.fromJson(Map<String, dynamic> json) =>
      DriverAnalytics(
        rides: json['rides'] as int,
        cancelled: json['cancelled'] as int,
        passengers: json['passengers'] as int,
        km: json['km'] as int,
        earned: json['earned'] as int,
        perRide: json['per_ride'] as int,
        seatsFilledPercent: json['seats_filled_percent'] as int,
        co2SavedKg: json['co2_saved_kg'] as int,
        weekdays: (json['weekdays'] as List).cast<int>(),
        routes: [
          for (final r in json['routes'] as List)
            DrivenRoute.fromJson(r as Map<String, dynamic>),
        ],
      );
}

class DrivenRoute {
  const DrivenRoute({
    required this.from,
    required this.to,
    required this.rides,
    required this.passengers,
    required this.earned,
    required this.km,
    required this.last,
    required this.line,
  });

  final String from;
  final String to;
  final int rides;
  final int passengers;
  final int earned;
  final double km;
  final DateTime last;
  final List<LatLng> line;

  factory DrivenRoute.fromJson(Map<String, dynamic> json) => DrivenRoute(
    from: json['from'] as String,
    to: json['to'] as String,
    rides: json['rides'] as int,
    passengers: json['passengers'] as int,
    earned: json['earned'] as int,
    km: (json['km'] as num).toDouble(),
    last: DateTime.parse(json['last'] as String).toLocal(),
    line: [
      for (final p in json['line'] as List)
        LatLng(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()),
    ],
  );
}
