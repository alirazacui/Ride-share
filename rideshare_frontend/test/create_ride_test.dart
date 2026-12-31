import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/features/auth/auth_controller.dart';
import 'package:rideshare_frontend/features/auth/data/app_user.dart';
import 'package:rideshare_frontend/features/auth/data/auth_repository.dart';
import 'package:rideshare_frontend/features/maps/data/geo_service.dart';
import 'package:rideshare_frontend/features/rides/data/rides_repository.dart';
import 'package:rideshare_frontend/features/rides/presentation/create/ride_details_screen.dart';
import 'package:rideshare_frontend/features/rides/presentation/create/route_map_screen.dart';
import 'package:rideshare_frontend/features/vehicles/data/vehicle.dart';
import 'package:rideshare_frontend/features/vehicles/data/vehicles_repository.dart';

import 'fakes.dart';

class FakeGeo extends GeoService {
  int _n = 0;

  @override
  Future<Place> reverse(LatLng point) async =>
      Place(name: 'Place ${++_n}', address: 'Lahore', position: point);

  @override
  Future<RoadRoute?> route(List<LatLng> points) async =>
      RoadRoute(points: points, distanceKm: 10, durationMinutes: 25);

  @override
  Future<List<Place>> search(String query) async => const [];
}

class FakeVehicles extends VehiclesRepository {
  FakeVehicles() : super(ApiClient(TokenStorage()));

  @override
  Future<List<Vehicle>> myVehicles() async => [
    Vehicle.fromJson({
      'id': 7,
      'company': 'Honda',
      'model_name': 'City',
      'plate_number': 'LEA-1',
      'vehicle_type': 'FW',
      'seats': 5,
      'passenger_seats': 4,
      'fuel_type': 'PETROL',
      'status': 'VERIFIED',
    }),
    Vehicle.fromJson({
      'id': 8,
      'company': 'Suzuki',
      'model_name': 'Bolan',
      'plate_number': 'LEB-2',
      'vehicle_type': 'VAN',
      'seats': 8,
      'passenger_seats': 7,
      'fuel_type': 'PETROL',
      'status': 'PENDING',
    }),
  ];
}

class FakeRides extends FakeRidesRepository {
  NewRide? posted;

  @override
  Future<FareEstimate> fareEstimate({
    required int vehicleId,
    required List<StopInput> stops,
    List<List<double>> geometry = const [],
  }) async => FareEstimate.fromJson({
    'total_distance_km': 10.0,
    'estimated_duration_minutes': 25,
    'suggested_fare_per_seat': 60,
    'max_passenger_seats': 4,
    // One distance per stop, evenly spread over 10 km (like the backend).
    'stop_distances_km': [
      for (var i = 0; i < stops.length; i++) 10.0 * i / (stops.length - 1),
    ],
    'breakdown': {
      'distance_km': 10,
      'km_per_litre': 13,
      'fuel_price_per_litre': 300,
      'fuel_factor': 1.0,
      'trip_fuel_cost': 231,
      'wear_and_tear_percent': 20,
      'trip_cost': 277,
      'vehicle_seats': 5,
      'per_seat': 60,
      'min_fare': 50,
      'max_fare': 300,
    },
  });

  @override
  Future<int> createRide(NewRide ride) async {
    posted = ride;
    return 1;
  }
}

class AuthForTests extends AuthRepository {
  AuthForTests() : super(ApiClient(TokenStorage()), TokenStorage());

  @override
  Future<AppUser> login({
    required String email,
    required String password,
    bool keepSignedIn = true,
  }) async => AppUser.fromJson({
    'id': 1,
    'email': 'd@x.com',
    'first_name': 'Ayesha',
    'gender': 'FEMALE',
    'status': 'VERIFIED',
    'driver_status': 'VERIFIED',
    'can_book': true,
    'can_offer_rides': true,
  });
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    RouteMapScreen.showTiles = false;
  });

  testWidgets('pick points on the map, fill details, post', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final auth = AuthController(AuthForTests());
    await auth.login('a', 'b');
    final rides = FakeRides();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          Provider<GeoService>.value(value: FakeGeo()),
          Provider<VehiclesRepository>.value(value: FakeVehicles()),
          Provider<RidesRepository>.value(value: rides),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const RouteMapScreen(),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);

    // Need two points before "Next".
    expect(find.text('Add at least 2 points'), findsOneWidget);
    await tester.tapAt(const Offset(150, 250));
    await settle(tester);
    await tester.tapAt(const Offset(300, 400));
    await settle(tester, frames: 10); // reverse geocode + debounced route
    expect(find.text('Place 1'), findsOneWidget);
    expect(find.text('Place 2'), findsOneWidget);
    expect(find.text('10 km • 25 min'), findsOneWidget);

    await tester.tap(find.textContaining('Next: ride details'));
    await settle(tester);
    expect(find.byType(RideDetailsScreen), findsOneWidget);

    // The only verified vehicle is picked and the fare is calculated.
    expect(find.text('Honda City'), findsOneWidget);
    expect(find.text('Rs. 60'), findsOneWidget);
    expect(find.text('Women only'), findsOneWidget); // female driver
    expect(find.text('Men only'), findsNothing);

    // Departure is required.
    await tester.tap(find.text('Post ride'));
    await settle(tester);
    expect(find.text('Choose departure date and time'), findsOneWidget);

    await tester.tap(find.text('DATE'));
    await settle(tester);
    await tester.tap(find.text('OK'));
    await settle(tester);
    await tester.tap(find.text('TIME'));
    await settle(tester);
    await tester.tap(find.text('OK'));
    await settle(tester);

    // The same ride on more days.
    await tester.tap(find.text('Repeat this ride'));
    await settle(tester);
    expect(find.text('4 rides, all at the same time'), findsOneWidget);

    // Driver changes the fare and allows negotiation.
    await tester.scrollUntilVisible(
      find.widgetWithText(TextField, 'Your fare per seat (you can change it)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Your fare per seat (you can change it)'),
      '80',
    );
    final notes = find.byWidgetPredicate(
      (w) => w is TextField && w.maxLength == 300,
    );
    await tester.scrollUntilVisible(
      notes,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Allow fare negotiation'));
    await tester.enterText(notes, 'No smoking');
    await settle(tester);

    await tester.tap(find.text('Post ride'));
    await settle(tester);
    expect(find.text('Your 4 rides are live!'), findsOneWidget);

    final ride = rides.posted!;
    expect(ride.vehicleId, 7);
    expect(ride.stops.map((s) => s.name), ['Place 1', 'Place 2']);
    expect(ride.farePerSeat, 80);
    expect(ride.isNegotiable, isTrue);
    expect(ride.notes, 'No smoking');
    expect(ride.repeatDates, hasLength(3));
    expect(ride.toJson()['repeat_dates'], hasLength(3));
    expect(
      ride.departureTime.isAfter(
        DateTime.now().add(const Duration(minutes: 15)),
      ),
      isTrue,
    );

    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.text('open'), findsOneWidget); // back on the first screen
  });
}
