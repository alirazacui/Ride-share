import 'dart:async';

import 'package:flutter/foundation.dart';

import 'data/notifications_repository.dart';

/// Checks for notifications while the app is open: the count for the bell, and
/// [arrivals] for the banner at the top of the screen.
/// (Push messages for a closed app need Firebase and will be added on top.)
class NotificationsController extends ChangeNotifier {
  NotificationsController(this._repository);

  static const interval = Duration(seconds: 20);

  final NotificationsRepository _repository;
  final _arrivals = StreamController<AppNotification>.broadcast();
  int _unread = 0;
  int? _newestId; // null until the first check, which never shows a banner
  Timer? _timer;

  int get unread => _unread;
  Stream<AppNotification> get arrivals => _arrivals.stream;
  NotificationsRepository get repository => _repository;

  void start() {
    _timer ??= Timer.periodic(interval, (_) => refresh());
    refresh();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _unread = 0;
    _newestId = null;
    notifyListeners();
  }

  Future<void> refresh() async {
    try {
      final now = await _repository.check();
      final known = _newestId;
      _newestId = now.newest;
      // A newer message in the same chat replaces its notification, so the
      // count alone does not tell whether something arrived.
      final arrived = known != null && now.newest > known;
      if (arrived) await _announceNew(known);
      if (arrived || now.unread != _unread) {
        _unread = now.unread;
        notifyListeners();
      }
    } catch (_) {
      // Offline: keep the last number.
    }
  }

  Future<void> _announceNew(int known) async {
    final items = await _repository.list();
    // Several at once: the newest is shown, the bell counts the rest.
    final fresh = items.where((n) => n.id > known && !n.isRead);
    if (fresh.isNotEmpty) _arrivals.add(fresh.first);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _arrivals.close();
    super.dispose();
  }
}
