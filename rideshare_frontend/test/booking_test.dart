import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/geo/route_projector.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/features/auth/auth_controller.dart';
import 'package:rideshare_frontend/features/auth/data/app_user.dart';
import 'package:rideshare_frontend/features/auth/data/auth_repository.dart';
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/bookings/presentation/booking_screen.dart';
import 'package:rideshare_frontend/features/maps/data/geo_service.dart';
import 'package:rideshare_frontend/features/rides/data/rides_repository.dart';
import 'package:rideshare_frontend/features/rides/presentation/ride_detail_screen.dart';

import 'fakes.dart';

class _Auth extends AuthRepository {
  _Auth() : super(ApiClient(TokenStorage()), TokenStorage());

  @override
  Future<AppUser> login({
    required String email,
    required String password,
    bool keepSignedIn = true,
  }) async => AppUser.fromJson({
    'id': 99,
    'email': 's@x.com',
    'first_name': 'Sara',
    'gender': 'FEMALE',
    'status': 'VERIFIED',
    'can_book': true,
  });
}

Future<(FakeBookingsRepository, FakeRidesRepository)> pump(
  WidgetTester tester,
  Widget screen,
) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  final auth = AuthController(_Auth());
  await auth.login('a', 'b');
  final bookings = FakeBookingsRepository();
  final rides = FakeRidesRepository();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: auth),
        Provider<RidesRepository>.value(value: rides),
        Provider<BookingsRepository>.value(value: bookings),
        Provider<GeoService>.value(value: GeoService()),
      ],
      child: MaterialApp(theme: AppTheme.light, home: screen),
    ),
  );
  await settle(tester);
  return (bookings, rides);
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    RideDetailScreen.showTiles = false;
  });

  test('route projector snaps to the line and measures along it', () {
    final projector = RouteProjector(const [
      LatLng(31.4697, 74.2405),
      LatLng(31.4834, 74.3220),
      LatLng(31.5100, 74.3440),
    ]);
    final near = projector.snap(const LatLng(31.476, 74.28));
    expect(near.offRouteKm, lessThan(0.1));
    expect(near.kmAlong, closeTo(3.81, 0.05)); // same as the backend
    final far = projector.snap(const LatLng(31.60, 74.40));
    expect(far.offRouteKm, greaterThan(5));
    expect(projector.slice(2, 6).length, greaterThanOrEqualTo(2));
  });

  testWidgets('choose a pickup stop, fare updates, request booking', (
    tester,
  ) async {
    final ride = fixtureRides().firstWhere(
      (r) => r.driver.fullName == 'Hamza Tariq',
    );
    final (bookings, _) = await pump(tester, RideDetailScreen(ride: ride));

    // Whole route by default: full fare.
    expect(find.text('Rs. ${ride.farePerSeat}'), findsOneWidget);

    // Pick "Kalma Chowk" as pickup (pickup is the active field first).
    await tester.tap(find.widgetWithText(ActionChip, 'Kalma Chowk'));
    await settle(tester);
    expect(find.text('Kalma Chowk'), findsWidgets);
    expect(find.text('Rs. ${ride.farePerSeat}'), findsNothing); // cheaper now

    await tester.tap(find.textContaining('Request booking'));
    await settle(tester);

    final sent = bookings.lastRequest!;
    expect(sent.pickup.name, 'Kalma Chowk');
    expect(sent.pickup.stopId, isNotNull);
    expect(sent.women, 1); // female passenger
    expect(sent.offer, isNull);
    expect(find.byType(BookingScreen), findsOneWidget);
    expect(find.text('Request sent!'), findsOneWidget);
  });

  testWidgets('driver accepts a request with a fare offer', (tester) async {
    final (bookings, _) = await pump(
      tester,
      const BookingScreen(bookingId: 1, asDriver: true),
    );
    bookings.current = bookingJson(
      fare: 150,
      offers: [
        {
          'made_by': 'PASSENGER',
          'fare_per_seat': 150,
          'created_at': DateTime.now().toIso8601String(),
        },
      ],
    );
    await tester.tap(find.byTooltip('Refresh'));
    await settle(tester);

    expect(find.text('Your reply is needed'), findsOneWidget);
    expect(find.text('Counter'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);

    await tester.tap(find.textContaining('Accept •'));
    await settle(tester);
    expect(bookings.calls, contains('accept'));
    expect(find.text('Booking confirmed'), findsOneWidget);
    expect(
      find.text('03001234567'),
      findsOneWidget,
    ); // phone shared after acceptance
  });

  testWidgets('driver counters a fare offer', (tester) async {
    final (bookings, _) = await pump(
      tester,
      const BookingScreen(bookingId: 1, asDriver: true),
    );
    await tester.tap(find.text('Counter'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, '170');
    await tester.tap(find.text('Send offer'));
    await settle(tester);
    expect(bookings.calls, contains('counter:170'));
    expect(find.text('Waiting for a reply'), findsOneWidget);
  });
}
