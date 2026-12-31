import 'driver_analytics.dart';

import 'dart:math';

import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/network/api_client.dart';
import 'ride.dart';
import 'ride_detail.dart';
import 'ride_query.dart';

class RidePage {
  const RidePage({
    required this.rides,
    required this.total,
    required this.hasMore,
  });

  final List<Ride> rides;
  final int total;
  final bool hasMore;
}

/// "Rides for you" with the reasons, best first.
class RidesForUser {
  const RidesForUser({required this.personal, required this.rides});

  /// False for a new user, or when personal recommendations are off.
  final bool personal;
  final List<({Ride ride, List<String> reasons})> rides;
}

class RidesRepository {
  RidesRepository(this.api);

  final ApiClient api;

  /// Rides, people, distance and routes of the driver.
  Future<DriverAnalytics> analytics() async =>
      DriverAnalytics.fromJson(await api.get('/rides/mine/analytics/'));

  static Map<String, String> _around(LatLng? near) => near == null
      ? const {}
      : {'near_lat': '${near.latitude}', 'near_lng': '${near.longitude}'};

  /// GET /rides/browse/ — upcoming rides, soonest first, 20 per page.
  /// [near]: only rides that stop within 100 km of it.
  Future<RidePage> browse(RideQuery query, {int page = 1, LatLng? near}) async {
    final data = await api.get(
      '/rides/browse/',
      query: {...query.toParams(), ..._around(near), 'page': '$page'},
    );
    return RidePage(
      rides: [
        for (final item in data['results'] as List)
          Ride.fromJson(item as Map<String, dynamic>),
      ],
      total: data['count'] as int? ?? 0,
      hasMore: data['next'] != null,
    );
  }

  Future<RidesForUser> recommended({LatLng? near}) async {
    final data = await api.get(
      '/rides/browse/recommended/',
      query: _around(near),
    );
    return RidesForUser(
      personal: data['personal'] as bool? ?? false,
      rides: [
        for (final r in data['results'] as List)
          (
            ride: Ride.fromJson(r as Map<String, dynamic>),
            reasons: List<String>.from(r['reasons'] as List? ?? []),
          ),
      ],
    );
  }

  /// GET /rides/browse/{id}/ — full details incl. the road line.
  Future<RideDetail> rideDetail(int id) async =>
      RideDetail.fromJson(await api.get('/rides/browse/$id/'));

  Future<FareEstimate> fareEstimate({
    required int vehicleId,
    required List<StopInput> stops,
    List<List<double>> geometry = const [],
  }) async {
    final data = await api.post(
      '/rides/mine/fare-estimate/',
      data: {
        'vehicle': vehicleId,
        'stops': [for (final s in stops) s.toJson()],
        if (geometry.length >= 2) 'geometry': geometry,
      },
    );
    return FareEstimate.fromJson(data);
  }

  /// POST /rides/mine/ — returns the new ride's id.
  Future<int> createRide(NewRide ride) async {
    final data = await api.post('/rides/mine/', data: ride.toJson());
    return data['id'] as int;
  }

  // ---------------- rides offered by me ----------------

  /// GET /rides/mine/ — upcoming (soonest first) or past rides.
  Future<RidePage> myRides({required bool past, int page = 1}) async {
    final data = await api.get(
      '/rides/mine/',
      query: {'section': past ? 'past' : 'upcoming', 'page': '$page'},
    );
    return RidePage(
      rides: [
        for (final item in data['results'] as List)
          Ride.fromJson(item as Map<String, dynamic>),
      ],
      total: data['count'] as int? ?? 0,
      hasMore: data['next'] != null,
    );
  }

  Future<Ride> myRide(int id) async =>
      Ride.fromJson(await api.get('/rides/mine/$id/'));

  Future<Ride> startRide(int id) async =>
      Ride.fromJson(await api.post('/rides/mine/$id/start/'));

  /// Not [sure]: fails with `not_there_yet` while people should be in the car.
  Future<Ride> completeRide(int id, {bool sure = false}) async => Ride.fromJson(
    await api.post('/rides/mine/$id/complete/', data: {'sure': sure}),
  );

  /// [laterToo]: also the later days of a repeated ride.
  Future<Ride> cancelRide(
    int id,
    String reason, {
    bool laterToo = false,
  }) async => Ride.fromJson(
    await api.post(
      '/rides/mine/$id/cancel/',
      data: {'reason': reason, 'later_too': laterToo},
    ),
  );

  /// PATCH /rides/mine/{id}/ — only while nobody has booked.
  Future<Ride> updateRide(int id, Map<String, dynamic> changes) async =>
      Ride.fromJson(await api.patch('/rides/mine/$id/', data: changes));
}

/// A stop picked on the map.
class StopInput {
  const StopInput({
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
  });

  final String name;
  final String address;
  final double latitude;
  final double longitude;

  Map<String, dynamic> toJson() => {
    'name': name,
    'address': address,
    'latitude': latitude.toStringAsFixed(6),
    'longitude': longitude.toStringAsFixed(6),
  };
}

/// Answer of POST /rides/mine/fare-estimate/.
class FareEstimate {
  const FareEstimate({
    required this.distanceKm,
    required this.durationMinutes,
    required this.suggestedFare,
    required this.maxPassengerSeats,
    required this.stopDistancesKm,
    required this.breakdown,
  });

  final double distanceKm;
  final int durationMinutes;
  final int suggestedFare;
  final int maxPassengerSeats;
  final List<double> stopDistancesKm;
  final Map<String, dynamic> breakdown;

  int get minFare => (breakdown['min_fare'] as num?)?.toInt() ?? 30;
  int get rounding => (breakdown['rounding'] as num?)?.toInt() ?? 5;
  int get maxFare =>
      (breakdown['max_fare'] as num?)?.toInt() ?? suggestedFare * 5;

  /// Fare from the first stop to stop [index] for a chosen full-route fare
  /// (same rule as the backend: share of the distance, rounded, minimum fare).
  int fareTo(int index, int fullFare) {
    if (index < 0 || index >= stopDistancesKm.length) return fullFare;
    final total = stopDistancesKm.last;
    final segment = stopDistancesKm[index];
    if (total <= 0 || segment >= total) return fullFare;
    final raw = fullFare * segment / total;
    final rounded = (raw / rounding).round() * rounding;
    // Not clamp(): it throws while the typed fare is below the minimum.
    return min(fullFare, max(minFare, rounded));
  }

  factory FareEstimate.fromJson(Map<String, dynamic> json) => FareEstimate(
    distanceKm: (json['total_distance_km'] as num).toDouble(),
    durationMinutes: json['estimated_duration_minutes'] as int,
    suggestedFare: json['suggested_fare_per_seat'] as int,
    maxPassengerSeats: json['max_passenger_seats'] as int,
    stopDistancesKm: [
      for (final d in json['stop_distances_km'] as List) (d as num).toDouble(),
    ],
    breakdown: json['breakdown'] as Map<String, dynamic>,
  );
}

/// Everything needed to post a ride.
class NewRide {
  const NewRide({
    required this.vehicleId,
    required this.stops,
    required this.departureTime,
    required this.seats,
    required this.genderPreference,
    required this.farePerSeat,
    required this.isNegotiable,
    required this.notes,
    this.geometry = const [],
    this.durationMinutes,
    this.repeatDates = const [],
  });

  final int vehicleId;
  final List<StopInput> stops;
  final List<List<double>> geometry;
  final int? durationMinutes;
  final DateTime departureTime;
  final int seats;
  final String genderPreference;
  final int farePerSeat;
  final bool isNegotiable;
  final String notes;

  /// Other days to post the same ride on, at the same time.
  final List<DateTime> repeatDates;

  Map<String, dynamic> toJson() => {
    'vehicle': vehicleId,
    'stops': [for (final s in stops) s.toJson()],
    if (geometry.length >= 2) 'geometry': geometry,
    'estimated_duration_minutes': ?durationMinutes,
    'departure_time': departureTime.toUtc().toIso8601String(),
    'total_seats': seats,
    'gender_preference': genderPreference,
    'fare_per_seat': farePerSeat,
    'is_negotiable': isNegotiable,
    'notes': notes,
    if (repeatDates.isNotEmpty)
      'repeat_dates': [
        for (final d in repeatDates)
          DateFormat('yyyy-MM-dd', 'en_US').format(d),
      ],
  };
}
