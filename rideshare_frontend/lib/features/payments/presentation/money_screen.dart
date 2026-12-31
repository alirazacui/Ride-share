import 'package:intl/intl.dart';

import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/widgets/brand_bar.dart';
import '../../rides/presentation/mine/analytics_screen.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/appear_in.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/load_problem.dart';
import '../../../core/widgets/route_drive.dart';
import '../../../core/widgets/skeleton.dart';
import '../../bookings/presentation/booking_screen.dart';
import '../data/payment.dart';
import '../data/payments_repository.dart';

/// My earnings ([asDriver]) or My spending. Everybody has both, because any
/// user can drive one day and be a passenger the next.
class MoneyScreen extends StatefulWidget {
  const MoneyScreen({super.key, required this.asDriver});

  static const routeName = '/money';

  final bool asDriver;

  Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: routeName),
      builder: (_) => this,
    ),
  );

  @override
  State<MoneyScreen> createState() => _MoneyScreenState();
}

class _MoneyScreenState extends State<MoneyScreen> {
  MoneySummary? _summary;
  List<PaymentLine> _lines = const [];
  bool _hasMore = false;
  bool _loadingMore = false;
  int _page = 1;
  String? _error;

  PaymentsRepository get _repo => context.read<PaymentsRepository>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final summaryLoad = _repo.summary(asDriver: widget.asDriver);
      final listLoad = _repo.list(asDriver: widget.asDriver);
      await Future.wait([summaryLoad, listLoad]);
      final summary = await summaryLoad;
      final (lines, hasMore) = await listLoad;
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _lines = lines;
        _hasMore = hasMore;
        _page = 1;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _more() async {
    setState(() => _loadingMore = true);
    try {
      final (lines, hasMore) = await _repo.list(
        asDriver: widget.asDriver,
        page: _page + 1,
      );
      if (!mounted) return;
      setState(() {
        _lines = [..._lines, ...lines];
        _hasMore = hasMore;
        _page++;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _openBooking(PaymentLine line) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: BookingScreen.routeName),
        builder: (_) =>
            BookingScreen(bookingId: line.bookingId, asDriver: widget.asDriver),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    return Scaffold(
      appBar: BrandBar(
        title: widget.asDriver ? 'My earnings' : 'My spending',
        actions: [
          if (widget.asDriver)
            IconButton(
              tooltip: tr('Driving statistics'),
              onPressed: () => const AnalyticsScreen().open(context),
              icon: const Icon(Icons.insights_rounded),
            ),
        ],
        subtitle: widget.asDriver
            ? 'Money from your passengers'
            : 'Money for your rides',
      ),
      body: s == null && _error == null
          ? const SkeletonList()
          : s == null
          ? SingleChildScrollView(
              padding: const EdgeInsets.all(8),
              child: LoadProblem(_error!, onRetry: _load),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  if (_error != null) ...[
                    ErrorBanner(_error!),
                    const SizedBox(height: 12),
                  ],
                  AppearIn(child: _total(s)),
                  if (s.waiting > 0) ...[
                    const SizedBox(height: 12),
                    AppearIn(index: 1, child: _waiting(s)),
                  ],
                  const SizedBox(height: 12),
                  AppearIn(index: 2, child: _MonthsCard(s.months)),
                  const SizedBox(height: 20),
                  Text(
                    widget.asDriver ? 'Rides you drove' : 'Rides you took',
                    style: AppText.headlineSm,
                  ),
                  const SizedBox(height: 8),
                  if (_lines.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        widget.asDriver
                            ? 'Nothing yet. Money appears here when a '
                                  'passenger pays you after a ride.'
                            : 'Nothing yet. Rides you pay for appear here.',
                        style: AppText.bodyMd,
                      ),
                    ),
                  for (final line in _lines) _tile(line),
                  if (_hasMore)
                    TextButton(
                      onPressed: _loadingMore ? null : _more,
                      child: Text(_loadingMore ? 'Loading…' : 'Show more'),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _total(MoneySummary s) {
    Widget fact(String label, int amount) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppText.bodySm.copyWith(color: AppColors.secondaryContainer),
          ),
          Text(
            Formatters.rupees(amount),
            style: AppText.headlineSm.copyWith(color: Colors.white),
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppColors.brandGradient,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.asDriver ? 'You have earned' : 'You have spent',
            style: AppText.bodyMd.copyWith(color: AppColors.secondaryContainer),
          ),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: s.total.toDouble()),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (_, value, _) => Text(
              Formatters.rupees(value.round()),
              style: AppText.headlineLgMobile.copyWith(
                fontSize: 40,
                height: 1.25,
                color: Colors.white,
              ),
            ),
          ),
          Text(
            'on ${s.rides} paid booking${s.rides == 1 ? '' : 's'}',
            style: AppText.bodyMd.copyWith(color: AppColors.secondaryContainer),
          ),
          const RouteDrive(height: 56, color: AppColors.accent),
          const SizedBox(height: 10),
          Row(
            children: [fact('Today', s.today), fact('This month', s.thisMonth)],
          ),
          const SizedBox(height: 12),
          Row(children: [fact('Cash', s.cash), fact('Bank or wallet', s.bank)]),
        ],
      ),
    );
  }

  Widget _waiting(MoneySummary s) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.amberTint,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Text(
      '${Formatters.rupees(s.waiting)} is not confirmed yet. It is added when '
      'both of you confirm the payment.',
      style: AppText.bodyMd,
    ),
  );

  Widget _tile(PaymentLine line) {
    final (note, color) = switch (line.status) {
      'COMPLETED' => (methodLabel(line.method), AppColors.onSurfaceVariant),
      'PENDING' => (
        widget.asDriver ? 'Not paid yet' : 'Pay now',
        AppColors.tertiary,
      ),
      'PASSENGER_CONFIRMED' => (
        widget.asDriver ? 'Confirm it' : 'Waiting for driver',
        AppColors.tertiary,
      ),
      'IN_REVIEW' => ('Being checked', AppColors.tertiary),
      'NOT_RECEIVED' => ('Not received', AppColors.error),
      _ => ('Not paid', AppColors.error),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () => _openBooking(line),
          title: Text(
            line.other,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.labelLg,
          ),
          subtitle: Text(
            '${line.routeName}\n${Formatters.dayTime(line.rideTime)}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.bodySm,
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(Formatters.rupees(line.amount), style: AppText.labelLg),
              Text(note, style: AppText.bodySm.copyWith(color: color)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The last six months as bars. Tap a month to read its amount.
class _MonthsCard extends StatefulWidget {
  const _MonthsCard(this.months);

  final List<(DateTime, int)> months;

  @override
  State<_MonthsCard> createState() => _MonthsCardState();
}

class _MonthsCardState extends State<_MonthsCard> {
  late int _selected = widget.months.length - 1;

  /// The bars start flat and grow right after the first frame.
  bool _grown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _grown = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final months = widget.months;
    final top = months.fold(0, (max, m) => m.$2 > max ? m.$2 : max);
    final (month, amount) = months[_selected];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(DateFormat('MMMM yyyy').format(month), style: AppText.bodyMd),
          Text(Formatters.rupees(amount), style: AppText.headlineSm),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < months.length; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == _selected,
                    label:
                        '${DateFormat('MMMM').format(months[i].$1)}, '
                        '${Formatters.rupees(months[i].$2)}',
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _selected = i),
                      child: Column(
                        children: [
                          SizedBox(
                            height: 96,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: AnimatedContainer(
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : Duration(milliseconds: 420 + 70 * i),
                                curve: Curves.easeOutCubic,
                                width: 22,
                                height: !_grown
                                    ? 2
                                    : months[i].$2 == 0
                                    ? 2
                                    : (96 * months[i].$2 / top).clamp(6, 96),
                                decoration: BoxDecoration(
                                  color: i == _selected
                                      ? AppColors.primary
                                      : AppColors.secondaryFixedDim,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const Divider(height: 1),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              DateFormat('MMM').format(months[i].$1),
                              style: i == _selected
                                  ? AppText.labelMd
                                  : AppText.bodySm,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
