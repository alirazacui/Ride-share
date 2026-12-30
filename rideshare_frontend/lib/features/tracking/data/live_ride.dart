import 'package:latlong2/latlong.dart';

double _double(Object v) => double.parse('$v');

/// Where somebody was a moment ago.
class LivePosition {
  const LivePosition({
    required this.point,
    required this.secondsAgo,
    this.heading,
  });

  final LatLng point;
  final int secondsAgo;

  /// Degrees, 0 = north.
  final int? heading;

  bool get isOld => secondsAgo > 60;

  static LivePosition? fromJson(Map<String, dynamic>? json) => json == null
      ? null
      : LivePosition(
          point: LatLng(_double(json['latitude']), _double(json['longitude'])),
          secondsAgo: json['seconds_ago'] as int? ?? 0,
          heading: json['heading'] as int?,
        );
}

class LivePerson {
  const LivePerson({
    required this.id,
    required this.name,
    this.phone,
    this.position,
  });

  final int id;
  final String name;
  final String? phone;
  final LivePosition? position;

  String get firstName => name.split(' ').first;

  factory LivePerson.fromJson(Map<String, dynamic> json) => LivePerson(
    id: json['id'] as int,
    name: json['name'] as String? ?? '',
    phone: json['phone'] as String?,
    position: LivePosition.fromJson(json['location'] as Map<String, dynamic>?),
  );
}

class LivePlace {
  const LivePlace({
    required this.kind,
    required this.name,
    required this.point,
  });

  /// pickup, dropoff or end.
  final String kind;
  final String name;
  final LatLng point;

  factory LivePlace.fromJson(Map<String, dynamic> json) => LivePlace(
    kind: json['kind'] as String,
    name: json['name'] as String? ?? '',
    point: LatLng(_double(json['latitude']), _double(json['longitude'])),
  );
}

class LivePassenger {
  const LivePassenger({
    required this.person,
    required this.bookingId,
    required this.onBoard,
    required this.pickup,
  });

  final LivePerson person;
  final int bookingId;
  final bool onBoard;
  final LivePlace pickup;

  factory LivePassenger.fromJson(Map<String, dynamic> json) => LivePassenger(
    person: LivePerson.fromJson(json),
    bookingId: json['booking'] as int,
    onBoard: json['status'] == 'IN_PROGRESS',
    pickup: LivePlace.fromJson(json['pickup'] as Map<String, dynamic>),
  );
}

/// What this user may see of a ride right now.
class LiveRide {
  const LiveRide({
    required this.tripId,
    required this.isDriver,
    required this.started,
    required this.driver,
    required this.passengers,
    required this.target,
    this.distanceKm,
    this.etaMinutes,
  });

  final int tripId;
  final bool isDriver;
  final bool started;
  final LivePerson driver;

  /// Driver: everyone with a seat. Passenger: only themselves.
  final List<LivePassenger> passengers;

  /// Where this user goes next.
  final LivePlace target;

  /// How far the car is from [target]; null while its position is unknown.
  final double? distanceKm;
  final int? etaMinutes;

  /// This user is sitting in the car.
  bool get onBoard =>
      isDriver || (passengers.isNotEmpty && passengers.first.onBoard);

  factory LiveRide.fromJson(Map<String, dynamic> json) => LiveRide(
    tripId: json['trip'] as int,
    isDriver: json['role'] == 'driver',
    started: json['status'] == 'IN_PROGRESS',
    driver: LivePerson.fromJson(json['driver'] as Map<String, dynamic>),
    passengers: [
      for (final p in json['passengers'] as List)
        LivePassenger.fromJson(p as Map<String, dynamic>),
    ],
    target: LivePlace.fromJson(json['target'] as Map<String, dynamic>),
    distanceKm: (json['distance_km'] as num?)?.toDouble(),
    etaMinutes: json['eta_minutes'] as int?,
  );
}

/// The road line and stops of the ride: loaded once, they do not change.
class LiveRoute {
  const LiveRoute({required this.line, required this.stops});

  final List<LatLng> line;
  final List<(String, LatLng)> stops;

  factory LiveRoute.fromJson(Map<String, dynamic> json) {
    final stops = [
      for (final s in json['stops'] as List)
        (
          (s as Map<String, dynamic>)['name'] as String,
          LatLng(_double(s['latitude']), _double(s['longitude'])),
        ),
    ];
    final line = [
      for (final p in json['geometry'] as List? ?? const [])
        LatLng(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()),
    ];
    return LiveRoute(
      line: line.length >= 2 ? line : [for (final s in stops) s.$2],
      stops: stops,
    );
  }
}
