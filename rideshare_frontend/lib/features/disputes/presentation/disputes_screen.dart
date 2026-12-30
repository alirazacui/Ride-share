import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/open_screen.dart';
import '../../../core/widgets/appear_in.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/route_drive.dart';
import '../../../core/widgets/section_card.dart';
import '../../../core/widgets/status_pill.dart';
import '../data/blocks_repository.dart';
import '../data/disputes_repository.dart';
import 'dispute_screen.dart';

/// Loads a list, with retry, pull to refresh and an empty page.
class _ListPage<T> extends StatefulWidget {
  const _ListPage({
    required this.title,
    required this.load,
    required this.empty,
    required this.item,
  });

  final String title;
  final Future<List<T>> Function() load;
  final Widget empty;
  final Widget Function(T item, VoidCallback reload) item;

  @override
  State<_ListPage<T>> createState() => _ListPageState<T>();
}

class _ListPageState<T> extends State<_ListPage<T>> {
  List<T>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.load();
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: Text(widget.title, style: AppText.headlineSm)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_error != null)
              ErrorBanner(_error!, actionLabel: 'Retry', onAction: _load)
            else if (items == null)
              const Padding(
                padding: EdgeInsets.only(top: 120),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (items.isEmpty)
              widget.empty
            else
              for (final (i, item) in items.indexed)
                AppearIn(
                  index: i,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SectionCard(children: [widget.item(item, _load)]),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class DisputesScreen extends StatelessWidget {
  const DisputesScreen({super.key});

  static const routeName = '/disputes';

  @override
  Widget build(BuildContext context) => _ListPage<Dispute>(
    title: 'My reports',
    load: context.read<DisputesRepository>().list,
    empty: const EmptyState(
      title: 'No reports',
      message:
          'If something goes wrong on a ride, open that booking and choose '
          '"Report a problem" from the menu.',
    ),
    item: (d, reload) {
      final (icon, color, tint, title, _) = disputeState(d);
      return LinkRow(
        icon: icon,
        color: color == AppColors.error ? AppColors.onErrorContainer : color,
        tint: tint,
        title: d.categoryLabel,
        subtitle: Text(
          '${d.other} • ${Formatters.day(d.createdAt)}\n${d.route}',
        ),
        trailing: StatusPill(label: title, color: color),
        onTap: () async {
          await openScreen<void>(
            context,
            DisputeScreen.routeName,
            DisputeScreen(disputeId: d.id),
          );
          reload();
        },
      );
    },
  );
}

class BlockedPeopleScreen extends StatelessWidget {
  const BlockedPeopleScreen({super.key});

  static const routeName = '/blocked';

  @override
  Widget build(BuildContext context) {
    final repo = context.read<BlocksRepository>();
    return _ListPage<BlockedPerson>(
      title: 'Blocked people',
      load: repo.list,
      empty: const EmptyState(
        title: 'Nobody is blocked',
        message:
            'To block someone, open a booking with them and choose "Block" '
            'from the menu.',
      ),
      item: (p, reload) => LinkRow(
        icon: Icons.person_off_outlined,
        title: p.name,
        subtitle: Text('Blocked on ${Formatters.day(p.since)}'),
        trailing: TextButton(
          onPressed: () async {
            try {
              await repo.unblock(p.id);
              if (context.mounted) showNote(context, '${p.name} is unblocked.');
            } on ApiException catch (e) {
              if (context.mounted) showNote(context, e.message);
            }
            reload();
          },
          child: const Text('Unblock'),
        ),
      ),
    );
  }
}

/// "Report a problem" and "Block", for the app bar of a booking.
class ReportMenu extends StatelessWidget {
  const ReportMenu({
    super.key,
    required this.name,
    required this.canReport,
    required this.onReport,
    required this.onBlocked,
    required this.bookingId,
  });

  final int bookingId;
  final String name;
  final bool canReport;
  final VoidCallback onReport;
  final VoidCallback onBlocked;

  Future<void> _block(BuildContext context) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Block $name?'),
        content: Text(
          'You will not see each other\'s rides any more, and open requests '
          'between you end. A ride you already agreed on stays; cancel it if '
          'you do not want to go. $name is not told.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Go back'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Block'),
          ),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    try {
      await context.read<BlocksRepository>().block(bookingId);
      if (context.mounted) showNote(context, '$name is blocked.');
      onBlocked();
    } on ApiException catch (e) {
      if (context.mounted) showNote(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: 'Report or block',
    color: Colors.white,
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      if (canReport)
        PopupMenuItem(value: onReport, child: const Text('Report a problem')),
      PopupMenuItem(value: () => _block(context), child: Text('Block $name')),
    ],
  );
}
