import 'package:material_ui/material_ui.dart';

import '../../bookings/data/booking.dart';
import 'chat_screen.dart';

/// Opens the chat of a booking and shows how many messages are unread.
class ChatButton extends StatelessWidget {
  const ChatButton({
    super.key,
    required this.booking,
    required this.asDriver,
    this.onClosed,
  });

  final Booking booking;
  final bool asDriver;
  final VoidCallback? onClosed;

  /// There is nothing to write or read before the booking is accepted.
  static bool shownFor(Booking b) =>
      b.canChat || b.unreadMessages > 0 || b.status == 'COMPLETED';

  @override
  Widget build(BuildContext context) {
    final name = booking.other.fullName.split(' ').first;
    final unread = booking.unreadMessages;
    return Badge.count(
      count: unread,
      isLabelVisible: unread > 0,
      child: IconButton.filledTonal(
        tooltip: 'Chat with $name',
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        onPressed: () async {
          await ChatScreen(
            bookingId: booking.id,
            asDriver: asDriver,
            name: booking.other.fullName,
          ).open(context);
          onClosed?.call();
        },
        icon: const Icon(Icons.chat_bubble_outline, size: 22),
      ),
    );
  }
}
