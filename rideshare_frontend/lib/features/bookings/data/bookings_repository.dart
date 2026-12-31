import 'package:dio/dio.dart' show FormData;
import 'package:latlong2/latlong.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/photo_picker.dart';
import 'booking.dart';

/// Where the passenger gets on / off: a stop of the route, or a point on it.
class PointChoice {
  const PointChoice.stop(int this.stopId, this.name) : position = null;
  const PointChoice.point(LatLng this.position, this.name) : stopId = null;

  final int? stopId;
  final LatLng? position;
  final String name;

  Map<String, dynamic> toJson(String side, String stopField) => stopId != null
      ? {stopField: stopId}
      : {
          '${side}_latitude': position!.latitude.toStringAsFixed(6),
          '${side}_longitude': position!.longitude.toStringAsFixed(6),
          '${side}_name': name,
        };
}

class BookingPage {
  const BookingPage({required this.bookings, required this.hasMore});

  final List<Booking> bookings;
  final bool hasMore;
}

class BookingsRepository {
  BookingsRepository(this._api);

  final ApiClient _api;

  // ---------------- passenger ----------------
  Future<Booking> request({
    required int tripId,
    required PointChoice pickup,
    required PointChoice dropoff,
    required int maleSeats,
    required int femaleSeats,
    String specialRequest = '',
    int? proposedFarePerSeat,
  }) async {
    final data = await _api.post(
      '/bookings/',
      data: {
        'trip': tripId,
        ...pickup.toJson('pickup', 'from_stop'),
        ...dropoff.toJson('dropoff', 'to_stop'),
        'male_seats': maleSeats,
        'female_seats': femaleSeats,
        'special_request': specialRequest,
        'proposed_fare_per_seat': ?proposedFarePerSeat,
      },
    );
    return Booking.fromJson(data, asDriver: false);
  }

  /// GET /bookings/ — my seats: upcoming (soonest first) or past.
  Future<BookingPage> myBookings({required bool past, int page = 1}) async {
    final data = await _api.get(
      '/bookings/',
      query: {'section': past ? 'past' : 'upcoming', 'page': '$page'},
    );
    return BookingPage(
      bookings: [
        for (final item in data['results'] as List)
          Booking.fromJson(item as Map<String, dynamic>, asDriver: false),
      ],
      hasMore: data['next'] != null,
    );
  }

  Future<Booking> mine(int id) async =>
      Booking.fromJson(await _api.get('/bookings/$id/'), asDriver: false);

  Future<Booking> acceptDriverOffer(int id) async => Booking.fromJson(
    await _api.post('/bookings/$id/accept-offer/'),
    asDriver: false,
  );

  Future<Booking> counterAsPassenger(int id, int fare) async =>
      Booking.fromJson(
        await _api.post(
          '/bookings/$id/counter/',
          data: {'fare_per_seat': fare},
        ),
        asDriver: false,
      );

  Future<Booking> cancel(int id, {String reason = ''}) async =>
      Booking.fromJson(
        await _api.post('/bookings/$id/cancel/', data: {'reason': reason}),
        asDriver: false,
      );

  /// The code to read out to the driver (the same one until it expires).
  Future<PickupCode> pickupCode(int id) async =>
      PickupCode.fromJson(await _api.post('/bookings/$id/pickup-code/'));

  // ---------------- driver ----------------
  /// Every booking on one of my rides.
  Future<List<Booking>> requestsForRide(int tripId) async {
    final data = await _api.get(
      '/bookings/requests/',
      query: {'trip': '$tripId', 'page_size': '100'},
    );
    return [
      for (final item in data['results'] as List)
        Booking.fromJson(item as Map<String, dynamic>, asDriver: true),
    ];
  }

  Future<Booking> forDriver(int id) async => Booking.fromJson(
    await _api.get('/bookings/requests/$id/'),
    asDriver: true,
  );

  Future<Booking> accept(int id) async => Booking.fromJson(
    await _api.post('/bookings/requests/$id/accept/'),
    asDriver: true,
  );

  Future<Booking> reject(int id, {String reason = ''}) async =>
      Booking.fromJson(
        await _api.post(
          '/bookings/requests/$id/reject/',
          data: {'reason': reason},
        ),
        asDriver: true,
      );

  Future<Booking> counterAsDriver(int id, int fare) async => Booking.fromJson(
    await _api.post(
      '/bookings/requests/$id/counter/',
      data: {'fare_per_seat': fare},
    ),
    asDriver: true,
  );

  /// Driver enters the passenger's code; the first match starts the ride.
  Future<Booking> verifyPickup(int id, String code) async => Booking.fromJson(
    await _api.post(
      '/bookings/requests/$id/verify-pickup/',
      data: {'code': code},
    ),
    asDriver: true,
  );

  /// The passenger got off; the other passengers keep riding.
  /// Not [sure]: fails with `not_there_yet` when it looks too early.
  Future<Booking> reached(
    int id, {
    required bool asDriver,
    bool sure = false,
  }) async => Booking.fromJson(
    await _api.post(
      asDriver ? '/bookings/requests/$id/reached/' : '/bookings/$id/reached/',
      data: {'sure': sure},
    ),
    asDriver: asDriver,
  );

  /// Takes "arrived" back: tapped by mistake, or still in the car.
  Future<Booking> undoReached(int id, {required bool asDriver}) async =>
      Booking.fromJson(
        await _api.post(
          asDriver
              ? '/bookings/requests/$id/undo-reached/'
              : '/bookings/$id/undo-reached/',
        ),
        asDriver: asDriver,
      );

  /// Passenger: "I have paid". [method] is CASH or BANK.
  Future<Booking> pay(int id, String method, {PickedPhoto? receipt}) async =>
      Booking.fromJson(
        await _api.post(
          '/bookings/$id/pay/',
          data: FormData.fromMap({
            'method': method,
            if (receipt != null) 'receipt': receipt.toMultipart(),
          }),
        ),
        asDriver: false,
      );

  /// Driver: did the money arrive?
  Future<Booking> confirmPayment(int id, {required bool received}) async =>
      Booking.fromJson(
        await _api.post(
          '/bookings/requests/$id/confirm-payment/',
          data: {'received': received},
        ),
        asDriver: true,
      );

  /// Rate the other person of a finished booking, once.
  Future<Booking> rate(
    int id, {
    required bool asDriver,
    required int score,
    String comment = '',
  }) async => Booking.fromJson(
    await _api.post(
      asDriver ? '/bookings/requests/$id/rate/' : '/bookings/$id/rate/',
      data: {'score': score, 'comment': comment},
    ),
    asDriver: asDriver,
  );

  /// Load a booking from either side.
  Future<Booking> load(int id, {required bool asDriver}) =>
      asDriver ? forDriver(id) : mine(id);
}
