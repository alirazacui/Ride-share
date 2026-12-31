import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/features/bookings/data/booking.dart';
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/maps/data/geo_service.dart';
import 'package:rideshare_frontend/features/rides/data/ride.dart';
import 'package:rideshare_frontend/features/rides/data/rides_repository.dart';
import 'package:rideshare_frontend/features/rides/presentation/create/route_map_screen.dart';
import 'package:rideshare_frontend/features/rides/presentation/mine/edit_ride_screen.dart';
import 'package:rideshare_frontend/features/rides/presentation/mine/manage_ride_screen.dart';
import 'package:rideshare_frontend/features/rides/presentation/my_rides_tab.dart';

import 'package:rideshare_frontend/features/tracking/live_tracker.dart';
import 'package:rideshare_frontend/features/tracking/presentation/live_ride_screen.dart';

import 'fakes.dart';

class _Rides extends FakeRidesRepository {
  Map<String, dynamic> json = {
    ...fixtureRideJson().first,
    'status': 'SCHEDULED',
    'pending_requests': 1,
    'departure_time': DateTime.now()
        .add(const Duration(minutes: 20))
        .toUtc()
        .toIso8601String(),
  };
  final calls = <String>[];
  Map<String, dynamic>? changes;

  @override
  Future<RidePage> myRides({required bool past, int page = 1}) async {
    calls.add('list:$past');
    return RidePage(
      rides: past ? const [] : [Ride.fromJson(json)],
      total: 1,
      hasMore: false,
    );
  }

  @override
  Future<Ride> myRide(int id) async => Ride.fromJson(json);

  @override
  Future<Ride> startRide(int id) async {
    calls.add('start');
    json = {...json, 'status': 'IN_PROGRESS'};
    return Ride.fromJson(json);
  }

  @override
  Future<Ride> cancelRide(
    int id,
    String reason, {
    bool laterToo = false,
  }) async {
    calls.add('cancel:$reason:$laterToo');
    json = {...json, 'status': 'CANCELLED'};
    return Ride.fromJson(json);
  }

  @override
  Future<Ride> updateRide(int id, Map<String, dynamic> changes) async {
    this.changes = changes;
    json = {...json, ...changes};
    return Ride.fromJson(json);
  }
}

class _Bookings extends FakeBookingsRepository {
  bool nobody = false;

  @override
  Future<BookingPage> myBookings({required bool past, int page = 1}) async =>
      BookingPage(
        bookings: past
            ? const []
            : [Booking.fromJson(current, asDriver: false)],
        hasMore: false,
      );

  @override
  Future<List<Booking>> requestsForRide(int tripId) async =>
      nobody ? const [] : [Booking.fromJson(current, asDriver: true)];
}

/// Road routing that answers slowly.
class _SlowGeo extends GeoService {
  @override
  Future<Place> reverse(LatLng point) async =>
      Place(name: 'Place', address: '', position: point);

  @override
  Future<RoadRoute?> route(List<LatLng> points) async {
    await Future<void>.delayed(const Duration(seconds: 2));
    return RoadRoute(points: points, distanceKm: 10, durationMinutes: 25);
  }
}

void main() {
  setUp(() {
    LiveRideScreen.showTiles = false;
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<(_Rides, _Bookings)> pump(
    WidgetTester tester,
    Widget screen, {
    bool nobody = false,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final rides = _Rides();
    final bookings = _Bookings()..nobody = nobody;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<RidesRepository>.value(value: rides),
          Provider<BookingsRepository>.value(value: bookings),
          ChangeNotifierProvider(
            create: (_) => LiveTracker(FakeLiveRepository(), NoLocation()),
          ),
          Provider<GeoService>.value(value: _SlowGeo()),
        ],
        child: MaterialApp(theme: AppTheme.light, home: screen),
      ),
    );
    await settle(tester);
    return (rides, bookings);
  }

  testWidgets('lists booked and offered rides, and opens a ride', (
    tester,
  ) async {
    await pump(tester, const MyRidesTab());
    expect(find.textContaining('With Hamza Tariq'), findsOneWidget);
    expect(find.text('Waiting for reply'), findsOneWidget);

    await tester.tap(find.text('Offered by me'));
    await settle(tester);
    expect(find.text('1 new request'), findsOneWidget);

    await tester.tap(find.text('1 new request'));
    await settle(tester);
    expect(find.byType(ManageRideScreen), findsOneWidget);

    await tester.pageBack();
    await settle(tester);
    await tester.tap(find.text('Past'));
    await settle(tester);
    expect(find.text('Nothing here yet'), findsOneWidget);
  });

  testWidgets('driver accepts a request, then enters the pickup code', (
    tester,
  ) async {
    final (rides, bookings) = await pump(
      tester,
      const ManageRideScreen(rideId: 1),
    );
    expect(find.text('Sara Khan'), findsOneWidget);
    expect(find.text('Edit'), findsNothing); // somebody asked for a seat

    await tester.tap(find.text('Accept'));
    await settle(tester);
    expect(bookings.calls, contains('accept'));
    expect(find.text('Passengers'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await settle(tester);
    expect(find.text('03001234567'), findsOneWidget);

    // Not started by a button: the passenger's code starts it.
    expect(find.text('Start ride'), findsNothing);
    bookings.current = {
      ...bookings.current,
      'trip': {
        ...bookings.current['trip'] as Map<String, dynamic>,
        'departure_time': DateTime.now()
            .add(const Duration(minutes: 20))
            .toUtc()
            .toIso8601String(),
      },
    };
    await tester.drag(find.byType(ListView), const Offset(0, 600));
    await settle(tester);
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1200);
    await settle(tester, frames: 20);
    await settle(tester, frames: 50); // the "accepted" message leaves
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await settle(tester);
    await tester.tap(find.text('Enter pickup code'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), '482913');
    rides.json = {...rides.json, 'status': 'IN_PROGRESS'};
    await tester.tap(find.text('Confirm'));
    await settle(tester);
    expect(bookings.calls, contains('verify:482913'));
    // Everyone is in: the map opens by itself.
    expect(find.byType(LiveRideScreen), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    expect(find.text('On board'), findsOneWidget);
    expect(find.text('Complete ride'), findsOneWidget);
    expect(find.text('03001234567'), findsOneWidget);

    // She gets off; the ride itself goes on.
    await settle(tester, frames: 50); // the "on board" message leaves
    await tester.tap(find.text('Dropped off'));
    await settle(tester);
    await tester.tap(find.text('Yes, dropped off'));
    await settle(tester);
    expect(bookings.calls.last, 'reached');
    expect(find.text('Not paid yet'), findsOneWidget);
    expect(find.text('Show my QR'), findsOneWidget);
    expect(find.text('Complete ride'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await settle(tester);
    expect(find.text('Open live map'), findsOneWidget);
  });

  testWidgets('cancelling warns about the pause and asks about later days', (
    tester,
  ) async {
    final (rides, _) = await pump(tester, const ManageRideScreen(rideId: 1));
    rides.json = {
      ...rides.json,
      'series': 'x',
      'later_in_series': 2,
      'cancel_pause_hours': 72,
    };
    await tester.scrollUntilVisible(
      find.text('Cancel ride'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Cancel ride'));
    await settle(tester);
    await tester.tap(find.text('Cancel this and 2 later rides'));
    await settle(tester);
    expect(find.textContaining('72 hours'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Ill');
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel ride'));
    await settle(tester);
    expect(rides.calls, contains('cancel:Ill:true'));
  });

  testWidgets('a ride without bookings can be edited', (tester) async {
    final (rides, _) = await pump(
      tester,
      const ManageRideScreen(rideId: 1),
      nobody: true,
    );
    await tester.tap(find.text('Edit'));
    await settle(tester);
    expect(find.byType(EditRideScreen), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '95');
    await tester.tap(find.text('Save changes'));
    await settle(tester);
    expect(rides.changes, {'fare_per_seat': 95}); // only what changed
    expect(find.text('Rs. 95'), findsOneWidget);
  });

  testWidgets('cannot continue until the road distance is known', (
    tester,
  ) async {
    RouteMapScreen.showTiles = false;
    await pump(tester, const RouteMapScreen());
    await tester.tapAt(const Offset(150, 250));
    await settle(tester);
    await tester.tapAt(const Offset(300, 350));
    await settle(tester, frames: 8);

    bool enabled() =>
        tester
            .widget<ButtonStyleButton>(
              find.byWidgetPredicate((w) => w is FilledButton),
            )
            .onPressed !=
        null;
    expect(enabled(), isFalse);
    await settle(tester, frames: 25);
    expect(enabled(), isTrue);
  });
}
