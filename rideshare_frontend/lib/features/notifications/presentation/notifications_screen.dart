import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/appear_in.dart';
import '../../../core/widgets/load_problem.dart';
import '../../../core/widgets/route_drive.dart';
import '../../../core/widgets/skeleton.dart';
import '../data/notifications_repository.dart';
import '../notifications_controller.dart';
import '../open_notification.dart';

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
    final route = routeForNotification(n);
    if (route != null) await Navigator.of(context).push(route);
    if (!mounted) return;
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
    'CHAT' => Icons.chat_bubble_outline,
    'SAFETY' => Icons.emergency_outlined,
    'DISPUTE' => Icons.gavel_rounded,
    'SUPPORT' => Icons.support_agent,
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
        child: _error != null && items == null
            ? ListView(
                padding: const EdgeInsets.all(8),
                children: [
                  LoadProblem(_error!, onRetry: _load, cardHeight: 84),
                ],
              )
            : items == null
            ? const SkeletonList(cardHeight: 84, count: 8)
            : items.isEmpty
            ? ListView(
                children: const [
                  EmptyState(
                    title: 'No notifications yet',
                    message:
                        'News about your rides, payments and messages '
                        'appears here.',
                  ),
                ],
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final n = items[i];
                  final newDay =
                      i == 0 ||
                      !DateUtils.isSameDay(items[i - 1].createdAt, n.createdAt);
                  return AppearIn(
                    key: ValueKey(n.id),
                    index: i,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (newDay)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                            child: Text(
                              Formatters.day(n.createdAt),
                              style: AppText.labelLg,
                            ),
                          ),
                        _card(n),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _card(AppNotification n) {
    final urgent = n.type == 'SAFETY';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: n.isRead ? Colors.white : AppColors.greenTint,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
          onTap: () => _open(n),
          leading: CircleAvatar(
            backgroundColor: urgent
                ? AppColors.errorContainer
                : n.isRead
                ? AppColors.surfaceContainer
                : AppColors.primary,
            child: Icon(
              _icon(n),
              color: urgent
                  ? AppColors.error
                  : n.isRead
                  ? AppColors.primaryDeep
                  : AppColors.accent,
              size: 20,
            ),
          ),
          title: Text(n.title, style: AppText.labelLg),
          subtitle: Text(
            '${n.message}\n${Formatters.time(n.createdAt)}',
            style: AppText.bodySm,
          ),
          trailing: routeForNotification(n) != null
              ? const Icon(Icons.chevron_right, color: AppColors.secondary)
              : null,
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
