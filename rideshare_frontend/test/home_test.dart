import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/core/utils/location_service.dart';
import 'package:rideshare_frontend/features/auth/auth_controller.dart';
import 'package:rideshare_frontend/features/auth/data/app_user.dart';
import 'package:rideshare_frontend/features/auth/data/auth_repository.dart';
import 'package:rideshare_frontend/features/assistant/data/assistant_repository.dart';
import 'package:rideshare_frontend/features/assistant/presentation/assistant_screen.dart';
import 'package:rideshare_frontend/features/home/home_screen.dart';
import 'package:rideshare_frontend/features/rides/presentation/my_rides_tab.dart';
import 'package:rideshare_frontend/features/home/widgets/home_sections.dart';
import 'package:rideshare_frontend/features/home/widgets/ride_card.dart';
import 'package:rideshare_frontend/features/rides/presentation/ride_detail_screen.dart';
import 'package:rideshare_frontend/features/rides/data/rides_repository.dart';
import 'package:rideshare_frontend/features/vehicles/data/vehicles_repository.dart';
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/notifications/notifications_controller.dart';

import 'fakes.dart';

class _Auth extends AuthRepository {
  _Auth(this.json) : super(ApiClient(TokenStorage()), TokenStorage());
  final Map<String, dynamic> json;

  @override
  Future<AppUser> login({
    required String email,
    required String password,
    bool keepSignedIn = true,
  }) async => AppUser.fromJson(json);
}

class _NoAnswers extends AssistantRepository {
  _NoAnswers() : super(ApiClient(TokenStorage()));
}

Future<FakeRidesRepository> pumpHome(
  WidgetTester tester, {
  String status = 'INCOMPLETE',
  String gender = 'FEMALE',
  LocationService? location,
  FakeRidesRepository? repository,
}) async {
  tester.view.physicalSize = const Size(1080, 7000); // tall: build every card
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);

  final auth = AuthController(
    _Auth({
      'id': 99,
      'email': 'sara@example.com',
      'first_name': 'Sara',
      'status': status,
      'gender': gender,
      'can_book': status == 'VERIFIED',
    }),
  );
  await auth.login('x', 'y');
  final rides = repository ?? FakeRidesRepository();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: auth),
        Provider<RidesRepository>.value(value: rides),
        if (location != null) Provider<LocationService>.value(value: location),
        Provider<VehiclesRepository>.value(value: FakeVehiclesRepository()),
        Provider<BookingsRepository>.value(value: FakeBookingsRepository()),
        Provider<AssistantRepository>.value(value: _NoAnswers()),
        ChangeNotifierProvider(
          create: (_) => NotificationsController(FakeNotificationsRepository()),
        ),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const HomeScreen()),
    ),
  );
  await settle(tester);
  return rides;
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    MapPreviewCard.showTiles = false;
  });

  testWidgets('shows greeting, profile banner and the first rides', (
    tester,
  ) async {
    final rides = await pumpHome(tester);

    expect(find.text('As-salamu alaykum, Sara!'), findsOneWidget);
    expect(find.text('Complete your profile to book rides'), findsOneWidget);
    expect(find.text('Find a Shared Ride'), findsOneWidget);
    // Preview shows 3 cards, then "See all".
    expect(find.byType(RideCard), findsNWidgets(3));
    expect(find.text('See all ${rides.rides.length} rides'), findsOneWidget);
    expect(find.text('Hamza Tariq'), findsOneWidget);

    await tester.ensureVisible(
      find.text('See all ${rides.rides.length} rides'),
    );
    await tester.tap(find.text('See all ${rides.rides.length} rides'));
    await settle(tester);
    expect(find.text('See all ${rides.rides.length} rides'), findsNothing);
  });

  testWidgets('lists rides around the phone, or all of Pakistan', (
    tester,
  ) async {
    final rides = await pumpHome(
      tester,
      location: InMultan(),
      repository: FakeRidesRepository([]),
    );
    expect(rides.nears.last?.latitude, 30.2);
    expect(find.text('Rides near you'), findsOneWidget);
    await tester.tap(find.text('Show rides in all of Pakistan'));
    await settle(tester);
    expect(rides.nears.last, isNull);
    expect(find.text('Upcoming Shared Rides'), findsOneWidget);

    // A route search does not depend on where the phone is.
    await tester.tap(find.text('Near me'));
    await settle(tester);
    expect(rides.nears.last, isNotNull);
    await tester.enterText(find.byType(TextField).at(0), 'Karachi');
    await tester.tap(find.text('Explore Matching Carpools'));
    await settle(tester);
    expect(rides.nears.last, isNull);
  });

  testWidgets('without internet: skeleton, then the rides by themselves', (
    tester,
  ) async {
    final rides = FakeRidesRepository()..offline = true;
    await pumpHome(tester, repository: rides);
    expect(find.byType(RideCardSkeleton), findsWidgets);
    expect(find.byType(RideCard), findsNothing);
    expect(find.byType(LoadErrorCard), findsNothing);

    rides.offline = false;
    await settle(tester, frames: 60);
    expect(find.byType(RideCard), findsNWidgets(3));
    expect(find.byType(RideCardSkeleton), findsNothing);

    // Rides already on screen stay there.
    rides.offline = true;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
    await settle(tester, frames: 40);
    expect(find.byType(RideCard), findsNWidgets(3));
  });

  testWidgets('search and preference chips send the right query', (
    tester,
  ) async {
    final rides = await pumpHome(tester);

    await tester.enterText(find.byType(TextField).at(0), 'Johar Town');
    await tester.enterText(find.byType(TextField).at(1), 'Gulberg');
    await tester.tap(find.text('Explore Matching Carpools'));
    await settle(tester);
    expect(rides.queries.last.toParams(), {
      'from_q': 'Johar Town',
      'to_q': 'Gulberg',
    });
    expect(find.text('Matching your route'), findsOneWidget);

    await tester.tap(find.text('Women Only'));
    await settle(tester);
    expect(rides.queries.last.toParams()['gender_preference'], 'FEMALE_ONLY');
    expect(find.text('Women-only • Route match'), findsWidgets);
  });

  testWidgets(
    'Book Seat opens the ride; unverified users are asked to complete the profile',
    (tester) async {
      RideDetailScreen.showTiles = false;
      await pumpHome(tester);
      await tester.tap(find.text('Book Seat').first);
      await settle(tester);
      expect(find.byType(RideDetailScreen), findsOneWidget);
      await tester.tap(find.textContaining('Request booking'));
      await settle(tester);
      expect(find.text('Complete your profile to book'), findsOneWidget);
    },
  );

  testWidgets('Offer opens the become-a-driver checklist', (tester) async {
    await pumpHome(tester, status: 'VERIFIED');
    await tester.tap(find.text('Offer'));
    await settle(tester);
    expect(find.text('Become a driver'), findsOneWidget);
    expect(find.text('Add driving license'), findsOneWidget);
  });

  testWidgets('the robot in the bar opens the assistant, and comes back', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(find.text('Driving alone to work?'), findsNothing);
    await tester.tap(find.text('Assistant'));
    await settle(tester);
    expect(find.byType(AssistantScreen), findsOneWidget);
    // The answer of the assistant can open another tab of the home screen.
    Navigator.of(tester.element(find.byType(AssistantScreen))).pop('rides');
    await settle(tester);
    expect(find.byType(AssistantScreen), findsNothing);
    expect(tester.widget<MyRidesTab>(find.byType(MyRidesTab)).active, isTrue);
  });
}
