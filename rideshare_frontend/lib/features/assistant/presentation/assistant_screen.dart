import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/widgets/brand_bar.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/open_screen.dart';
import '../../home/home_screen.dart';
import '../../rides/presentation/ride_gates.dart';
import '../../safety/presentation/sos_screen.dart';
import '../../maps/data/geo_service.dart';
import '../../rides/presentation/create/ride_details_screen.dart';
import '../../saved/presentation/safe_places_screen.dart';
import '../../saved/presentation/saved_routes_screen.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/route_sketch.dart';
import '../../home/widgets/rides_for_you.dart';
import '../../notifications/notifications_controller.dart';
import '../../notifications/presentation/notifications_screen.dart';
import '../../payments/presentation/money_screen.dart';
import '../../disputes/presentation/disputes_screen.dart';
import '../../rides/data/ride.dart';
import '../../rides/presentation/mine/analytics_screen.dart';
import '../../rides/presentation/ride_detail_screen.dart';
import '../../vehicles/presentation/my_vehicles_screen.dart';
import '../data/assistant_repository.dart';
import '../ride_chat.dart';
import 'support_screen.dart';
import 'talk_widgets.dart';

/// Opens the assistant, then the part of the app the user chose there.
/// [context] must be inside [HomeScreen].
Future<void> openAssistant(BuildContext context) async {
  final screen = await openScreen<String>(
    context,
    AssistantScreen.routeName,
    const AssistantScreen(),
  );
  if (!context.mounted) return;
  switch (screen) {
    case 'sos':
      await SosScreen.open(context);
    case 'offer':
      await openOfferRide(context);
    case 'find':
      HomeScreen.showTab(context, 0);
    case 'saved_routes':
      await const SavedRoutesScreen().open(context);
    case 'safe_places':
      await const SafePlacesScreen().open(context);
    case 'spent':
      await const MoneyScreen(asDriver: false).open(context);
    case 'analytics':
      await const AnalyticsScreen().open(context);
    case 'vehicles':
      await openScreen<void>(
        context,
        MyVehiclesScreen.routeName,
        const MyVehiclesScreen(),
      );
    case 'notifications':
      await openScreen<void>(
        context,
        NotificationsScreen.routeName,
        const NotificationsScreen(),
      );
    case 'reports':
      await openScreen<void>(
        context,
        DisputesScreen.routeName,
        const DisputesScreen(),
      );
    case 'rides':
      HomeScreen.showTab(context, 1);
    case 'reviews' || 'profile':
      HomeScreen.showTab(context, 2);
  }
}

class _Entry {
  _Entry.said(this.text, {this.ready}) : answer = null, failed = true;
  _Entry.mine(this.text) : answer = null, failed = false, ready = null;
  _Entry.answer(AssistantAnswer this.answer)
    : text = answer.text,
      ready = null,
      failed = false;
  _Entry.failed(this.text) : answer = null, failed = true, ready = null;

  final String text;
  final AssistantAnswer? answer;
  final bool failed;
  bool? helped;

  /// A button of this answer was used, so the others no longer fit.
  bool used = false;

  /// A ride that only has to be checked and posted.
  final RideChat? ready;

  bool get mine => answer == null && !failed;
}

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  static const routeName = '/assistant';

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _text = TextEditingController();
  final _entries = <_Entry>[];
  List<String> _suggestions = const [];
  bool _waiting = false;

  /// Running while the assistant collects the parts of a new ride.
  RideChat? _ride;

  AssistantRepository get _repo => context.read<AssistantRepository>();

  @override
  void initState() {
    super.initState();
    _repo
        .suggestions()
        .then((s) {
          if (mounted && _entries.isEmpty) setState(() => _suggestions = s);
        })
        .catchError((_) {}); // typing works without them
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _ask(String text) async {
    text = text.trim();
    if (text.isEmpty || _waiting) return;
    _text.clear();
    setState(() {
      _entries.add(_Entry.mine(text));
      _suggestions = const [];
      _waiting = true;
    });
    try {
      if (_ride != null) {
        await _aboutRide(() => _ride!.answer(text));
        return;
      }
      final answer = await _repo.ask(text);
      if (!mounted) return;
      if (answer.ride case final wish?) {
        setState(() => _entries.add(_Entry.answer(answer)));
        _ride = RideChat(_repo, context.read<GeoService>());
        await _aboutRide(() => _ride!.start(wish));
        return;
      }
      setState(() {
        _entries.add(_Entry.answer(answer));
        _suggestions = answer.suggestions;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _entries.add(_Entry.failed(e.message));
        _suggestions = [text]; // one tap to try again
      });
    } finally {
      if (mounted) setState(() => _waiting = false);
    }
  }

  Future<void> _aboutRide(Future<RideStep> Function() step) async {
    final next = await step();
    if (!mounted) return;
    setState(() {
      _entries.add(_Entry.said(next.text, ready: next.ready ? _ride : null));
      _suggestions = next.choices;
      if (next.over) _ride = null;
    });
  }

  void _check(RideChat ride) => openScreen<void>(
    context,
    RideDetailsScreen.routeName,
    RideDetailsScreen(
      draft: ride.draft,
      departure: ride.departure,
      seats: ride.seats,
    ),
  );

  void _open(String screen) {
    if (screen == 'team') {
      openScreen<void>(context, SupportScreen.routeName, const SupportScreen());
    } else {
      Navigator.pop(context, screen);
    }
  }

  Future<void> _perform(_Entry entry, AssistantAction action) async {
    if (_waiting || entry.used) return;
    if (action.sure case final question?) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(question),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('No'),
            ),
            FilledButton(
              style: action.danger
                  ? FilledButton.styleFrom(backgroundColor: AppColors.error)
                  : null,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Yes'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    setState(() => _waiting = true);
    try {
      final String said;
      if (action.method == 'LANGUAGE') {
        await AppLanguage.choose(Locale(action.data['to'] as String));
        said = action.done;
      } else {
        said = await _repo.perform(action);
      }
      if (!mounted) return;
      setState(() {
        entry.used = true;
        _entries.add(_Entry.said(said));
        _suggestions = const [];
      });
      // Other screens load again when this one has news.
      context.read<NotificationsController?>()?.refresh().ignore();
    } on ApiException catch (e) {
      if (mounted) setState(() => _entries.add(_Entry.failed(e.message)));
    } finally {
      if (mounted) setState(() => _waiting = false);
    }
  }

  void _openRide(Ride ride) => openScreen<void>(
    context,
    RideDetailScreen.routeName,
    RideDetailScreen(ride: ride),
  );

  void _feedback(_Entry entry, bool helped) {
    setState(() => entry.helped = helped);
    _repo.feedback(entry.answer!.id, helped: helped).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[
      const TalkBubble(
        mine: false,
        child: Text(
          'Salam! Ask me anything about your rides, like: how many rides are '
          'on my route? I can also do things for you, like create a ride or '
          'write to your driver. English, Urdu and Roman Urdu all work.',
        ),
      ),
      for (final entry in _entries) _entry(entry),
      if (_waiting) const TalkBubble(mine: false, child: TypingDots()),
      if (_suggestions.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in _suggestions)
                ActionChip(
                  label: Text(s),
                  labelStyle: AppText.labelLg.copyWith(
                    color: AppColors.primaryDeep,
                  ),
                  backgroundColor: AppColors.greenTint,
                  side: BorderSide.none,
                  padding: const EdgeInsets.all(10),
                  onPressed: () => _ask(s),
                ),
            ],
          ),
        ),
    ];
    return Scaffold(
      appBar: BrandBar(
        title: 'Ask RideShare',
        subtitle: 'Your assistant',
        actions: [
          TextButton(
            onPressed: () => _open('team'),
            child: const Text('Our team'),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              itemBuilder: (_, i) => KeyedSubtree(
                key: ValueKey(items.length - 1 - i),
                child: items[items.length - 1 - i],
              ),
            ),
          ),
          TalkComposer(
            controller: _text,
            hint: 'Write your question',
            maxLength: 300,
            onSend: _waiting ? null : _ask,
          ),
        ],
      ),
    );
  }

  Widget _entry(_Entry entry) {
    final answer = entry.answer;
    if (answer == null) {
      final bubble = TalkBubble(mine: entry.mine, child: Text(entry.text));
      final ride = entry.ready;
      if (ride == null) return bubble;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bubble,
          _RideCard(ride, onCheck: () => _check(ride)),
        ],
      );
    }
    final button = switch (answer.screen) {
      'find' => 'Find a ride',
      'rides' => 'Open My Rides',
      'profile' => 'Open my profile',
      'offer' => 'Offer a ride',
      'sos' => 'Open SOS',
      'team' => 'Write to our team',
      'saved_routes' => 'Open my routes',
      'safe_places' => 'Open safe places',
      'spent' => 'Open my spending',
      'analytics' => 'Open my statistics',
      'vehicles' => 'Open my vehicles',
      'notifications' => 'Open notifications',
      'reports' => 'Open my reports',
      'reviews' => 'Open my profile',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TalkBubble(mine: false, child: Text(answer.text)),
        if (answer.rides.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, ride) in answer.rides.indexed)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 12),
                        child: RideTile(
                          ride: ride,
                          first: i == 0,
                          onTap: () => _openRide(ride),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        for (final action in answer.actions)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 4),
            child: _ActionButton(
              action,
              onTap: entry.used || _waiting
                  ? null
                  : () => _perform(entry, action),
            ),
          ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (button != null)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    textStyle: AppText.labelLg,
                    backgroundColor: answer.screen == 'sos'
                        ? AppColors.error
                        : null,
                  ),
                  onPressed: () => _open(answer.screen!),
                  child: Text(button),
                ),
              ),
            for (final (helped, icon, label) in const [
              (true, Icons.thumb_up_outlined, 'This helped'),
              (false, Icons.thumb_down_outlined, 'This did not help'),
            ])
              IconButton(
                tooltip: label,
                iconSize: 19,
                isSelected: entry.helped == helped,
                color: AppColors.onSurfaceVariant,
                selectedIcon: Icon(icon, color: AppColors.secondary),
                onPressed: entry.helped == null
                    ? () => _feedback(entry, helped)
                    : null,
                icon: Icon(icon),
              ),
          ],
        ),
      ],
    );
  }
}

/// Something the assistant can do now.
class _ActionButton extends StatelessWidget {
  const _ActionButton(this.action, {required this.onTap});

  final AssistantAction action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = action.danger ? AppColors.error : AppColors.primary;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        foregroundColor: color,
        backgroundColor: Colors.white,
        side: BorderSide(
          color: onTap == null ? AppColors.surfaceHigh : color,
          width: 1.4,
        ),
        textStyle: AppText.labelLg,
      ),
      onPressed: onTap,
      icon: Icon(
        action.danger ? Icons.close_rounded : Icons.touch_app_outlined,
        size: 20,
      ),
      label: Text(action.label),
    );
  }
}

/// The finished ride, before it is posted.
class _RideCard extends StatelessWidget {
  const _RideCard(this.ride, {required this.onCheck});

  final RideChat ride;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 4, bottom: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      boxShadow: AppColors.softShadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            RouteSketch([ride.from!.position, ride.to!.position], size: 76),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${ride.from!.name} → ${ride.to!.name}',
                    style: AppText.labelLg,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    Formatters.dayTime(ride.departure!),
                    style: AppText.bodyMd,
                  ),
                  Text(
                    ride.seats == 1 ? '1 seat' : '${ride.seats} seats',
                    style: AppText.bodyMd,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onCheck,
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('Check and post'),
        ),
      ],
    ),
  );
}
