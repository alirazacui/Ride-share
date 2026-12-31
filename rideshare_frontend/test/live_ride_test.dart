import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/core/utils/location_service.dart';
import 'package:rideshare_frontend/features/maps/data/geo_service.dart';
import 'package:rideshare_frontend/features/tracking/live_tracker.dart';
import 'package:rideshare_frontend/features/tracking/presentation/live_ride_screen.dart';

import 'fakes.dart';

class _Roads extends GeoService {
  int asked = 0;
  @override
  Future<RoadRoute?> route(List<LatLng> points) async {
    asked++;
    return RoadRoute(points: points, distanceKm: 1, durationMinutes: 2);
  }
}

Finder marker(String label) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == label,
);

void main() {
  setUp(() => LiveRideScreen.showTiles = false);

  Future<(FakeLiveRepository, LiveTracker, _Roads)> pump(
    WidgetTester tester, {
    LocationService? location,
    void Function(Map<String, dynamic>)? change,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = FakeLiveRepository(), roads = _Roads();
    change?.call(repo.json);
    final tracker = LiveTracker(repo, location ?? FixedLocation());
    addTearDown(tracker.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: tracker),
          Provider<GeoService>.value(value: roads),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const LiveRideScreen(tripId: 3),
        ),
      ),
    );
    await settle(tester);
    return (repo, tracker, roads);
  }

  testWidgets('passenger sees how far the driver is and shares a location', (
    tester,
  ) async {
    final (repo, tracker, roads) = await pump(tester);
    expect(find.text('Hamza is 11 min away'), findsOneWidget);
    expect(marker('The car'), findsOneWidget);
    expect(marker('You'), findsOneWidget);
    expect(repo.calls, contains('send'));

    // The map does not move for every position, only near the edge.
    final camera = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .camera;
    final center = camera.center;
    (repo.json['driver'] as Map)['location'] = {
      'latitude': 31.483,
      'longitude': 74.286,
      'seconds_ago': 1,
    };
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    LatLng now() => tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .camera
        .center;
    expect(now(), center);
    (repo.json['driver'] as Map)['location'] = {
      'latitude': 31.40,
      'longitude': 74.20,
      'seconds_ago': 1,
    };
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(now(), isNot(center));

    // Standing still does not ask for the same road again and again.
    await tester.pump(const Duration(seconds: 11));
    await settle(tester);
    expect(roads.asked, 1);

    (repo.json['driver'] as Map)['location'] = {
      'latitude': 31.504,
      'longitude': 74.331,
      'seconds_ago': 1,
    };
    repo.json = {...repo.json, 'distance_km': 0.02, 'eta_minutes': 0};
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text('Hamza is here'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await settle(tester);
    expect(repo.calls, contains('stop'));
    expect(tracker.isSharing, isFalse);
    repo.calls.clear();
    await tester.pump(const Duration(seconds: 6));
    expect(repo.calls, ['look']); // still sees the driver, sends nothing
  });

  testWidgets('family link is made, copied and stopped', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async {
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final (repo, _, _) = await pump(tester);
    await tester.tap(find.text('Share with family'));
    await settle(tester);
    await tester.tap(find.text('Create link'));
    await settle(tester);
    expect(find.text('Send on WhatsApp'), findsOneWidget);
    await tester.tap(find.text('Copy link'));
    await settle(tester);
    expect(find.text('Copied'), findsOneWidget);
    await tester.tap(find.text('Stop this link'));
    await settle(tester);
    expect(repo.link, isNull);
    expect(find.text('Create link'), findsOneWidget);
  });

  testWidgets('driver is told whom to pick up next', (tester) async {
    await pump(tester, change: (json) => json['role'] = 'driver');
    expect(find.text('Pick up Sara'), findsOneWidget);
    expect(marker('Sara Khan is waiting'), findsOneWidget);
    expect(find.text('Enter code'), findsOneWidget);
    expect(find.byTooltip('Call Sara'), findsOneWidget);
  });

  testWidgets('works without GPS and closes when the ride is over', (
    tester,
  ) async {
    final (repo, tracker, _) = await pump(tester, location: NoLocation());
    expect(find.textContaining('Turn on GPS'), findsOneWidget);
    expect(find.text('Hamza is 11 min away'), findsOneWidget);
    repo.over = true;
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text('This ride is not live any more'), findsOneWidget);
    expect(tracker.isSharing, isFalse);
    repo.calls.clear();
    await tester.pump(const Duration(seconds: 20));
    expect(repo.calls, isEmpty);
  });
}
