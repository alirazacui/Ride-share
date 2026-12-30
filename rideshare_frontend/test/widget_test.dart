import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/app.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/network/api_exception.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/features/auth/auth_controller.dart';
import 'package:rideshare_frontend/features/auth/data/app_user.dart';
import 'package:rideshare_frontend/features/auth/data/auth_repository.dart';
import 'package:rideshare_frontend/features/auth/presentation/login_screen.dart';
import 'package:rideshare_frontend/features/auth/presentation/otp_screen.dart';
import 'package:rideshare_frontend/features/auth/presentation/register_screen.dart';
import 'package:rideshare_frontend/features/home/widgets/home_sections.dart';
import 'package:rideshare_frontend/features/rides/data/rides_repository.dart';
import 'package:rideshare_frontend/features/vehicles/data/vehicles_repository.dart';
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/notifications/notifications_controller.dart';
import 'package:rideshare_frontend/features/tracking/live_tracker.dart';

import 'fakes.dart';

/// Answers login calls without a server.
class FakeAuthRepository extends AuthRepository {
  FakeAuthRepository(TokenStorage tokens) : super(ApiClient(tokens), tokens);

  static bool? kept;

  @override
  Future<AppUser> login({
    required String email,
    required String password,
    bool keepSignedIn = true,
  }) async {
    kept = keepSignedIn;
    if (password != 'Strong#Pass1') {
      throw ApiException('Invalid email or password.', statusCode: 401);
    }
    return AppUser.fromJson({
      'id': 1,
      'email': email,
      'first_name': 'Ali',
      'status': 'INCOMPLETE',
    });
  }

  @override
  Future<void> register({
    required String firstName,
    required String email,
    required String password,
    required String cnic,
  }) async {
    if (email == 'taken@example.com') {
      throw ApiException(
        'An account with this email already exists.',
        statusCode: 400,
        fieldErrors: {'email': 'An account with this email already exists.'},
      );
    }
  }

  @override
  Future<AppUser> verifyEmail({
    required String email,
    required String otp,
  }) async {
    if (otp != '123456') {
      throw ApiException(
        'Invalid code. 4 attempt(s) left.',
        code: 'otp_invalid',
      );
    }
    return AppUser.fromJson({
      'id': 2,
      'email': email,
      'first_name': 'Sara',
      'status': 'INCOMPLETE',
    });
  }

  @override
  Future<void> resendOtp(String email) async {}
}

Widget buildApp(Widget child) {
  final tokens = TokenStorage();
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(
        create: (_) => AuthController(FakeAuthRepository(tokens)),
      ),
      Provider<RidesRepository>.value(value: FakeRidesRepository()),
      Provider<VehiclesRepository>.value(value: FakeVehiclesRepository()),
      Provider<BookingsRepository>.value(value: FakeBookingsRepository()),
      ChangeNotifierProvider(
        create: (_) => NotificationsController(FakeNotificationsRepository()),
      ),
      ChangeNotifierProvider(
        create: (_) => LiveTracker(FakeLiveRepository(), NoLocation()),
      ),
    ],
    child: child,
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    MapPreviewCard.showTiles = false;
  });

  testWidgets('splash animates, then opens the login screen', (tester) async {
    await tester.pumpWidget(buildApp(const RideShareApp()));
    await tester.pump(const Duration(milliseconds: 2000)); // logo lines drawing
    expect(find.byType(LoginScreen), findsNothing);

    await tester.pump(const Duration(milliseconds: 4000)); // animation finished
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('dragging with the mouse refreshes too, as in a browser', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp(const RideShareApp()));
    await tester.pump(const Duration(milliseconds: 6000));
    await tester.pumpAndSettle();
    var refreshed = 0;
    Navigator.of(tester.element(find.byType(LoginScreen))).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          body: RefreshIndicator(
            onRefresh: () async => refreshed++,
            child: ListView(children: const [Text('one')]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(ListView),
      const Offset(0, 400),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(refreshed, 1);
  });

  test(
    'keep me signed in decides whether the tokens outlive the app',
    () async {
      final tokens = TokenStorage();
      await tokens.save(access: 'a1', refresh: 'r1', keep: true);
      expect(await TokenStorage().accessToken, 'a1'); // app opened again

      await tokens.save(access: 'a2', refresh: 'r2', keep: false);
      expect(await tokens.refreshToken, 'r2');
      await tokens.save(access: 'a3'); // renewed while the app is open
      expect(
        (await tokens.accessToken, await tokens.refreshToken),
        ('a3', 'r2'),
      );
      expect(await TokenStorage().accessToken, isNull);
      expect(await TokenStorage().refreshToken, isNull);

      await tokens.clear();
      expect(await tokens.accessToken, isNull);
    },
  );

  testWidgets('login passes on the keep me signed in choice', (tester) async {
    await tester.pumpWidget(buildApp(const MaterialApp(home: LoginScreen())));
    await tester.pumpAndSettle();
    final box = find.widgetWithText(CheckboxListTile, 'Keep me signed in');
    expect(tester.widget<CheckboxListTile>(box).value, isTrue);
    await tester.ensureVisible(box);
    await tester.pump();
    await tester.tap(find.text('Keep me signed in'));
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'ali@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'Strong#Pass1',
    );
    await tester.ensureVisible(find.text('Log in'));
    await settle(tester);
    await tester.tap(find.text('Log in'));
    await settle(tester);
    expect(FakeAuthRepository.kept, isFalse);
  });

  testWidgets('login validates input and shows server errors', (tester) async {
    await tester.pumpWidget(buildApp(const MaterialApp(home: LoginScreen())));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Log in'));
    await settle(tester);
    await tester.tap(find.text('Log in'));
    await tester.pump();
    expect(find.text('Please enter your email'), findsOneWidget);
    expect(find.text('Please enter your password'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'ali@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'wrong',
    );
    await tester.ensureVisible(find.text('Log in'));
    await settle(tester);
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid email or password.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'Strong#Pass1',
    );
    await tester.ensureVisible(find.text('Log in'));
    await settle(tester);
    await tester.tap(find.text('Log in'));
    await settle(tester);
    expect(find.text('As-salamu alaykum, Ali!'), findsOneWidget);
  });

  testWidgets('register: validation, server field errors, then OTP to home', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      buildApp(const MaterialApp(home: RegisterScreen())),
    );
    await tester.pumpAndSettle();

    Finder field(String label) => find.widgetWithText(TextFormField, label);
    Future<void> tapCreate() async {
      await tester.ensureVisible(find.text('Create account'));
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
    }

    // Empty form
    await tapCreate();
    expect(find.text('Please enter your first name'), findsOneWidget);
    expect(find.text('Please enter your CNIC'), findsOneWidget);

    // CNIC is formatted while typing; weak password is caught
    await tester.enterText(field('CNIC'), '3520212345671');
    await tester.pump();
    final cnicText = tester
        .widget<EditableText>(
          find.descendant(
            of: field('CNIC'),
            matching: find.byType(EditableText),
          ),
        )
        .controller
        .text;
    expect(cnicText, '35202-1234567-1');
    await tester.enterText(field('First name'), 'Sara');
    await tester.enterText(field('Email'), 'taken@example.com');
    await tester.enterText(field('Password'), 'weakpass');
    await tapCreate();
    expect(find.text('Password needs: one uppercase letter'), findsOneWidget);

    // Server says the email is taken -> shown under the email field
    await tester.enterText(field('Password'), 'Strong#Pass1');
    await tapCreate();
    expect(
      find.text('An account with this email already exists.'),
      findsOneWidget,
    );

    // Success -> OTP screen
    await tester.enterText(field('Email'), 'sara@example.com');
    await tapCreate();
    expect(find.byType(OtpScreen), findsOneWidget);
    expect(
      find.textContaining('sara@example.com', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('Resend in'), findsOneWidget);

    // Wrong code -> error, right code -> logged in
    await tester.enterText(find.byType(TextField).last, '000000');
    await tester.pumpAndSettle();
    expect(find.text('Invalid code. 4 attempt(s) left.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '123456');
    await settle(tester);
    expect(find.text('As-salamu alaykum, Sara!'), findsOneWidget);
  });
}
