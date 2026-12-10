import 'package:latlong2/latlong.dart';

import '../../../core/network/api_client.dart';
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

  // ---------------- driver ----------------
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

  /// Load a booking from either side.
  Future<Booking> load(int id, {required bool asDriver}) =>
      asDriver ? forDriver(id) : mine(id);
}
