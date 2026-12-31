import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/features/assistant/data/assistant_repository.dart';
import 'package:rideshare_frontend/features/assistant/presentation/assistant_screen.dart';
import 'package:rideshare_frontend/features/assistant/ride_chat.dart';
import 'package:rideshare_frontend/features/maps/data/geo_service.dart';
import 'package:rideshare_frontend/features/rides/data/driver_analytics.dart';
import 'package:rideshare_frontend/features/rides/data/rides_repository.dart';
import 'package:rideshare_frontend/features/rides/presentation/create/route_map_screen.dart';
import 'package:rideshare_frontend/features/rides/presentation/mine/analytics_screen.dart';
import 'package:rideshare_frontend/features/saved/data/saved_repository.dart';
import 'package:rideshare_frontend/features/saved/presentation/safe_places_screen.dart';
import 'package:rideshare_frontend/features/saved/presentation/saved_routes_screen.dart';

import 'fakes.dart';

class _Saved extends SavedRepository {
  _Saved() : super(ApiClient(TokenStorage()));

  final calls = <String>[];
  final saved = <SavedRoute>[
    const SavedRoute(
      id: 1,
      name: 'University',
      fromName: 'Thokar',
      from: LatLng(31.47, 74.24),
      toName: 'Liberty',
      to: LatLng(31.51, 74.34),
      hour: 8,
      minute: 5,
      days: {0, 2},
    ),
  ];

  @override
  Future<List<SavedRoute>> routes() async => [...saved];

  @override
  Future<void> saveRoute(SavedRoute route) async => calls.add(
    '${route.id}|${route.toJson()['leave_at']}|${route.toJson()['days']}|'
    '${route.name}|${route.fromName}>${route.toName}',
  );

  @override
  Future<void> setAlerts(int id, bool on) async => calls.add('$id:$on');

  @override
  Future<List<SafePlace>> places() async => const [
    SafePlace(
      id: 3,
      name: 'Home',
      address: 'Johar Town, Lahore',
      position: LatLng(31.47, 74.27),
    ),
  ];

  @override
  Future<void> addPlace(SafePlace place) async =>
      calls.add('${place.name}@${place.toJson()['latitude']}');

  @override
  Future<void> deletePlace(int id) async => calls.add('delete $id');
}

class _Geo extends GeoService {
  _Geo() : super(Dio());

  @override
  Future<List<Place>> search(String query) async => query.contains('zzz')
      ? const []
      : [
          Place(
            name: query,
            address: '$query, Lahore',
            position: LatLng(31.4 + query.length / 100, 74.3),
          ),
        ];

  @override
  Future<Place> reverse(LatLng point) async =>
      Place(name: 'Tapped', address: 'Tapped, Lahore', position: point);

  @override
  Future<RoadRoute?> route(List<LatLng> points) async => null;
}

class _Rides extends FakeRidesRepository {
  int finished = 5;

  @override
  Future<DriverAnalytics> analytics() async => DriverAnalytics.fromJson({
    'rides': finished,
    'cancelled': 1,
    'passengers': 9,
    'km': 120,
    'earned': 1500,
    'per_ride': 300,
    'seats_filled_percent': 60,
    'co2_saved_kg': 14,
    'weekdays': [3, 1, 0, 0, 1, 0, 0],
    'routes': [
      {
        'from': 'Thokar',
        'to': 'Liberty',
        'rides': 4,
        'passengers': 8,
        'earned': 1200,
        'km': 14.2,
        'last': '2026-12-20T08:00:00+05:00',
        'line': [
          [31.47, 74.24],
          [31.51, 74.34],
        ],
      },
    ],
  });
}

class _Assistant extends AssistantRepository {
  _Assistant() : super(ApiClient(TokenStorage()));

  RideWish wish = const RideWish();
  RideWish next = const RideWish();

  @override
  Future<List<String>> suggestions() async => ['Create a ride for me'];

  @override
  Future<AssistantAnswer> ask(String text) async => AssistantAnswer(
    id: 1,
    text: 'I will help you with that.',
    screen: 'create',
    suggestions: const [],
    ride: wish,
  );

  @override
  Future<RideWish> rideDetails(String text) async => next;
}

void main() {
  late _Saved saved;
  late _Rides rides;
  late _Assistant assistant;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    RouteMapScreen.showTiles = false;
    saved = _Saved();
    rides = _Rides();
    assistant = _Assistant();
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<SavedRepository>.value(value: saved),
          Provider<RidesRepository>.value(value: rides),
          Provider<AssistantRepository>.value(value: assistant),
          Provider<GeoService>.value(value: _Geo()),
        ],
        child: MaterialApp(theme: AppTheme.light, home: home),
      ),
    );
    await settle(tester, frames: 20);
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await settle(tester, frames: 20);
  }

  testWidgets('a saved route: alerts, days and time', (tester) async {
    await pump(tester, const SavedRoutesScreen());
    expect(find.text('Mon, Wed, 8:05 AM'), findsOneWidget);
    await tap(tester, find.byType(Switch));
    expect(saved.calls, ['1:false']);

    await tap(tester, find.text('University'));
    await tap(tester, find.text('Mon'));
    await tap(tester, find.text('Sun'));
    await tap(tester, find.byTooltip('Any time'));
    await tap(tester, find.text('Save route'));
    expect(saved.calls.last, '1|null|[2, 6]|University|Thokar>Liberty');
    expect(find.byType(SavedRouteForm), findsNothing);
  });

  testWidgets('a new route comes from two points on the map', (tester) async {
    await pump(tester, const SavedRoutesScreen());
    await tap(tester, find.text('Add a route'));
    expect(find.text('Tap where you start.'), findsOneWidget);
    await tester.tapAt(const Offset(120, 300));
    await settle(tester, frames: 20);
    await tester.tapAt(const Offset(260, 340));
    await settle(tester, frames: 20);
    await tap(tester, find.text('Use this route'));
    await tap(tester, find.text('Save route'));
    expect(find.textContaining('Give your route a name'), findsOneWidget);
    await tap(tester, find.text('Office'));
    await tap(tester, find.text('Save route'));
    expect(saved.calls, ['null|null|[]|Office|Tapped>Tapped']);
  });

  testWidgets('a safe place is one point, and can be deleted', (tester) async {
    await pump(tester, const SafePlacesScreen());
    expect(find.text('Johar Town, Lahore'), findsOneWidget);
    await tap(tester, find.byTooltip('Delete place'));
    expect(saved.calls, ['delete 3']);
    await tap(tester, find.text('Add a place'));
    await tester.tapAt(const Offset(120, 300));
    await settle(tester, frames: 20);
    await tester.tapAt(const Offset(200, 300)); // moves it, adds no second one
    await settle(tester, frames: 20);
    await tap(tester, find.text('Use this place'));
    await tester.enterText(find.byType(TextField).last, 'Uni');
    await tap(tester, find.text('Save'));
    expect(saved.calls.last, startsWith('Uni@31.'));
  });

  testWidgets('driving statistics', (tester) async {
    await pump(tester, const AnalyticsScreen());
    await settle(tester, frames: 20);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('Rs. 1,500 earned'), findsOneWidget);
    expect(find.text('60%'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await settle(tester, frames: 20);
    expect(find.text('Thokar → Liberty'), findsOneWidget);
    expect(find.text('4×'), findsOneWidget);
    expect(tester.takeException(), isNull);

    rides.finished = 0;
    await tester.pumpWidget(const SizedBox());
    await pump(tester, const AnalyticsScreen());
    expect(find.text('No finished rides yet'), findsOneWidget);
  });

  testWidgets('the assistant asks for what is missing', (tester) async {
    await pump(tester, const AssistantScreen());
    Future<void> say(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await settle(tester, frames: 20);
    }

    assistant.wish = const RideWish(from: 'Thokar', to: 'Liberty Market');
    await tap(tester, find.text('Create a ride for me'));
    expect(find.text('Which one do you start from?'), findsOneWidget);
    await tap(tester, find.text('Thokar, Lahore'));
    await tap(tester, find.text('Liberty Market, Lahore'));
    expect(find.textContaining('When do you leave?'), findsOneWidget);
    await say('blah');
    expect(find.textContaining('did not understand the time'), findsOneWidget);
    assistant.next = RideWish(departure: DateTime(2027, 1, 5, 8));
    await say('5 january 8 am');
    await tap(tester, find.text('3'));
    expect(find.text('Thokar → Liberty Market'), findsOneWidget);
    expect(find.text('3 seats'), findsOneWidget);
    expect(find.text('Check and post'), findsOneWidget);
  });

  test('a ride chat can be stopped and survives unknown places', () async {
    final chat = RideChat(assistant, _Geo());
    expect((await chat.start(const RideWish())).text, contains('Where do you'));
    final lost = await chat.answer('zzz');
    expect(lost.text, contains('could not find "zzz"'));
    expect((await chat.answer('Stop')).over, isTrue);
    expect((await RideChat(assistant, _Geo()).answer('رہنے دو')).over, isTrue);
  });
}
