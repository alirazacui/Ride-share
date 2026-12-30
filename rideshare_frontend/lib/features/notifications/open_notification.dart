import 'package:material_ui/material_ui.dart';

import '../assistant/presentation/support_screen.dart';
import '../bookings/presentation/booking_screen.dart';
import '../chat/presentation/chat_screen.dart';
import '../disputes/presentation/dispute_screen.dart';
import '../rides/presentation/mine/manage_ride_screen.dart';
import '../safety/presentation/sos_screen.dart';
import 'data/notifications_repository.dart';

/// The screen a notification is about, or null if it is only information.
Route<void>? routeForNotification(AppNotification n) {
  final (String, Widget)? target = switch (n) {
    AppNotification(type: 'SUPPORT') => (
      SupportScreen.routeName,
      const SupportScreen(),
    ),
    AppNotification(disputeId: final int id) => (
      DisputeScreen.routeName,
      DisputeScreen(disputeId: id),
    ),
    AppNotification(type: 'CHAT', bookingId: final int id) => (
      ChatScreen.routeName,
      ChatScreen(bookingId: id, asDriver: n.forDriver, name: n.title),
    ),
    AppNotification(bookingId: final int id) => (
      BookingScreen.routeName,
      BookingScreen(bookingId: id, asDriver: n.forDriver),
    ),
    AppNotification(tripId: final int id, forDriver: true) => (
      ManageRideScreen.routeName,
      ManageRideScreen(rideId: id),
    ),
    AppNotification(type: 'SAFETY') => (SosScreen.routeName, const SosScreen()),
    _ => null,
  };
  if (target == null) return null;
  return MaterialPageRoute<void>(
    settings: RouteSettings(name: target.$1),
    builder: (_) => target.$2,
  );
}
