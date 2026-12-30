// Talks to a RUNNING backend through the app's real repositories, to prove the
// app can read and send everything the server expects. Skipped by default:
//
//   python manage.py seed_demo_rides && python manage.py runserver
//   flutter test test/live_backend_test.dart \
//     --dart-define=API_BASE_URL=http://127.0.0.1:8000
//
// It creates and then cancels one ride, so use a test database.
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/network/api_exception.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/features/auth/data/auth_repository.dart';
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/notifications/data/notifications_repository.dart';
import 'package:rideshare_frontend/features/profile/data/profile_repository.dart';
import 'package:rideshare_frontend/features/rides/data/ride_query.dart';
import 'package:rideshare_frontend/features/rides/data/rides_repository.dart';
import 'package:rideshare_frontend/features/vehicles/data/vehicles_repository.dart';

const _server = String.fromEnvironment('API_BASE_URL');
const _password = 'Demo#Pass1';

class _MemoryTokens extends TokenStorage {
  String? access, refresh;

  @override
  Future<String?> get accessToken async => access;
  @override
  Future<String?> get refreshToken async => refresh;
  @override
  Future<void> save({
    required String access,
    String? refresh,
    bool? keep,
  }) async {
    this.access = access;
    this.refresh = refresh ?? this.refresh;
  }

  @override
  Future<void> clear() async => access = refresh = null;
}

class _Session {
  final tokens = _MemoryTokens();
  late final api = ApiClient(tokens);
  late final auth = AuthRepository(api, tokens);
  late final rides = RidesRepository(api);
  late final bookings = BookingsRepository(api);
  late final vehicles = VehiclesRepository(api);
  late final notifications = NotificationsRepository(api);
  late final profile = ProfileRepository(api);
}

Matcher _apiError(String code) =>
    throwsA(isA<ApiException>().having((e) => e.code, 'code', code));

void main() {
  test(
    'the app and the server agree on every ride and booking step',
    () async {
      final driver = _Session(), passenger = _Session();

      await expectLater(
        driver.auth.login(email: 'hamza@demo.rideshare.local', password: 'x'),
        throwsA(isA<ApiException>()),
      );
      final me = await driver.auth.login(
        email: 'hamza@demo.rideshare.local',
        password: _password,
      );
      await passenger.auth.login(
        email: 'bilal@demo.rideshare.local',
        password: _password,
      );
      expect(me.canOfferRides, isTrue);
      expect((await driver.profile.fetch()).email, me.email);

      // An expired access token is refreshed without the user noticing.
      driver.tokens.access = 'expired';
      expect((await driver.auth.fetchProfile()).id, me.id);
      expect(driver.tokens.access, isNot('expired'));

      final vehicle = (await driver.vehicles.myVehicles()).firstWhere(
        (v) => v.isVerified,
      );
      const stops = [
        StopInput(
          name: 'Thokar',
          address: 'Lahore',
          latitude: 31.4697,
          longitude: 74.2405,
        ),
        StopInput(
          name: 'Kalma Chowk',
          address: '',
          latitude: 31.504,
          longitude: 74.331,
        ),
        StopInput(
          name: 'Liberty',
          address: '',
          latitude: 31.51,
          longitude: 74.344,
        ),
      ];
      final line = [
        for (final s in stops) [s.latitude, s.longitude],
      ];
      final estimate = await driver.rides.fareEstimate(
        vehicleId: vehicle.id,
        stops: stops,
        geometry: line,
      );
      expect(estimate.breakdown['base_fare'], isNotNull);

      final fare = estimate.suggestedFare;
      final id = await driver.rides.createRide(
        NewRide(
          vehicleId: vehicle.id,
          stops: stops,
          geometry: line,
          durationMinutes: 25,
          departureTime: DateTime.now().add(const Duration(days: 3)),
          seats: 2,
          genderPreference: 'ANY',
          farePerSeat: fare,
          isNegotiable: true,
          notes: 'Live check',
        ),
      );

      // My Rides and Edit ride.
      expect(
        (await driver.rides.myRides(past: false)).rides.map((r) => r.id),
        contains(id),
      );
      final edited = await driver.rides.updateRide(id, {'notes': 'Edited'});
      expect(edited.notes, 'Edited');
      expect(edited.farePerSeat, fare);

      // Search, details, and the fare preview against the server's own price.
      final found = await passenger.rides.browse(
        const RideQuery(pickupText: 'Thokar', dropoffText: 'Kalma'),
      );
      final card = found.rides.firstWhere((r) => r.id == id);
      final detail = await passenger.rides.rideDetail(id);
      final kalma = card.stops[1];
      expect(detail.geometry, hasLength(3));
      expect(detail.fareFor(0, kalma.distanceFromStartKm), card.fareForSegment);
      expect(estimate.fareTo(1, fare), card.fareForSegment);

      // Booking with a point tapped on the map, then bargaining.
      final booking = await passenger.bookings.request(
        tripId: id,
        pickup: const PointChoice.point(LatLng(31.4697, 74.2405), 'My gate'),
        dropoff: PointChoice.stop(card.stops.last.id, card.stops.last.name),
        maleSeats: 1,
        femaleSeats: 0,
        proposedFarePerSeat: fare - 5,
      );
      expect(booking.waitingFor, 'DRIVER');
      expect(booking.pickup.name, 'My gate');
      expect(booking.other.phone, isNull);
      await expectLater(
        passenger.bookings.request(
          tripId: id,
          pickup: PointChoice.stop(card.stops.first.id, ''),
          dropoff: PointChoice.stop(card.stops.last.id, ''),
          maleSeats: 1,
          femaleSeats: 0,
        ),
        _apiError('duplicate_booking'),
      );
      expect((await driver.rides.myRide(id)).pendingRequests, 1);

      final request = (await driver.bookings.requestsForRide(id)).single;
      expect(request.id, booking.id);
      await driver.bookings.counterAsDriver(booking.id, fare);
      final countered = await passenger.bookings.mine(booking.id);
      expect(countered.waitingFor, 'PASSENGER');
      expect(countered.offers, hasLength(2));
      final agreed = await passenger.bookings.acceptDriverOffer(booking.id);
      expect(agreed.status, 'ACCEPTED');
      expect(agreed.totalFare, fare);
      expect(agreed.other.phone, isNotNull);
      expect(
        (await passenger.bookings.myBookings(past: false)).bookings
            .map((b) => b.id),
        contains(booking.id),
      );

      // Notifications open the right booking.
      expect((await driver.notifications.check()).unread, greaterThan(0));
      final notice = (await driver.notifications.list()).first;
      expect(notice.bookingId, booking.id);
      expect(notice.forDriver, isTrue);
      await driver.notifications.markRead(notice.id);
      await driver.notifications.markAllRead();
      expect((await driver.notifications.check()).unread, 0);

      await expectLater(driver.rides.startRide(id), _apiError('too_early'));
      final cancelled = await driver.rides.cancelRide(id, 'Live check done');
      expect(cancelled.status, 'CANCELLED');
      expect(cancelled.cancellationReason, 'Live check done');
      expect((await passenger.bookings.mine(booking.id)).status, 'CANCELLED');

      await driver.auth.logout();
      expect(await driver.auth.hasSession, isFalse);
    },
    skip: _server.isEmpty ? 'Needs a running backend (see top of file).' : null,
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
