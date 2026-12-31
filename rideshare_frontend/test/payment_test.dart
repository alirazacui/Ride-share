import 'dart:convert';

import 'package:flutter/services.dart';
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
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/bookings/presentation/booking_screen.dart';
import 'package:rideshare_frontend/features/payments/data/payment.dart';
import 'package:rideshare_frontend/features/payments/data/payments_repository.dart';
import 'package:rideshare_frontend/features/payments/presentation/money_screen.dart';
import 'package:rideshare_frontend/features/payments/presentation/my_qr_screen.dart';
import 'package:rideshare_frontend/features/payments/presentation/payment_details_screen.dart';
import 'package:rideshare_frontend/features/profile/data/profile_repository.dart';

import 'fakes.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _Picker extends PhotoPicker {
  @override
  Future<PickedPhoto?> pick(PhotoSource source) async =>
      PickedPhoto(bytes: _png, name: 'slip.png');
}

AppUser _user({String bank = '', String number = ''}) => AppUser.fromJson({
  'id': 1,
  'email': 'x@example.com',
  'first_name': 'Hamza',
  'full_name': 'Hamza Tariq',
  'bank_name': bank,
  'account_number': number,
});

class _Auth extends AuthController {
  _Auth(this.current)
    : super(AuthRepository(ApiClient(TokenStorage()), TokenStorage()));

  AppUser current;

  @override
  AppUser? get user => current;
  @override
  void updateUser(AppUser user) {
    current = user;
    notifyListeners();
  }
}

class _Profile extends ProfileRepository {
  _Profile() : super(ApiClient(TokenStorage()));

  final saved = <String>[];

  @override
  Future<AppUser> savePaymentDetails({
    required String bankName,
    required String accountTitle,
    required String accountNumber,
    PickedPhoto? qr,
    bool removeQr = false,
  }) async {
    saved.add('$bankName|$accountTitle|$accountNumber|${qr?.name}|$removeQr');
    return _user(bank: bankName, number: accountNumber);
  }
}

class _Money extends PaymentsRepository {
  _Money() : super(ApiClient(TokenStorage()));

  final asked = <String>[];
  bool fails = false;

  @override
  Future<MoneySummary> summary({required bool asDriver}) async {
    if (fails) throw ApiException('No internet connection.');
    return MoneySummary(
      total: 1240,
      rides: 2,
      today: 90,
      thisMonth: 240,
      cash: 90,
      bank: 1150,
      waiting: 70,
      months: [
        for (var m = 7; m <= 12; m++) (DateTime(2026, m), m == 11 ? 1000 : 0),
      ],
    );
  }

  @override
  Future<(List<PaymentLine>, bool)> list({
    required bool asDriver,
    int page = 1,
  }) async {
    asked.add('$asDriver:$page');
    return (
      [
        PaymentLine(
          bookingId: page,
          amount: 90,
          method: 'CASH',
          status: page == 1 ? 'COMPLETED' : 'PENDING',
          routeName: 'Johar Town to Gulberg',
          other: 'Person $page',
          rideTime: DateTime(2026, 12, page),
        ),
      ],
      page == 1,
    );
  }
}

void main() {
  late FakeBookingsRepository bookings;
  late _Auth auth;
  late _Profile profile;
  late _Money money;

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BookingsRepository>.value(value: bookings),
          Provider<PhotoPicker>.value(value: _Picker()),
          Provider<ProfileRepository>.value(value: profile),
          Provider<PaymentsRepository>.value(value: money),
          ChangeNotifierProvider<AuthController>.value(value: auth),
        ],
        child: MaterialApp(theme: AppTheme.light, home: screen),
      ),
    );
    await settle(tester, frames: 20);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await settle(tester, frames: 20);
  }

  void finished(String status, {Map<String, dynamic>? payTo, String how = ''}) {
    bookings.current = {
      ...bookingJson(status: 'COMPLETED', waitingFor: null),
      'payment_status': status,
      'can_rate': status != 'PENDING',
      'payment': {
        'id': 8,
        'amount': 180,
        'method': how,
        'settled_at': status == 'COMPLETED' ? '2026-12-30T10:00:00Z' : null,
        'pay_to': payTo,
      },
    };
  }

  setUp(() {
    bookings = FakeBookingsRepository();
    auth = _Auth(_user());
    profile = _Profile();
    money = _Money();
  });

  testWidgets('payment opens by itself; bank with copy, receipt, retry', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    finished(
      'PENDING',
      payTo: {
        'bank_name': 'JazzCash',
        'account_title': 'Hamza',
        'account_number': '03001234567',
      },
    );
    await pump(tester, const BookingScreen(bookingId: 1, asDriver: false));
    expect(find.text('I have paid'), findsOneWidget);
    expect(find.text('03001234567'), findsNothing); // cash is chosen first
    await tap(tester, 'Bank or wallet');
    await tap(tester, 'Copy account number');
    expect(copied, '03001234567');
    expect(find.text('Copied'), findsOneWidget);
    await tap(tester, 'Add receipt picture (optional)');

    bookings.payFails = true;
    await tap(tester, 'I have paid');
    expect(find.text('No internet connection.'), findsOneWidget);
    await tap(tester, 'I have paid');
    expect(bookings.calls.last, 'pay:BANK:slip.png');
    expect(find.text('Waiting for Hamza'), findsOneWidget);
    expect(find.text('Rate Hamza'), findsOneWidget);
  });

  testWidgets('arriving opens the payment, cash only without bank details', (
    tester,
  ) async {
    bookings.current = bookingJson(status: 'IN_PROGRESS', waitingFor: null);
    await pump(tester, const BookingScreen(bookingId: 1, asDriver: false));
    await tap(tester, 'I have arrived');
    await tester.tap(find.text('I have arrived').last);
    await settle(tester, frames: 20);
    expect(bookings.calls, ['reached']);
    expect(find.text('Cash'), findsOneWidget);
    expect(find.text('Bank or wallet'), findsNothing);

    // Closed without paying: it does not come back by itself.
    Navigator.of(tester.element(find.text('Cash'))).pop();
    await settle(tester, frames: 20);
    expect(find.text('I have paid'), findsNothing);
    expect(find.text('Rate Hamza'), findsNothing);
    expect(find.text('Pay now'), findsOneWidget);
  });

  testWidgets('arriving far too early warns first and can be undone', (
    tester,
  ) async {
    bookings
      ..current = bookingJson(status: 'IN_PROGRESS', waitingFor: null)
      ..tooEarly = true;
    await pump(tester, const BookingScreen(bookingId: 1, asDriver: false));
    Future<void> arrive() async {
      await tap(tester, 'I have arrived');
      await tester.tap(find.text('I have arrived').last);
      await settle(tester, frames: 20);
    }

    await arrive();
    expect(find.textContaining('6.2 km from Gulberg III'), findsOneWidget);
    await tester.tap(find.text('No, keep riding'));
    await settle(tester, frames: 20);
    expect(bookings.calls, ['early']);
    expect(find.text('Ride in progress'), findsOneWidget);
    expect(find.text('Cash'), findsNothing);

    // It is only a warning: a yes always works.
    await arrive();
    await tester.tap(find.text('Yes, end it here'));
    await settle(tester, frames: 20);
    expect(bookings.calls.last, 'reached');
    Navigator.of(tester.element(find.text('Cash'))).pop();
    await settle(tester, frames: 20);

    await tap(tester, 'I am still in the car');
    await settle(tester, frames: 20);
    expect(bookings.calls.last, 'undo');
    expect(find.text('Ride in progress'), findsOneWidget);
    expect(find.text('I am still in the car'), findsNothing);
  });

  testWidgets('driver says no, later yes, and sees the receipt', (
    tester,
  ) async {
    finished('PASSENGER_CONFIRMED', how: 'CASH');
    await pump(tester, const BookingScreen(bookingId: 1, asDriver: true));
    expect(find.text('Did you receive Rs. 180?'), findsOneWidget);
    await tap(tester, 'No');
    await tap(tester, 'Not received');
    expect(find.text('You did not receive Rs. 180'), findsOneWidget);
    await tap(tester, 'I received it now');
    expect(bookings.calls, ['received:false', 'received:true']);
    await tap(tester, 'View receipt');
    expect(find.text('RS-000008'), findsOneWidget);
    expect(find.text('Sara Khan'), findsWidgets);
  });

  testWidgets('driver without bank details is asked to add them', (
    tester,
  ) async {
    await pump(tester, const MyQrScreen(amount: 180));
    expect(find.text('Rs. 180'), findsOneWidget);
    await tap(tester, 'Add bank details');
    await tester.enterText(find.byType(TextFormField).last, '0300 123');
    await tap(tester, 'Save payment details');
    expect(find.text('Please enter the bank or wallet'), findsOneWidget);
    expect(find.text('This number is too short'), findsOneWidget);
    expect(profile.saved, isEmpty);

    await tap(tester, 'Easypaisa');
    await tester.enterText(find.byType(TextFormField).last, '0300 1234567');
    await tester.ensureVisible(find.text('Tap to add QR code'));
    await settle(tester);
    await tap(tester, 'Tap to add QR code');
    await tap(tester, 'Choose from gallery');
    await tap(tester, 'Save payment details');
    expect(profile.saved, ['Easypaisa|Hamza Tariq|03001234567|slip.png|false']);
    expect(find.byType(PaymentDetailsScreen), findsNothing);
    expect(find.text('Easypaisa'), findsOneWidget); // on the QR screen now
  });

  testWidgets('earnings and spending', (tester) async {
    await pump(tester, const MoneyScreen(asDriver: true));
    expect(find.text('You have earned'), findsOneWidget);
    expect(find.text('Rs. 1,240'), findsOneWidget);
    expect(find.textContaining('Rs. 70 is not confirmed'), findsOneWidget);
    await tap(tester, 'Nov');
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('Rs. 1,000'), findsOneWidget);
    await tap(tester, 'Show more');
    expect(find.text('Person 2'), findsOneWidget);
    expect(find.text('Not paid yet'), findsOneWidget);
    expect(money.asked, ['true:1', 'true:2']);

    await tester.pumpWidget(const SizedBox());
    money.fails = true;
    await pump(tester, const MoneyScreen(asDriver: false));
    expect(find.text('No internet connection.'), findsOneWidget);
    money.fails = false;
    await tap(tester, 'Retry');
    expect(find.text('You have spent'), findsOneWidget);
    expect(money.asked.last, 'false:1');
  });
}
