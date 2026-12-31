import 'package:latlong2/latlong.dart';

import '../../../core/config/api_config.dart';

double _num(Object? value) => double.tryParse('${value ?? ''}') ?? 0;

String? _url(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return value.startsWith('http') ? value : '${ApiConfig.serverUrl}$value';
}

class RideStop {
  const RideStop({
    required this.id,
    required this.order,
    required this.name,
    required this.address,
    required this.position,
    required this.distanceFromStartKm,
  });

  final int id;
  final int order;
  final String name;
  final String address;
  final LatLng position;
  final double distanceFromStartKm;

  factory RideStop.fromJson(Map<String, dynamic> json) => RideStop(
    id: json['id'] as int,
    order: json['order'] as int,
    name: json['name'] as String,
    address: json['address'] as String? ?? '',
    position: LatLng(_num(json['latitude']), _num(json['longitude'])),
    distanceFromStartKm: _num(json['distance_from_start_km']),
  );
}

class RideDriver {
  const RideDriver({
    required this.id,
    required this.fullName,
    required this.rating,
    required this.ratingCount,
    this.gender,
    this.photoUrl,
  });

  final int id;
  final String fullName;
  final String? gender;
  final String? photoUrl;
  final double rating;
  final int ratingCount;

  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    return parts.take(2).map((p) => p.isEmpty ? '' : p[0].toUpperCase()).join();
  }

  factory RideDriver.fromJson(Map<String, dynamic> json) => RideDriver(
    id: json['id'] as int,
    fullName: json['full_name'] as String? ?? '',
    gender: json['gender'] as String?,
    photoUrl: _url(json['profile_photo']),
    rating: _num(json['driver_rating']),
    ratingCount: json['driver_rating_count'] as int? ?? 0,
  );
}

class RideVehicle {
  const RideVehicle({
    required this.company,
    required this.modelName,
    required this.type,
    required this.hasAc,
    this.modelYear,
    this.color,
    this.seats = 5,
    this.plateNumber = '',
  });

  final String company;
  final String modelName;
  final int? modelYear;
  final String? color;

  /// TW (bike) or FW (car).
  final String type;
  final bool hasAc;

  /// Seats in the vehicle including the driver's.
  final int seats;
  final String plateNumber;

  /// e.g. "Honda City 2021 • AC"
  String get summary => [
    [company, modelName, if (modelYear != null) '$modelYear'].join(' '),
    if (hasAc) 'AC',
    if (type == 'TW') 'Bike',
  ].join(' • ');

  factory RideVehicle.fromJson(Map<String, dynamic> json) => RideVehicle(
    company: json['company'] as String? ?? '',
    modelName: json['model_name'] as String? ?? '',
    modelYear: json['model_year'] as int?,
    color: json['color'] as String?,
    type: json['vehicle_type'] as String? ?? 'FW',
    hasAc: json['has_ac'] as bool? ?? false,
    seats: json['seats'] as int? ?? 5,
    plateNumber: json['plate_number'] as String? ?? '',
  );
}

/// A ride offered by a driver, as shown on Home.
class Ride {
  const Ride({
    required this.id,
    required this.driver,
    required this.vehicle,
    required this.routeName,
    required this.distanceKm,
    required this.durationMinutes,
    required this.stops,
    required this.departureTime,
    required this.availableSeats,
    required this.totalSeats,
    required this.genderPreference,
    required this.farePerSeat,
    required this.isNegotiable,
    required this.notes,
    this.pickupStop,
    this.dropoffStop,
    this.fareForSegment,
    this.status = 'SCHEDULED',
    this.pendingRequests = 0,
    this.cancellationReason = '',
    this.repeats = false,
    this.laterInSeries = 0,
    this.cancelPauseHours = 0,
  });

  final int id;
  final RideDriver driver;
  final RideVehicle vehicle;
  final String routeName;
  final double distanceKm;
  final int durationMinutes;
  final List<RideStop> stops;
  final DateTime departureTime;
  final int availableSeats;
  final int totalSeats;

  /// ANY, MALE_ONLY or FEMALE_ONLY.
  final String genderPreference;
  final int farePerSeat;
  final bool isNegotiable;
  final String notes;

  /// Filled when the ride came from a pickup/drop-off search.
  final RideStop? pickupStop;
  final RideStop? dropoffStop;
  final int? fareForSegment;

  /// SCHEDULED, IN_PROGRESS, COMPLETED or CANCELLED.
  final String status;

  /// Booking requests waiting for the driver (only on the driver's own rides).
  final int pendingRequests;
  final String cancellationReason;

  /// One day of a repeated ride, and how many later days are still planned.
  final bool repeats;
  final int laterInSeries;

  /// Cancelling now would stop the driver from offering rides this long.
  final int cancelPauseHours;

  int get bookedSeats => totalSeats - availableSeats;

  bool get isWomenOnly => genderPreference == 'FEMALE_ONLY';
  bool get isMenOnly => genderPreference == 'MALE_ONLY';

  RideStop get from => pickupStop ?? stops.first;
  RideStop get to => dropoffStop ?? stops.last;

  /// Fare the passenger would pay per seat for their part of the route.
  int get displayFare => fareForSegment ?? farePerSeat;

  /// Stops strictly between [from] and [to] (shown as "Via …").
  List<RideStop> get viaStops =>
      stops.where((s) => s.order > from.order && s.order < to.order).toList();

  factory Ride.fromJson(Map<String, dynamic> json) {
    final route = json['route'] as Map<String, dynamic>;
    final pickup = json['pickup_stop'] as Map<String, dynamic>?;
    final dropoff = json['dropoff_stop'] as Map<String, dynamic>?;
    return Ride(
      id: json['id'] as int,
      driver: RideDriver.fromJson(json['driver'] as Map<String, dynamic>),
      vehicle: RideVehicle.fromJson(json['vehicle'] as Map<String, dynamic>),
      routeName: route['name'] as String? ?? '',
      distanceKm: _num(route['total_distance_km']),
      durationMinutes: route['estimated_duration_minutes'] as int? ?? 0,
      stops: [
        for (final s in route['stops'] as List)
          RideStop.fromJson(s as Map<String, dynamic>),
      ]..sort((a, b) => a.order.compareTo(b.order)),
      departureTime: DateTime.parse(json['departure_time'] as String).toLocal(),
      availableSeats: json['available_seats'] as int,
      totalSeats: json['total_seats'] as int,
      genderPreference: json['gender_preference'] as String? ?? 'ANY',
      farePerSeat: json['fare_per_seat'] as int,
      isNegotiable: json['is_negotiable'] as bool? ?? false,
      notes: json['notes'] as String? ?? '',
      pickupStop: pickup == null ? null : RideStop.fromJson(pickup),
      dropoffStop: dropoff == null ? null : RideStop.fromJson(dropoff),
      fareForSegment: json['fare_for_segment'] as int?,
      status: json['status'] as String? ?? 'SCHEDULED',
      pendingRequests: json['pending_requests'] as int? ?? 0,
      cancellationReason: json['cancellation_reason'] as String? ?? '',
      repeats: json['series'] != null,
      laterInSeries: json['later_in_series'] as int? ?? 0,
      cancelPauseHours: json['cancel_pause_hours'] as int? ?? 0,
    );
  }
}
