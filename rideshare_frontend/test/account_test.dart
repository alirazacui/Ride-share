import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/network/api_exception.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/core/utils/photo_picker.dart';
import 'package:rideshare_frontend/features/auth/auth_controller.dart';
import 'package:rideshare_frontend/features/auth/data/app_user.dart';
import 'package:rideshare_frontend/features/auth/data/auth_repository.dart';
import 'package:rideshare_frontend/features/auth/presentation/forgot_password_screen.dart';
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/bookings/presentation/booking_screen.dart';
import 'package:rideshare_frontend/features/disputes/data/blocks_repository.dart';
import 'package:rideshare_frontend/features/disputes/data/disputes_repository.dart';
import 'package:rideshare_frontend/features/profile/data/profile_repository.dart';
import 'package:rideshare_frontend/features/profile/presentation/profile_tab.dart';
import 'package:rideshare_frontend/features/vehicles/data/vehicle.dart';
import 'package:rideshare_frontend/features/vehicles/data/vehicles_repository.dart';

import 'fakes.dart';

final _api = ApiClient(TokenStorage());

Map<String, dynamic> _userJson({String phone = '03001234567'}) => {
  'id': 7,
  'email': 'sara@example.com',
  'first_name': 'Sara',
  'full_name': 'Sara Khan',
  'cnic': '35202-1234567-1',
  'phone': phone,
  'status': 'VERIFIED',
  'driver_status': 'VERIFIED',
  'can_book': true,
  'can_offer_rides': true,
  'driver_rating': '4.50',
  'driver_rating_count': 3,
};

class _Auth extends AuthRepository {
  _Auth() : super(_api, TokenStorage());

  final calls = <String>[];

  @override
  Future<bool> get hasSession async => true;
  @override
  Future<AppUser> fetchProfile() async => AppUser.fromJson(_userJson());
  @override
  Future<void> forgotPassword(String email) async => calls.add('code:$email');
  @override
  Future<void> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) async {
    if (otp != '123456') throw ApiException('Incorrect code.');
    calls.add('reset:$newPassword');
  }

  @override
  Future<void> changePassword(String oldPassword, String newPassword) async {
    if (oldPassword != 'Old#Pass1') {
      throw ApiException(
        'Wrong password.',
        fieldErrors: {'old_password': 'Wrong password.'},
      );
    }
    calls.add('change:$newPassword');
  }
}

class _Profile extends ProfileRepository {
  _Profile() : super(_api);

  @override
  Future<AppUser> savePhoto(PickedPhoto photo) async => AppUser.fromJson({
    ..._userJson(),
    'profile_photo': 'http://x/${photo.name}',
  });

  @override
  Future<AppUser> updateContact({
    required String phone,
    required String address,
    PickedPhoto? photo,
  }) async => AppUser.fromJson(_userJson(phone: phone));
}

class _Vehicles extends VehiclesRepository {
  _Vehicles() : super(_api);

  final calls = <String>[];
  final vehicles = [
    Vehicle.fromJson(const {
      'id': 4,
      'company': 'Toyota',
      'model_name': 'Corolla',
      'model_year': 2020,
      'plate_number': 'LEA-1234',
      'vehicle_type': 'FW',
      'color': 'White',
      'seats': 5,
      'passenger_seats': 4,
      'fuel_type': 'PETROL',
      'has_ac': true,
      'status': 'VERIFIED',
    }),
  ];

  @override
  Future<List<Vehicle>> myVehicles() async => vehicles;
  @override
  Future<Vehicle> update(Vehicle old, NewVehicle v) async {
    calls.add('${old.id}:${v.color}:${v.frontImage}');
    return old;
  }

  @override
  Future<void> delete(int id) async {
    if (calls.isEmpty) throw ApiException('This vehicle has upcoming rides.');
    vehicles.clear();
  }
}

class _Disputes extends DisputesRepository {
  _Disputes() : super(_api);

  final calls = <String>[];
  String status = 'OPEN';
  String decision = '';
  bool mustAnswer = false;

  Dispute get _now => Dispute.fromJson({
    'id': 9,
    'category': 'PAYMENT',
    'category_label': 'Fare or payment',
    'route': 'A to B',
    'other': 'Hamza Tariq',
    'is_reporter': true,
    'status': status,
    'decision': decision,
    'must_answer': mustAnswer,
    'can_appeal': decision == 'DISMISSED',
    'created_at': '2026-12-01T08:00:00Z',
    'events': [
      {
        'action': 'OPENED',
        'label': 'Reported',
        'is_mine': true,
        'text': 'He asked for more money',
        'image': null,
        'created_at': '2026-12-01T08:00:00Z',
      },
    ],
  });

  @override
  Future<List<Dispute>> list() async => [_now];
  @override
  Future<Dispute> load(int id) async => _now;
  @override
  Future<Dispute> report({
    required int bookingId,
    required String category,
    required String text,
    PickedPhoto? photo,
  }) async {
    calls.add('$bookingId:$category:$text:${photo?.name}');
    return _now;
  }

  @override
  Future<Dispute> answer(int id, String text, {PickedPhoto? photo}) async {
    calls.add('answer:$text');
    mustAnswer = false;
    return _now;
  }

  @override
  Future<Dispute> appeal(int id, String text, {PickedPhoto? photo}) async {
    calls.add('appeal:$text');
    decision = '';
    status = 'OPEN';
    return _now;
  }
}

class _Blocks extends BlocksRepository {
  _Blocks() : super(_api);

  final people = <BlockedPerson>[];

  @override
  Future<List<BlockedPerson>> list() async => [...people];
  @override
  Future<void> block(int bookingId) async => people.add(
    BlockedPerson(id: 1, name: 'Hamza Tariq', since: DateTime.now()),
  );
  @override
  Future<void> unblock(int id) async => people.clear();
}

class _Picker extends PhotoPicker {
  @override
  Future<PickedPhoto?> pick(PhotoSource source) async =>
      PickedPhoto(bytes: Uint8List(0), name: 'proof.png');
}

void main() {
  late _Auth auth;
  late _Vehicles vehicles;
  late _Disputes disputes;
  late _Blocks blocks;

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3; // 360 x 800, a small phone
    addTearDown(tester.view.reset);
    auth = _Auth();
    vehicles = _Vehicles();
    disputes = _Disputes();
    blocks = _Blocks();
    final controller = AuthController(auth);
    await controller.restoreSession();
    final bookings = FakeBookingsRepository()
      ..current = {
        ...bookingJson(status: 'ACCEPTED', waitingFor: null),
        'can_report': true,
      };
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: controller),
          Provider<ProfileRepository>.value(value: _Profile()),
          Provider<VehiclesRepository>.value(value: vehicles),
          Provider<DisputesRepository>.value(value: disputes),
          Provider<BlocksRepository>.value(value: blocks),
          Provider<BookingsRepository>.value(value: bookings),
          Provider<PhotoPicker>.value(value: _Picker()),
        ],
        child: MaterialApp(theme: AppTheme.light, home: screen),
      ),
    );
    await settle(tester, frames: 25);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(finder);
    await settle(tester, frames: 3);
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('forgot password: email, code, new password', (tester) async {
    await pump(tester, const ForgotPasswordScreen(email: 'sara@example.com'));
    await tester.tap(find.text('Send code'));
    await settle(tester);
    expect(auth.calls, ['code:sara@example.com']);
    expect(find.text('Choose a new password'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.first, '999999');
    await tester.enterText(fields.last, 'weak');
    await tester.tap(find.text('Change password'));
    await settle(tester);
    expect(auth.calls.length, 1); // too weak: nothing sent
    await tester.enterText(fields.last, 'New#Pass12');
    await tester.tap(find.text('Change password'));
    await settle(tester);
    expect(find.text('Incorrect code.'), findsOneWidget);
    await tester.enterText(fields.first, '123456');
    await tester.tap(find.text('Change password'));
    await settle(tester);
    expect(auth.calls.last, 'reset:New#Pass12');
  });

  testWidgets('profile: a tap on the picture adds a photo', (tester) async {
    await pump(tester, const ProfileTab());
    await tester.tap(find.bySemanticsLabel('Add your photo'));
    await settle(tester);
    await tester.tap(find.text('Choose from gallery'));
    await settle(tester, frames: 20);
    expect(find.text('Your photo is saved.'), findsOneWidget);
    expect(find.bySemanticsLabel('Change your photo'), findsOneWidget);
  });

  testWidgets('profile: edit the phone and change the password', (
    tester,
  ) async {
    await pump(tester, const ProfileTab());
    expect(find.text('Sara Khan'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit profile'));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField).first, '03211112222');
    await tap(tester, find.text('Save'));
    expect(find.textContaining('03211112222'), findsOneWidget);

    await tap(tester, find.text('Change password'));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, 'bad');
    await tester.enterText(fields.last, 'New#Pass12');
    final button = find.widgetWithText(FilledButton, 'Change password');
    await tester.tap(button);
    await settle(tester);
    expect(find.text('Wrong password.'), findsWidgets);
    await tester.enterText(fields.first, 'Old#Pass1');
    await tester.tap(button);
    await settle(tester);
    expect(auth.calls, ['change:New#Pass12']);
  });

  testWidgets('vehicles: edit keeps the photos, delete explains', (
    tester,
  ) async {
    await pump(tester, const ProfileTab());
    await tap(tester, find.text('My vehicles'));
    expect(find.text('LEA-1234'), findsOneWidget);

    Future<void> delete() async {
      await tester.tap(find.text('Delete'));
      await settle(tester);
      await tester.tap(find.text('Delete').last);
      await settle(tester);
    }

    await delete();
    expect(find.text('This vehicle has upcoming rides.'), findsOneWidget);

    await tester.tap(find.text('Edit'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'White'), 'Red');
    tester.testTextInput.hide();
    await settle(tester, frames: 60); // the note over the button goes away
    await tap(tester, find.text('Save vehicle'));
    expect(vehicles.calls, ['4:Red:null']);
    await delete();
    expect(find.text('No vehicle yet'), findsOneWidget);
  });

  testWidgets('report a problem from a booking, answer and appeal', (
    tester,
  ) async {
    await pump(tester, const BookingScreen(bookingId: 1, asDriver: false));
    await tester.tap(find.byTooltip('Report or block'));
    await settle(tester);
    await tester.tap(find.text('Report a problem'));
    await settle(tester);

    await tester.scrollUntilVisible(
      find.text('Send report'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byType(TextField), 'He asked for more money');
    await tap(tester, find.text('Send report'));
    expect(find.text('Please choose what the problem is.'), findsOneWidget);
    await tester.ensureVisible(find.text('Fare or payment'));
    await settle(tester, frames: 3);
    await tester.tap(find.text('Fare or payment'));
    await tap(tester, find.text('Send report'));
    expect(disputes.calls, ['1:PAYMENT:He asked for more money:null']);
    expect(find.text('Our team is checking'), findsOneWidget);

    final refresh = tester.state<RefreshIndicatorState>(
      find.byType(RefreshIndicator),
    );
    disputes.mustAnswer = true;
    refresh.show();
    await settle(tester, frames: 20);
    expect(find.text('We need your answer'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'He asked for Rs. 500');
    await tap(tester, find.text('Send answer'));
    expect(disputes.calls.last, 'answer:He asked for Rs. 500');

    disputes
      ..status = 'RESOLVED'
      ..decision = 'DISMISSED';
    refresh.show();
    await settle(tester, frames: 20);
    expect(find.text('Report not accepted'), findsOneWidget);
    await tap(tester, find.text('Ask for a second look'));
    await tester.enterText(find.byType(TextField), 'Please read the chat');
    await tap(tester, find.text('Ask for a second look'));
    expect(disputes.calls.last, 'appeal:Please read the chat');
  });

  testWidgets('block from a booking, unblock from the profile', (tester) async {
    await pump(tester, const BookingScreen(bookingId: 1, asDriver: false));
    await tester.tap(find.byTooltip('Report or block'));
    await settle(tester);
    await tester.tap(find.text('Block Hamza'));
    await settle(tester);
    await tester.tap(find.text('Block'));
    await settle(tester);
    expect(blocks.people, hasLength(1));

    final kept = blocks;
    await pump(tester, const ProfileTab());
    blocks.people.addAll(kept.people);
    await tap(tester, find.text('Blocked people'));
    expect(find.text('Hamza Tariq'), findsOneWidget);
    await tester.tap(find.text('Unblock'));
    await settle(tester);
    expect(find.text('Nobody is blocked'), findsOneWidget);
  });
}
