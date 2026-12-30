import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/network/api_exception.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/features/bookings/data/booking.dart';
import 'package:rideshare_frontend/features/bookings/data/bookings_repository.dart';
import 'package:rideshare_frontend/features/bookings/presentation/booking_screen.dart';
import 'package:rideshare_frontend/features/chat/data/chat_repository.dart';
import 'package:rideshare_frontend/features/chat/presentation/chat_screen.dart';
import 'package:rideshare_frontend/features/rides/data/ride.dart';
import 'package:rideshare_frontend/features/rides/data/rides_repository.dart';
import 'package:rideshare_frontend/features/rides/presentation/mine/manage_ride_screen.dart';

import 'fakes.dart';

/// Behaves like the server: pages of [page] messages, oldest first.
class _Chat extends ChatRepository {
  _Chat() : super(ApiClient(TokenStorage()));

  static const page = 5;
  final all = <ChatMessage>[];
  final broadcasts = <String>[];
  int seen = 0;
  bool open = true;
  bool fails = false;

  void add(String text, {bool mine = false}) => all.add(
    ChatMessage(
      id: all.length + 1,
      text: text,
      isMine: mine,
      isBroadcast: false,
      at: DateTime(2026, 12, 1, 9, all.length),
    ),
  );

  @override
  Future<ChatPage> messages(
    int bookingId, {
    required bool asDriver,
    int? after,
    int? before,
  }) async {
    final found = all
        .where((m) => m.id > (after ?? 0) && m.id < (before ?? 9999))
        .toList();
    final skip = found.length > page ? found.length - page : 0;
    return ChatPage(
      other: 'Hamza Tariq',
      canSend: open,
      seenUpTo: seen,
      hasMore: skip > 0,
      messages: found.sublist(skip),
    );
  }

  @override
  Future<ChatMessage> send(
    int bookingId,
    String text, {
    required bool asDriver,
  }) async {
    if (fails) throw ApiException('No internet connection.');
    add(text, mine: true);
    return all.last;
  }

  @override
  Future<void> broadcast(int tripId, List<int> ids, String text) async {
    if (fails) throw ApiException('No internet connection.');
    broadcasts.add('$tripId:$ids:$text');
  }
}

class _Rides extends FakeRidesRepository {
  @override
  Future<Ride> myRide(int id) async => fixtureRides().first;
}

class _Bookings extends FakeBookingsRepository {
  @override
  Future<List<Booking>> requestsForRide(int tripId) async => [
    for (final (i, name) in ['Sara Khan', 'Omer Ali', 'Hina Shah'].indexed)
      Booking.fromJson({
        ...bookingJson(id: i + 1, status: 'ACCEPTED', waitingFor: null),
        'passenger': {'id': i + 10, 'full_name': name},
        'can_chat': true,
        'unread_messages': i == 1 ? 3 : 0,
      }, asDriver: true),
  ];
}

void main() {
  late _Chat chat;
  late _Bookings bookings;

  setUp(() {
    chat = _Chat();
    bookings = _Bookings();
  });

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ChatRepository>.value(value: chat),
          Provider<BookingsRepository>.value(value: bookings),
          Provider<RidesRepository>.value(value: _Rides()),
        ],
        child: MaterialApp(theme: AppTheme.light, home: screen),
      ),
    );
    await settle(tester, frames: 20);
  }

  testWidgets('messages arrive, are sent, and show when they were read', (
    tester,
  ) async {
    await pump(tester, const ChatScreen(bookingId: 1, asDriver: false));
    expect(ChatScreen.openBookingId, 1);
    expect(find.text('Hamza Tariq'), findsOneWidget);
    expect(find.text('Say hello to Hamza'), findsOneWidget);

    await tester.tap(find.byTooltip('Send')); // nothing written
    await settle(tester);
    expect(chat.all, isEmpty);

    // A lost connection keeps the text.
    chat.fails = true;
    await tester.enterText(find.byType(TextField), 'I am at the gate');
    await tester.tap(find.byTooltip('Send'));
    await settle(tester, frames: 3);
    expect(find.text('No internet connection.'), findsOneWidget);
    expect(find.text('I am at the gate'), findsOneWidget);
    chat.fails = false;
    chat.add('Which gate?'); // written at the same time
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);
    expect(chat.all.last.text, 'I am at the gate');
    expect(find.text('Which gate?'), findsOneWidget);
    expect(find.text('Sent'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );

    chat
      ..seen = 2
      ..add('Coming');
    await tester.pump(ChatScreen.interval);
    await settle(tester);
    expect(find.text('Coming'), findsOneWidget);
    expect(find.text('Read'), findsOneWidget);
    expect(find.text('Sent'), findsNothing);

    // A quick reply leaves what is being typed alone.
    await tester.enterText(find.byType(TextField), 'half a sent');
    await tester.ensureVisible(find.text('Where are you?'));
    await settle(tester);
    await tester.tap(find.text('Where are you?'));
    await settle(tester);
    expect(chat.all.last.text, 'Where are you?');
    expect(find.text('half a sent'), findsOneWidget);

    chat.open = false;
    await tester.pump(ChatScreen.interval);
    await settle(tester);
    expect(find.text('This chat is closed.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.pumpWidget(const SizedBox());
    expect(ChatScreen.openBookingId, isNull);
  });

  testWidgets('earlier messages load on request, without gaps later', (
    tester,
  ) async {
    for (var i = 1; i <= 8; i++) {
      chat.add('message $i');
    }
    await pump(tester, const ChatScreen(bookingId: 1, asDriver: true));
    expect(find.text('message 4'), findsOneWidget);
    expect(find.text('message 3'), findsNothing);
    await tester.tap(find.text('Earlier messages'));
    await settle(tester);
    expect(find.text('message 1'), findsOneWidget);
    expect(find.text('Earlier messages'), findsNothing);

    // More than one page arrived while the phone was in a pocket.
    for (var i = 9; i <= 16; i++) {
      chat.add('message $i');
    }
    await tester.pump(ChatScreen.interval);
    await settle(tester);
    expect(find.text('message 16'), findsOneWidget);
    expect(find.text('message 8'), findsNothing);
    expect(find.text('Earlier messages'), findsOneWidget);
  });

  testWidgets('driver writes to the chosen passengers', (tester) async {
    await pump(tester, const ManageRideScreen(rideId: 1));
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await settle(tester);
    expect(find.byTooltip('Chat with Omer'), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // unread

    await tester.ensureVisible(find.text('Message passengers'));
    await settle(tester);
    await tester.tap(find.text('Message passengers'));
    await settle(tester, frames: 20);
    final send = find.widgetWithText(FilledButton, 'Send to 3 passengers');
    expect(tester.widget<FilledButton>(send).onPressed, isNull); // no text yet
    await tester.tap(find.text('Leaving in 5 minutes'));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Omer Ali'));
    await settle(tester);
    chat.fails = true;
    await tester.tap(find.text('Send to 2 passengers'));
    await settle(tester);
    expect(find.text('No internet connection.'), findsOneWidget);
    chat.fails = false;
    await tester.tap(find.text('Send to 2 passengers'));
    await settle(tester, frames: 20);
    expect(chat.broadcasts, ['1:[1, 3]:Leaving in 5 minutes']);
    expect(find.text('Sent to 2 passengers.'), findsOneWidget);
  });

  testWidgets('no chat before the booking is accepted', (tester) async {
    await pump(tester, const BookingScreen(bookingId: 1, asDriver: false));
    expect(find.byTooltip('Chat with Hamza'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    bookings.current = {
      ...bookingJson(status: 'COMPLETED', waitingFor: null),
      'can_chat': true,
    };
    await pump(tester, const BookingScreen(bookingId: 1, asDriver: false));
    await tester.tap(find.byTooltip('Chat with Hamza'));
    await settle(tester, frames: 20);
    expect(find.byType(ChatScreen), findsOneWidget);
  });
}
