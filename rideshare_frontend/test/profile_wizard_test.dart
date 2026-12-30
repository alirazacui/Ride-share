import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/core/utils/photo_picker.dart';
import 'package:rideshare_frontend/features/auth/auth_controller.dart';
import 'package:rideshare_frontend/features/auth/data/app_user.dart';
import 'package:rideshare_frontend/features/auth/data/auth_repository.dart';
import 'package:rideshare_frontend/features/profile/data/profile_repository.dart';
import 'package:rideshare_frontend/features/profile/presentation/profile_wizard_screen.dart';

/// Pretends to be the server: keeps the user as JSON and records calls.
class FakeProfileRepository extends ProfileRepository {
  FakeProfileRepository(this.json) : super(ApiClient(TokenStorage()));

  final Map<String, dynamic> json;
  final calls = <String>[];

  AppUser get _user => AppUser.fromJson(json);

  @override
  Future<AppUser> updateBasicInfo({
    required String gender,
    required String phone,
  }) async {
    calls.add('basic');
    json
      ..['gender'] = gender
      ..['phone'] = phone;
    return _user;
  }

  @override
  Future<AppUser> uploadDocument(
    ProfileDocument document,
    PickedPhoto photo,
  ) async {
    calls.add(document.field);
    json[document.field] = 'http://test/${document.field}.jpg';
    return _user;
  }

  @override
  Future<AppUser> submitProfile() async {
    calls.add('submit');
    json['status'] = 'PENDING';
    return _user;
  }

  @override
  Future<AppUser> submitDriver() async {
    calls.add('submit-driver');
    json['driver_status'] = 'PENDING';
    return _user;
  }
}

class FakeAuthRepository extends AuthRepository {
  FakeAuthRepository(this.user)
    : super(ApiClient(TokenStorage()), TokenStorage());
  final AppUser user;

  @override
  Future<AppUser> login({
    required String email,
    required String password,
    bool keepSignedIn = true,
  }) async => user;
}

class FakePhotoPicker extends PhotoPicker {
  FakePhotoPicker([List<int>? bytes]) : bytes = bytes ?? base64Decode1x1Png;
  final List<int> bytes;

  @override
  Future<PickedPhoto?> pick(PhotoSource source) async =>
      PickedPhoto(bytes: Uint8List.fromList(bytes), name: 'photo.png');
}

Map<String, dynamic> newUser() => {
  'id': 1,
  'email': 'ali@example.com',
  'first_name': 'Ali',
  'status': 'INCOMPLETE',
  'driver_status': 'NONE',
};

Future<FakeProfileRepository> openWizard(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);

  final json = newUser();
  final repo = FakeProfileRepository(json);
  final auth = AuthController(FakeAuthRepository(AppUser.fromJson(json)));
  await auth.login('ali@example.com', 'x');

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: auth),
        Provider<ProfileRepository>.value(value: repo),
        Provider<PhotoPicker>.value(value: FakePhotoPicker()),
      ],
      child: const MaterialApp(home: ProfileWizardScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

// Smallest valid PNG (1×1 pixel).
final base64Decode1x1Png = <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0xF8,
  0xCF,
  0xC0,
  0xF0,
  0x1F,
  0x00,
  0x05,
  0x00,
  0x01,
  0xFF,
  0x89,
  0x99,
  0x3D,
  0x1D,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
];

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Future<void> addPhoto(WidgetTester tester) async {
  await tester.tap(find.textContaining('Tap to add'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Take a photo'));
  await tester.pumpAndSettle();
}

Future<void> fillBasicAndCnic(WidgetTester tester) async {
  expect(find.text('Step 1 of 6'), findsOneWidget);
  await tapText(tester, 'Continue');
  expect(find.text('Please select your gender.'), findsOneWidget);

  await tapText(tester, 'Female');
  await tester.enterText(find.byType(TextFormField), '03001234567');
  await tapText(tester, 'Continue');

  expect(find.text('CNIC — front side'), findsOneWidget);
  await tapText(tester, 'Continue');
  expect(find.text('Please add a photo to continue.'), findsOneWidget);
  await addPhoto(tester);
  await tapText(tester, 'Continue');

  expect(find.text('CNIC — back side'), findsOneWidget);
  await addPhoto(tester);
  await tapText(tester, 'Continue');
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('passenger: CNIC only, license skipped', (tester) async {
    final repo = await openWizard(tester);
    await fillBasicAndCnic(tester);

    expect(find.text('Want to offer rides too?'), findsOneWidget);
    await tapText(tester, "Skip — I'll only ride as a passenger");

    expect(find.text('Ready to submit'), findsOneWidget);
    expect(find.text('Skipped — you will ride as a passenger'), findsOneWidget);
    await tapText(tester, 'Submit for verification');

    expect(find.text('Documents submitted'), findsOneWidget);
    expect(repo.calls, ['basic', 'cnic_front', 'cnic_back', 'submit']);
  });

  testWidgets('driver: CNIC and license', (tester) async {
    final repo = await openWizard(tester);
    await fillBasicAndCnic(tester);

    await addPhoto(tester);
    await tapText(tester, 'Continue');
    expect(find.text('Driving license — back side'), findsOneWidget);
    await addPhoto(tester);
    await tapText(tester, 'Continue');

    expect(
      find.textContaining('you can offer rides once verified'),
      findsOneWidget,
    );
    await tapText(tester, 'Submit for verification');

    expect(find.text('Documents submitted'), findsOneWidget);
    expect(repo.calls, [
      'basic',
      'cnic_front',
      'cnic_back',
      'license_front',
      'license_back',
      'submit',
      'submit-driver',
    ]);
  });
}
