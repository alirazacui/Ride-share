import 'dart:async';

import 'package:flutter/foundation.dart';

import 'data/notifications_repository.dart';

/// Unread count for the bell. Refreshes every minute while the app is open
/// (push notifications via FCM will replace the polling later).
class NotificationsController extends ChangeNotifier {
  NotificationsController(this._repository);

  final NotificationsRepository _repository;
  int _unread = 0;
  Timer? _timer;

  int get unread => _unread;
  NotificationsRepository get repository => _repository;

  void start() {
    _timer ??= Timer.periodic(const Duration(minutes: 1), (_) => refresh());
    refresh();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _unread = 0;
    notifyListeners();
  }

  Future<void> refresh() async {
    try {
      final count = await _repository.unreadCount();
      if (count != _unread) {
        _unread = count;
        notifyListeners();
      }
    } catch (_) {
      // Offline: keep the last number.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
