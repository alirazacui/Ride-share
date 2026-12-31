import '../../../core/network/api_client.dart';

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.text,
    required this.isMine,
    required this.isBroadcast,
    required this.at,
  });

  final int id;
  final String text;
  final bool isMine;

  /// The driver sent it to several passengers at once.
  final bool isBroadcast;
  final DateTime at;

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: json['id'] as int,
    text: json['text'] as String,
    isMine: json['is_mine'] as bool,
    isBroadcast: json['is_broadcast'] as bool? ?? false,
    at: DateTime.parse(json['created_at'] as String).toLocal(),
  );
}

class ChatPage {
  const ChatPage({
    required this.other,
    required this.canSend,
    required this.seenUpTo,
    required this.hasMore,
    required this.messages,
    this.photoUrl,
  });

  final String other;
  final String? photoUrl;

  /// False before the booking is accepted and a day after the ride.
  final bool canSend;

  /// Id of my newest message the other person has read.
  final int seenUpTo;
  final bool hasMore;

  /// Oldest first.
  final List<ChatMessage> messages;

  factory ChatPage.fromJson(Map<String, dynamic> json) => ChatPage(
    other: json['other'] as String? ?? '',
    photoUrl: json['photo'] as String?,
    canSend: json['can_send'] as bool? ?? false,
    seenUpTo: json['seen_up_to'] as int? ?? 0,
    hasMore: json['has_more'] as bool? ?? false,
    messages: [
      for (final m in json['results'] as List)
        ChatMessage.fromJson(m as Map<String, dynamic>),
    ],
  );
}

/// Chat between the driver and one passenger of a booking.
class ChatRepository {
  ChatRepository(this._api);

  final ApiClient _api;

  static String _path(int bookingId, bool asDriver) => asDriver
      ? '/bookings/requests/$bookingId/messages/'
      : '/bookings/$bookingId/messages/';

  /// The newest messages, or those [after] / [before] a message id.
  /// Reading them marks them as read.
  Future<ChatPage> messages(
    int bookingId, {
    required bool asDriver,
    int? after,
    int? before,
  }) async => ChatPage.fromJson(
    await _api.get(
      _path(bookingId, asDriver),
      query: {'after': ?after, 'before': ?before},
    ),
  );

  Future<ChatMessage> send(
    int bookingId,
    String text, {
    required bool asDriver,
  }) async => ChatMessage.fromJson(
    await _api.post(_path(bookingId, asDriver), data: {'text': text}),
  );

  /// Driver: the same message to several passengers, each in their own chat.
  Future<void> broadcast(int tripId, List<int> bookingIds, String text) =>
      _api.post(
        '/bookings/requests/broadcast/',
        data: {'trip': tripId, 'bookings': bookingIds, 'text': text},
      );
}
