import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/core/utils/location_service.dart';
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/bookings/presentation/booking_screen.dart';
import 'package:rideshare_frontend/features/maps/data/geo_service.dart';
import 'package:rideshare_frontend/features/notifications/data/notifications_repository.dart';
import 'package:rideshare_frontend/features/notifications/notifications_controller.dart';
import 'package:rideshare_frontend/features/notifications/presentation/notification_banner.dart';
import 'package:rideshare_frontend/features/safety/data/safety_repository.dart';
import 'package:rideshare_frontend/features/safety/presentation/sos_screen.dart';

import 'package:rideshare_frontend/features/tracking/live_tracker.dart';
import 'package:rideshare_frontend/features/tracking/presentation/live_ride_screen.dart';

import 'fakes.dart';

AppNotification _notice(int id) => AppNotification.fromJson({
  'id': id,
  'title': 'Ride started',
  'message': 'Have a safe trip.',
  'notification_type': 'RIDE',
  'data': <String, dynamic>{},
  'is_read': false,
  'created_at': DateTime.now().toUtc().toIso8601String(),
});

class _Inbox extends FakeNotificationsRepository {
  List<AppNotification> items = [_notice(1)];

  @override
  Future<List<AppNotification>> list() async => items;
  @override
  Future<({int unread, int newest})> check() async =>
      (unread: items.length, newest: items.isEmpty ? 0 : items.first.id);
}

class _NoRoads extends GeoService {
  @override
  Future<RoadRoute?> route(List<LatLng> points) async => null;
}

void main() {
  setUp(() {
    LiveRideScreen.showTiles = false;
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<(FakeSafetyRepository, FakeBookingsRepository)> pump(
    WidgetTester tester,
    Widget screen,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final safety = FakeSafetyRepository();
    final bookings = FakeBookingsRepository();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<SafetyRepository>.value(value: safety),
          Provider<BookingsRepository>.value(value: bookings),
          ChangeNotifierProvider(
            create: (_) => LiveTracker(FakeLiveRepository(), NoLocation()),
          ),
          Provider<GeoService>.value(value: _NoRoads()),
          Provider<LocationService>.value(value: NoLocation()),
        ],
        child: MaterialApp(theme: AppTheme.light, home: screen),
      ),
    );
    await settle(tester);
    return (safety, bookings);
  }

  testWidgets('SOS: can be stopped, works without GPS, and can be closed', (
    tester,
  ) async {
    final (safety, _) = await pump(tester, const SosScreen());
    expect(find.text('Add an emergency contact'), findsOneWidget);

    // Pressed by mistake.
    await tester.tap(find.byKey(const Key('sos-button')));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('sos-button')));
    await tester.pump(const Duration(seconds: 5));
    expect(safety.calls, isEmpty);

    await tester.tap(find.byKey(const Key('sos-button')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle(tester);
    expect(safety.calls, ['sos']);
    expect(find.text('Your SOS has been sent'), findsOneWidget);
    expect(find.textContaining('Location not found yet'), findsOneWidget);

    // Who is the problem? Only the admins see it.
    await tester.scrollUntilVisible(
      find.text('The driver'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await settle(tester, frames: 3);
    await tester.tap(find.text('The driver'));
    await settle(tester);
    expect(safety.calls.last, 'problem:DRIVER');

    await tester.tap(find.text('I am safe now'));
    await settle(tester);
    await tester.tap(find.text('Yes, I am safe'));
    await settle(tester);
    expect(safety.calls, ['sos', 'problem:DRIVER', 'safe']);
    expect(find.text('Your SOS has been sent'), findsNothing);
  });

  testWidgets('SOS: adding the emergency contact', (tester) async {
    final (safety, _) = await pump(tester, const SosScreen());
    await tester.tap(find.text('Add an emergency contact'));
    await settle(tester);
    await tester.tap(find.text('Save contact'));
    await settle(tester);
    expect(find.text('Please enter their name'), findsOneWidget);
    final fields = find.byType(TextFormField);
    for (final (i, text) in [
      'Bilal Khan',
      'Brother',
      '03217654321',
      'bilal@example.com',
    ].indexed) {
      await tester.enterText(fields.at(i), text);
    }
    await tester.tap(find.text('Save contact'));
    await settle(tester);
    expect(safety.saved?.phone, '03217654321');
    expect(find.text('Bilal Khan (Brother)'), findsOneWidget);
  });

  testWidgets('passenger gets a pickup code only near departure', (
    tester,
  ) async {
    final (_, bookings) = await pump(tester, const SizedBox());
    Future<void> open(int minutes) async {
      final json = bookingJson(status: 'ACCEPTED', waitingFor: null);
      (json['trip'] as Map)['departure_time'] = DateTime.now()
          .add(Duration(minutes: minutes))
          .toUtc()
          .toIso8601String();
      bookings.current = json;
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  const BookingScreen(bookingId: 1, asDriver: false),
            ),
          );
      await settle(tester);
    }

    await open(90);
    expect(find.textContaining('Opens '), findsOneWidget);
    expect(find.text('Get pickup code'), findsNothing);

    await open(20);
    await tester.tap(find.text('Get pickup code'));
    await settle(tester);
    expect(find.text('482 913'), findsOneWidget);

    // The driver entered it: the code goes away by itself.
    bookings.current = {...bookings.current, 'status': 'IN_PROGRESS'};
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text('482 913'), findsNothing);
    expect(find.byType(LiveRideScreen), findsOneWidget);
  });

  testWidgets('the banner is small, opens on tap and leaves by itself', (
    tester,
  ) async {
    var opened = 0, gone = 0;
    await pump(
      tester,
      Stack(
        children: [
          NotificationBanner(
            notification: _notice(1),
            onTap: () => opened++,
            onGone: () => gone++,
          ),
        ],
      ),
    );
    final box = find.descendant(
      of: find.byType(NotificationBanner),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(box).height, lessThan(120));
    await tester.tap(find.text('Ride started'));
    expect((opened, gone), (1, 1));
    await tester.pump(const Duration(seconds: 7));
    await settle(tester);
    expect(gone, 2);
  });

  test('only notifications that arrive later raise a banner', () async {
    final inbox = _Inbox();
    final controller = NotificationsController(inbox);
    final shown = <int>[];
    controller.arrivals.listen((n) => shown.add(n.id));
    await controller.refresh();
    await controller.refresh();
    expect(shown, isEmpty);
    inbox.items = [_notice(2), _notice(1)];
    await controller.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(shown, [2]);
    // A new chat message replaces the notice of the last one: same count.
    inbox.items = [_notice(3), _notice(1)];
    await controller.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(shown, [2, 3]);
    controller.dispose();
  });
}
