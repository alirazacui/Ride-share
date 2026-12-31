import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/open_screen.dart';
import '../../../core/widgets/appear_in.dart';
import '../../../core/widgets/brand_bar.dart';
import '../../../core/widgets/busy_button.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/intro_card.dart';
import '../../../core/widgets/load_problem.dart';
import '../../../core/widgets/route_drive.dart';
import '../../../core/widgets/route_sketch.dart';
import '../../../core/widgets/skeleton.dart';
import '../../rides/presentation/create/route_map_screen.dart';
import '../data/saved_repository.dart';

/// Journeys the user makes often, and whether they want to hear about rides.
class SavedRoutesScreen extends StatefulWidget {
  const SavedRoutesScreen({super.key});

  static const routeName = '/saved-routes';

  Future<void> open(BuildContext context) =>
      openScreen<void>(context, routeName, this);

  @override
  State<SavedRoutesScreen> createState() => _SavedRoutesScreenState();
}

class _SavedRoutesScreenState extends State<SavedRoutesScreen> {
  List<SavedRoute>? _routes;
  String? _error;

  SavedRepository get _repo => context.read<SavedRepository>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final routes = await _repo.routes();
      if (mounted) {
        setState(() {
          _routes = routes;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _add() async {
    final draft = await RouteMapScreen.pick(context, points: 2);
    if (draft == null || !mounted) return;
    final [from, to] = draft.stops;
    await _edit(
      SavedRoute(
        name: '',
        fromName: from.name,
        from: LatLng(from.latitude, from.longitude),
        toName: to.name,
        to: LatLng(to.latitude, to.longitude),
      ),
    );
  }

  Future<void> _edit(SavedRoute route) async {
    final saved = await openScreen<bool>(
      context,
      SavedRouteForm.routeName,
      SavedRouteForm(route: route),
    );
    if (saved == true) _load();
  }

  Future<void> _do(Future<void> Function() change) async {
    try {
      await change();
    } on ApiException catch (e) {
      if (mounted) showNote(context, e.message);
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final routes = _routes;
    return Scaffold(
      appBar: const BrandBar(
        title: 'My routes',
        subtitle: 'We tell you when someone goes your way',
      ),
      floatingActionButton: routes == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _add,
              icon: const Icon(Icons.add_road_rounded),
              label: const Text('Add a route'),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            const IntroCard(
              icon: Icons.notifications_active_rounded,
              around: [
                Icons.home_rounded,
                Icons.school_rounded,
                Icons.directions_car_rounded,
              ],
              title: 'Never miss a ride',
              text:
                  'Save the way you go often, like home to university. When a '
                  'driver posts a ride along it, you know at once.',
            ),
            const SizedBox(height: 16),
            if (_error != null && routes == null)
              LoadProblem(_error!, onRetry: _load, cardHeight: 110)
            else if (routes == null)
              const SkeletonList(cardHeight: 110, count: 3, shrinkWrap: true)
            else if (routes.isEmpty)
              const EmptyState(
                title: 'No routes yet',
                message: 'Mark where you start and where you go on the map.',
              )
            else
              for (final (i, route) in routes.indexed)
                AppearIn(
                  key: ValueKey(route.id),
                  index: i,
                  child: _RouteCard(
                    route: route,
                    onTap: () => _edit(route),
                    onAlerts: (on) => _do(() => _repo.setAlerts(route.id!, on)),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// "Mon, Tue" / "Every day", and the time.
String whenText(SavedRoute route) {
  final names = [
    for (final d in route.days.toList()..sort())
      DateFormat('EEE').format(DateTime(2024, 1, d + 1)), // a Monday
  ];
  final days = names.isEmpty || names.length == 7
      ? 'Every day'
      : names.join(', ');
  final time = route.hour == null
      ? 'any time'
      : Formatters.time(DateTime(2024, 1, 1, route.hour!, route.minute));
  return '$days, $time';
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.route,
    required this.onTap,
    required this.onAlerts,
  });

  final SavedRoute route;
  final VoidCallback onTap;
  final ValueChanged<bool> onAlerts;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      boxShadow: AppColors.softShadow,
    ),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              RouteSketch([route.from, route.to], size: 72),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(route.name, style: AppText.headlineSm),
                    const SizedBox(height: 2),
                    Text(
                      '${route.fromName} → ${route.toName}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodySm,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          size: 15,
                          color: AppColors.secondary,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(whenText(route), style: AppText.labelMd),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Semantics(
                label: tr('Ride alerts'),
                child: Switch(value: route.alerts, onChanged: onAlerts),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Name, days and time of a route. Pops true when something changed.
class SavedRouteForm extends StatefulWidget {
  const SavedRouteForm({super.key, required this.route});

  static const routeName = '/saved-routes/edit';

  final SavedRoute route;

  @override
  State<SavedRouteForm> createState() => _SavedRouteFormState();
}

class _SavedRouteFormState extends State<SavedRouteForm> {
  late final _name = TextEditingController(text: widget.route.name);
  late final _days = {...widget.route.days};
  late TimeOfDay? _time = widget.route.hour == null
      ? null
      : TimeOfDay(hour: widget.route.hour!, minute: widget.route.minute);
  bool _busy = false;
  String? _error;

  bool get _isNew => widget.route.id == null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(SavedRepository repo) change) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await change(context.read<SavedRepository>());
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = e.fieldErrors.values.firstOrNull ?? e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    final old = widget.route;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give your route a name, like University.');
      return;
    }
    _run(
      (repo) => repo.saveRoute(
        SavedRoute(
          id: old.id,
          name: name,
          fromName: old.fromName,
          from: old.from,
          toName: old.toName,
          to: old.to,
          hour: _time?.hour,
          minute: _time?.minute ?? 0,
          days: _days,
          alerts: old.alerts,
        ),
      ),
    );
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 8, minute: 0),
      helpText: tr('When do you leave?'),
    );
    if (picked != null) setState(() => _time = picked);
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    return Scaffold(
      appBar: BrandBar(
        title: _isNew ? 'New route' : 'Edit route',
        subtitle: 'Days and time',
        actions: [
          if (!_isNew)
            IconButton(
              tooltip: tr('Delete route'),
              onPressed: _busy
                  ? null
                  : () => _run((repo) => repo.deleteRoute(route.id!)),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: BusyButton(
            label: 'Save route',
            icon: Icons.check_rounded,
            busy: _busy,
            onPressed: _save,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              boxShadow: AppColors.softShadow,
            ),
            child: Row(
              children: [
                RouteSketch([route.from, route.to], size: 92),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('From', style: AppText.bodySm),
                      Text(route.fromName, style: AppText.labelLg),
                      const SizedBox(height: 8),
                      const Text('To', style: AppText.bodySm),
                      Text(route.toName, style: AppText.labelLg),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _name,
            enabled: !_busy,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Name of this route',
              hintText: 'University',
              prefixIcon: Icon(Icons.bookmark_outline),
              counterText: '',
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (final name in ['University', 'Office', 'Home'])
                ActionChip(
                  label: Text(name),
                  onPressed: () => _name.text = tr(name),
                ),
            ],
          ),
          const SizedBox(height: 20),
          const Text('Which days?', style: AppText.labelLg),
          const SizedBox(height: 4),
          const Text('Choose none for every day.', style: AppText.bodySm),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var d = 0; d < 7; d++)
                Expanded(
                  child: _DayDot(
                    name: DateFormat('EEE').format(DateTime(2024, 1, d + 1)),
                    on: _days.contains(d),
                    onTap: () => setState(
                      () => _days.contains(d) ? _days.remove(d) : _days.add(d),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          const Text('When do you leave?', style: AppText.labelLg),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickTime,
                  icon: const Icon(Icons.schedule_rounded),
                  label: Text(
                    _time == null
                        ? 'Any time'
                        : Formatters.clock(_time!.hour, _time!.minute),
                  ),
                ),
              ),
              if (_time != null)
                IconButton(
                  tooltip: tr('Any time'),
                  onPressed: () => setState(() => _time = null),
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'You hear about rides up to one hour before or after.',
            style: AppText.bodySm,
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            ErrorBanner(_error!),
          ],
        ],
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({required this.name, required this.on, required this.onTap});

  final String name;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        height: 48,
        margin: const EdgeInsets.symmetric(horizontal: 3),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(on ? 24 : 14),
          boxShadow: AppColors.softShadow,
        ),
        child: FittedBox(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              name,
              style: AppText.labelMd.copyWith(
                color: on ? Colors.white : AppColors.primaryDeep,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
