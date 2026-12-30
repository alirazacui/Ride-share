import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/core/widgets/stars.dart';
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/bookings/presentation/booking_screen.dart';
import 'package:rideshare_frontend/features/ratings/data/ratings_repository.dart';
import 'package:rideshare_frontend/features/ratings/presentation/reviews_screen.dart';

import 'fakes.dart';

class _Ratings extends RatingsRepository {
  _Ratings() : super(ApiClient(TokenStorage()));

  final asked = <String>[];

  @override
  Future<(List<Review>, bool)> reviews(
    int userId, {
    required bool asDriver,
    int page = 1,
  }) async {
    asked.add('$asDriver:$page');
    return (
      [Review(score: 4, comment: 'Review $page', at: DateTime(2026, 12, 1))],
      page == 1,
    );
  }
}

void main() {
  Future<(FakeBookingsRepository, _Ratings)> pump(
    WidgetTester tester, {
    bool asDriver = false,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final bookings = FakeBookingsRepository(), ratings = _Ratings();
    final json = bookingJson(status: 'COMPLETED', waitingFor: null);
    for (final side in ['driver', 'passenger']) {
      json[side] = {
        ...json[side] as Map<String, dynamic>,
        'driver_rating': '4.80',
        'driver_rating_count': 12,
        'passenger_rating': '3.50',
        'passenger_rating_count': 2,
      };
    }
    bookings.current = {...json, 'can_rate': true};
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BookingsRepository>.value(value: bookings),
          Provider<RatingsRepository>.value(value: ratings),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: BookingScreen(bookingId: 1, asDriver: asDriver),
        ),
      ),
    );
    await settle(tester);
    return (bookings, ratings);
  }

  testWidgets('passenger rates the driver after the ride', (tester) async {
    final (bookings, _) = await pump(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Rate Hamza'));
    await settle(tester);

    // Stars are needed, the comment is not.
    final send = find.widgetWithText(FilledButton, 'Send rating');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.tap(find.byTooltip('4 stars'));
    await settle(tester);
    expect(find.text('Good'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'On time');

    // A lost connection keeps what was typed.
    bookings.rateFails = true;
    await tester.tap(send);
    await settle(tester);
    expect(find.text('No internet connection.'), findsOneWidget);
    expect(find.text('On time'), findsOneWidget);
    await tester.tap(send);
    await settle(tester, frames: 30);
    expect(bookings.calls, ['rate:4:On time', 'rate:4:On time']);
    expect(find.text('You rated Hamza'), findsOneWidget);
    expect(tester.widget<Stars>(find.byType(Stars)).score, 4);
    expect(find.text('Rate Hamza'), findsNothing);
  });

  testWidgets('reviews of a driver load page by page', (tester) async {
    final (_, ratings) = await pump(tester);
    expect(find.text('4.8 (12)'), findsOneWidget);
    await tester.tap(find.text('Reviews'));
    await settle(tester, frames: 30);
    expect(find.byType(ReviewsScreen), findsOneWidget);
    expect(find.text('12 ratings'), findsOneWidget);
    await tester.tap(find.text('Show more'));
    await settle(tester);
    expect(find.text('Review 2'), findsOneWidget);
    expect(find.text('Show more'), findsNothing);
    expect(ratings.asked, ['true:1', 'true:2']);

    // Pull down: starts again at the first page.
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1200);
    await settle(tester, frames: 30);
    expect(ratings.asked.last, 'true:1');
    expect(find.text('Review 2'), findsNothing);
  });

  testWidgets('driver sees the passenger rating', (tester) async {
    await pump(tester, asDriver: true);
    expect(find.text('3.5 (2)'), findsOneWidget);
    expect(find.textContaining('Rate '), findsOneWidget);
  });
}
