import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/error_banner.dart';
import '../../bookings/presentation/booking_screen.dart';
import '../data/notifications_repository.dart';
import '../notifications_controller.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  static const routeName = '/notifications';

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<AppNotification>? _items;
  String? _error;

  NotificationsController get _controller =>
      context.read<NotificationsController>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final items = await _controller.repository.list();
      if (mounted) setState(() => _items = items);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _open(AppNotification n) async {
    if (!n.isRead) {
      _controller.repository
          .markRead(n.id)
          .then((_) => _controller.refresh())
          .ignore();
    }
    final bookingId = n.bookingId;
    if (bookingId != null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: BookingScreen.routeName),
          builder: (_) =>
              BookingScreen(bookingId: bookingId, asDriver: n.forDriver),
        ),
      );
    }
    _load();
  }

  Future<void> _readAll() async {
    await _controller.repository.markAllRead();
    await _controller.refresh();
    _load();
  }

  static IconData _icon(AppNotification n) => switch (n.type) {
    'BOOKING' =>
      n.forDriver ? Icons.person_add_alt_1_outlined : Icons.event_seat_outlined,
    'ACCOUNT' => Icons.verified_user_outlined,
    'VEHICLE' => Icons.directions_car_outlined,
    'RIDE' => Icons.route,
    _ => Icons.notifications_none,
  };

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: const Text('Notifications', style: AppText.headlineSm),
        actions: [
          if (items != null && items.any((n) => !n.isRead))
            TextButton(onPressed: _readAll, child: const Text('Mark all read')),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _error != null
            ? ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  ErrorBanner(_error!, actionLabel: 'Retry', onAction: _load),
                ],
              )
            : items == null
            ? const Center(child: CircularProgressIndicator())
            : items.isEmpty
            ? ListView(
                children: const [
                  SizedBox(height: 120),
                  Icon(
                    Icons.notifications_none,
                    size: 56,
                    color: AppColors.outline,
                  ),
                  SizedBox(height: 12),
                  Center(
                    child: Text('No notifications yet', style: AppText.labelLg),
                  ),
                ],
              )
            : ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final n = items[i];
                  return Material(
                    color: n.isRead
                        ? Colors.transparent
                        : AppColors.secondaryContainer.withValues(alpha: 0.18),
                    child: ListTile(
                      onTap: () => _open(n),
                      leading: CircleAvatar(
                        backgroundColor: AppColors.secondaryContainer,
                        child: Icon(
                          _icon(n),
                          color: AppColors.primaryDeep,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        n.title,
                        style: AppText.labelLg.copyWith(
                          fontWeight: n.isRead
                              ? FontWeight.w500
                              : FontWeight.w700,
                        ),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(n.message, style: AppText.bodySm),
                          const SizedBox(height: 2),
                          Text(
                            Formatters.dayTime(n.createdAt),
                            style: AppText.bodySm.copyWith(fontSize: 10),
                          ),
                        ],
                      ),
                      trailing: n.bookingId != null
                          ? const Icon(
                              Icons.chevron_right,
                              color: AppColors.outline,
                            )
                          : null,
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// Bell with the unread count, for app bars.
class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context) {
    final unread = context.watch<NotificationsController>().unread;
    return IconButton(
      tooltip: unread > 0 ? '$unread unread notifications' : 'Notifications',
      onPressed: () async {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: NotificationsScreen.routeName),
            builder: (_) => const NotificationsScreen(),
          ),
        );
        if (context.mounted) context.read<NotificationsController>().refresh();
      },
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 9 ? '9+' : '$unread'),
        child: const Icon(Icons.notifications_none, color: AppColors.onSurface),
      ),
    );
  }
}
