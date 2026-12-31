import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:rideshare_frontend/features/tracking/data/live_ride.dart';
import 'package:rideshare_frontend/features/tracking/data/live_repository.dart';
import 'package:rideshare_frontend/core/network/api_exception.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/features/bookings/data/booking.dart';
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/notifications/data/notifications_repository.dart';
import 'package:rideshare_frontend/features/rides/data/ride.dart';
import 'package:rideshare_frontend/features/rides/data/ride_detail.dart';
import 'package:rideshare_frontend/features/rides/data/ride_query.dart';
import 'package:rideshare_frontend/features/rides/data/rides_repository.dart';
import 'package:rideshare_frontend/features/safety/data/safety_repository.dart';
import 'package:rideshare_frontend/core/utils/location_service.dart';
import 'package:rideshare_frontend/core/utils/photo_picker.dart';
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
  final nears = <LatLng?>[];
  bool offline = false;

  @override
  Future<RidePage> browse(RideQuery query, {int page = 1, LatLng? near}) async {
    if (offline) {
      throw ApiException(ApiException.offline, code: 'network_error');
    }
    queries.add(query);
    nears.add(near);
    var result = rides;
    if (query.womenOnly) result = result.where((r) => r.isWomenOnly).toList();
    return RidePage(rides: result, total: result.length, hasMore: false);
  }

  RidesForUser forYou = const RidesForUser(personal: false, rides: []);

  @override
  Future<RidesForUser> recommended({LatLng? near}) async => forYou;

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
  Future<PickupCode> pickupCode(int id) async => PickupCode(
    code: '482913',
    expiresAt: DateTime.now().add(const Duration(minutes: 10)),
  );

  @override
  Future<Booking> verifyPickup(int id, String code) async {
    calls.add('verify:$code');
    current = {...current, 'status': 'IN_PROGRESS'};
    return Booking.fromJson(current, asDriver: true);
  }

  @override
  Future<Booking> rate(
    int id, {
    required bool asDriver,
    required int score,
    String comment = '',
  }) async {
    calls.add('rate:$score:$comment');
    if (rateFails) {
      rateFails = false;
      throw ApiException('No internet connection.');
    }
    current = {
      ...current,
      'can_rate': false,
      'my_rating': {'score': score, 'comment': comment},
    };
    return Booking.fromJson(current, asDriver: asDriver);
  }

  bool tooEarly = false;

  @override
  Future<Booking> undoReached(int id, {required bool asDriver}) async {
    calls.add('undo');
    current = {
      ...current,
      'status': 'IN_PROGRESS',
      'can_undo_drop': false,
      'payment': null,
    };
    return Booking.fromJson(current, asDriver: asDriver);
  }

  bool rateFails = false;
  bool payFails = false;

  Booking _payment(String status, {required bool asDriver}) {
    current = {
      ...current,
      'payment_status': status,
      'can_rate': status != 'PENDING',
    };
    return Booking.fromJson(current, asDriver: asDriver);
  }

  @override
  Future<Booking> reached(
    int id, {
    required bool asDriver,
    bool sure = false,
  }) async {
    if (tooEarly && !sure) {
      calls.add('early');
      throw ApiException(
        'The car is still 6.2 km from Gulberg III.',
        code: 'not_there_yet',
      );
    }
    calls.add('reached');
    current = {
      ...current,
      'status': 'COMPLETED',
      'can_undo_drop': true,
      'payment': {'id': 8, 'amount': 180, 'method': '', 'pay_to': null},
    };
    return _payment('PENDING', asDriver: asDriver);
  }

  @override
  Future<Booking> pay(int id, String method, {PickedPhoto? receipt}) async {
    calls.add('pay:$method:${receipt?.name}');
    if (payFails) {
      payFails = false;
      throw ApiException('No internet connection.');
    }
    return _payment('PASSENGER_CONFIRMED', asDriver: false);
  }

  @override
  Future<Booking> confirmPayment(int id, {required bool received}) async {
    calls.add('received:$received');
    return _payment(received ? 'COMPLETED' : 'NOT_RECEIVED', asDriver: true);
  }

  @override
  Future<Booking> counterAsDriver(int id, int fare) async {
    calls.add('counter:$fare');
    current = bookingJson(waitingFor: 'PASSENGER', fare: fare);
    return Booking.fromJson(current, asDriver: true);
  }
}

class FakeSafetyRepository extends SafetyRepository {
  FakeSafetyRepository() : super(ApiClient(TokenStorage()));

  final calls = <String>[];
  EmergencyContact? saved;
  SosIncident? active;

  @override
  Future<EmergencyContact?> contact() async => saved;

  @override
  Future<EmergencyContact> saveContact(EmergencyContact contact) async =>
      saved = contact;

  @override
  Future<SosIncident?> activeSos() async => active;

  @override
  Future<SosIncident> sendSos(Position? position, {String device = ''}) async {
    calls.add('sos');
    return active = SosIncident(
      id: 1,
      status: 'OPEN',
      hasLocation: position != null,
      contactEmailed: saved != null,
      contactName: saved?.name ?? '',
      contactPhone: saved?.phone ?? '',
      createdAt: DateTime.now(),
      shareUrl: 'http://localhost/track/abc/',
    );
  }

  @override
  Future<SosIncident> setProblem(int id, String problem) async {
    calls.add('problem:$problem');
    return active!;
  }

  @override
  Future<void> markSafe(int id) async {
    calls.add('safe');
    active = null;
  }
}

/// A live ride: the driver Hamza is on the way to pick up Sara.
class FakeLiveRepository extends LiveRepository {
  FakeLiveRepository() : super(ApiClient(TokenStorage()));

  final calls = <String>[];
  bool over = false;
  Map<String, dynamic> json = {
    'trip': 3,
    'status': 'SCHEDULED',
    'role': 'passenger',
    'driver': {
      'id': 5,
      'name': 'Hamza Tariq',
      'phone': '03001234567',
      'location': {
        'latitude': 31.48,
        'longitude': 74.28,
        'seconds_ago': 2,
        'heading': 90,
      },
    },
    'passengers': [
      {
        'id': 7,
        'name': 'Sara Khan',
        'phone': '03007654321',
        'location': {
          'latitude': 31.5041,
          'longitude': 74.3311,
          'seconds_ago': 4,
        },
        'booking': 1,
        'status': 'ACCEPTED',
        'pickup': {
          'kind': 'pickup',
          'name': 'Kalma Chowk',
          'latitude': 31.504,
          'longitude': 74.331,
        },
      },
    ],
    'target': {
      'kind': 'pickup',
      'name': 'Kalma Chowk',
      'latitude': 31.504,
      'longitude': 74.331,
    },
    'distance_km': 5.4,
    'eta_minutes': 11,
  };

  LiveRide _answer(String call) {
    calls.add(call);
    if (over) throw ApiException('Not found.', statusCode: 404);
    return LiveRide.fromJson(json);
  }

  @override
  Future<(LiveRide, LiveRoute)> open(int tripId) async => (
    _answer('open'),
    const LiveRoute(
      line: [
        LatLng(31.47, 74.24),
        LatLng(31.504, 74.331),
        LatLng(31.51, 74.35),
      ],
      stops: [
        ('Thokar', LatLng(31.47, 74.24)),
        ('Liberty', LatLng(31.51, 74.35)),
      ],
    ),
  );

  @override
  Future<LiveRide> look(int tripId) async => _answer('look');

  @override
  Future<LiveRide> send(int tripId, Position p) async => _answer('send');

  String? link;

  @override
  Future<String?> familyLink(int tripId) async => link;
  @override
  Future<String?> createFamilyLink(int tripId) async =>
      link = 'http://test/ride/abc/';
  @override
  Future<void> stopFamilyLink(int tripId) async => link = null;

  @override
  Future<void> stopSharing(int tripId) async => calls.add('stop');
}

/// A phone standing at Kalma Chowk.
class FixedLocation extends LocationService {
  @override
  Future<Stream<Position>?> watch() async => Stream.value(
    Position(
      latitude: 31.5042,
      longitude: 74.3312,
      timestamp: DateTime.now(),
      accuracy: 8,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    ),
  );
}

/// A phone in Multan.
class InMultan extends LocationService {
  @override
  Future<LatLng?> area() async => const LatLng(30.2, 71.47);
}

/// A phone that cannot find its position.
class NoLocation extends LocationService {
  @override
  Future<Stream<Position>?> watch() async => null;
  @override
  Future<Position?> lastKnown() async => null;
  @override
  Future<Position?> current() async => null;
}

class FakeNotificationsRepository extends NotificationsRepository {
  FakeNotificationsRepository() : super(ApiClient(TokenStorage()));

  @override
  Future<List<AppNotification>> list() async => const [];

  @override
  Future<({int unread, int newest})> check() async => (unread: 2, newest: 0);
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
