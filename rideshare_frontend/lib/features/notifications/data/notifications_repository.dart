import '../../../core/network/api_client.dart';

class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    required this.isRead,
    required this.createdAt,
    required this.data,
  });

  final int id;

  /// ACCOUNT, BOOKING, RIDE, VEHICLE, SAFETY, CHAT, DISPUTE, SUPPORT, SYSTEM.
  final String type;
  final String title;
  final String message;
  final bool isRead;
  final DateTime createdAt;
  final Map<String, dynamic> data;

  int? get bookingId => data['booking_id'] as int?;
  int? get disputeId => data['dispute_id'] as int?;
  int? get tripId => data['trip_id'] as int?;
  bool get forDriver => data['role'] == 'driver';

  factory AppNotification.fromJson(Map<String, dynamic> json) =>
      AppNotification(
        id: json['id'] as int,
        type: json['notification_type'] as String? ?? 'SYSTEM',
        title: json['title'] as String? ?? '',
        message: json['message'] as String? ?? '',
        isRead: json['is_read'] as bool? ?? false,
        createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
        data: (json['data'] as Map?)?.cast<String, dynamic>() ?? const {},
      );
}

class NotificationsRepository {
  NotificationsRepository(this._api);

  final ApiClient _api;

  Future<List<AppNotification>> list() async {
    final data = await _api.get('/notifications/', query: {'page_size': '50'});
    return [
      for (final n in data['results'] as List)
        AppNotification.fromJson(n as Map<String, dynamic>),
    ];
  }

  /// How many are unread, and the id of the newest notification.
  Future<({int unread, int newest})> check() async {
    final data = await _api.get('/notifications/unread-count/');
    return (
      unread: data['unread'] as int? ?? 0,
      newest: data['newest'] as int? ?? 0,
    );
  }

  Future<void> markRead(int id) => _api.post('/notifications/$id/read/');

  Future<void> markAllRead() => _api.post('/notifications/read-all/');
}
