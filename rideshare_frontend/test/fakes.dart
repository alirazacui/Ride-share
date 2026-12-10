import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/features/bookings/data/booking.dart';
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/notifications/data/notifications_repository.dart';
import 'package:rideshare_frontend/features/rides/data/ride.dart';
import 'package:rideshare_frontend/features/rides/data/ride_detail.dart';
import 'package:rideshare_frontend/features/rides/data/ride_query.dart';
import 'package:rideshare_frontend/features/rides/data/rides_repository.dart';
import 'package:rideshare_frontend/features/vehicles/data/vehicles_repository.dart';

/// Raw ride JSON recorded from the real backend (test/fixtures/rides.json).
List<Map<String, dynamic>> fixtureRideJson() {
  final json = jsonDecode(
    File('test/fixtures/rides.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  return [for (final r in json['results'] as List) r as Map<String, dynamic>];
}

List<Ride> fixtureRides() => [
  for (final r in fixtureRideJson()) Ride.fromJson(r),
];

class FakeRidesRepository extends RidesRepository {
  FakeRidesRepository([List<Ride>? rides])
    : rides = rides ?? fixtureRides(),
      super(ApiClient(TokenStorage()));

  final List<Ride> rides;
  final queries = <RideQuery>[];

  @override
  Future<RidePage> browse(RideQuery query, {int page = 1}) async {
    queries.add(query);
    var result = rides;
    if (query.womenOnly) result = result.where((r) => r.isWomenOnly).toList();
    return RidePage(rides: result, total: result.length, hasMore: false);
  }

  @override
  Future<RideDetail> rideDetail(int id) async {
    final json = fixtureRideJson().firstWhere((r) => r['id'] == id);
    return RideDetail.fromJson({
      ...json,
      'fare_rules': {'min_fare': 50, 'rounding': 10, 'max_off_route_km': 0.5},
      'my_booking': null,
    });
  }
}

/// Booking JSON in the backend's shape (driver or passenger view).
Map<String, dynamic> bookingJson({
  int id = 1,
  String status = 'REQUESTED',
  String? waitingFor = 'DRIVER',
  int listed = 180,
  int fare = 180,
  bool negotiable = true,
  List<Map<String, dynamic>> offers = const [],
}) {
  final person = {
    'id': 5,
    'full_name': 'Hamza Tariq',
    'phone': status == 'ACCEPTED' ? '03001234567' : null,
  };
  return {
    'id': id,
    'trip': {
      'id': 3,
      'route_name': 'Johar Town → Gulberg III',
      'departure_time': DateTime.now()
          .add(const Duration(hours: 3))
          .toUtc()
          .toIso8601String(),
      'is_negotiable': negotiable,
    },
    'driver': person,
    'passenger': {...person, 'full_name': 'Sara Khan'},
    'pickup': {
      'name': 'Kalma Chowk',
      'latitude': '31.504',
      'longitude': '74.331',
      'km_from_start': '4.1',
    },
    'dropoff': {
      'name': 'Gulberg III',
      'latitude': '31.5135',
      'longitude': '74.349',
      'km_from_start': '8.7',
    },
    'number_of_seats': 1,
    'male_seats': 0,
    'female_seats': 1,
    'listed_fare_per_seat': listed,
    'fare_per_seat': fare,
    'total_fare': fare,
    'status': status,
    'waiting_for': waitingFor,
    'offers': offers,
    'offers_left': 6 - offers.length,
    'special_request': '',
  };
}

class FakeBookingsRepository extends BookingsRepository {
  FakeBookingsRepository() : super(ApiClient(TokenStorage()));

  final calls = <String>[];
  Map<String, dynamic> current = bookingJson();
  ({PointChoice pickup, PointChoice dropoff, int men, int women, int? offer})?
  lastRequest;

  @override
  Future<Booking> request({
    required int tripId,
    required PointChoice pickup,
    required PointChoice dropoff,
    required int maleSeats,
    required int femaleSeats,
    String specialRequest = '',
    int? proposedFarePerSeat,
  }) async {
    calls.add('request');
    lastRequest = (
      pickup: pickup,
      dropoff: dropoff,
      men: maleSeats,
      women: femaleSeats,
      offer: proposedFarePerSeat,
    );
    current = bookingJson(
      waitingFor: 'DRIVER',
      fare: proposedFarePerSeat ?? 180,
    );
    return Booking.fromJson(current, asDriver: false);
  }

  @override
  Future<Booking> load(int id, {required bool asDriver}) async =>
      Booking.fromJson(current, asDriver: asDriver);

  @override
  Future<Booking> accept(int id) async {
    calls.add('accept');
    current = bookingJson(
      status: 'ACCEPTED',
      waitingFor: null,
      fare: current['fare_per_seat'] as int,
    );
    return Booking.fromJson(current, asDriver: true);
  }

  @override
  Future<Booking> counterAsDriver(int id, int fare) async {
    calls.add('counter:$fare');
    current = bookingJson(waitingFor: 'PASSENGER', fare: fare);
    return Booking.fromJson(current, asDriver: true);
  }
}

class FakeNotificationsRepository extends NotificationsRepository {
  FakeNotificationsRepository() : super(ApiClient(TokenStorage()));

  @override
  Future<List<AppNotification>> list() async => const [];

  @override
  Future<int> unreadCount() async => 2;
}

class FakeVehiclesRepository extends VehiclesRepository {
  FakeVehiclesRepository([this.state = VehicleState.none])
    : super(ApiClient(TokenStorage()));

  final VehicleState state;

  @override
  Future<VehicleState> myVehicleState() async => state;
}

/// Like pumpAndSettle, but works with screens that have a looping animation
/// (the "live" dot on Home never settles).
Future<void> settle(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
