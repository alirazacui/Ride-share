import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/open_screen.dart';
import '../../../../core/widgets/appear_in.dart';
import '../../../../core/widgets/brand_bar.dart';
import '../../../../core/widgets/load_problem.dart';
import '../../../../core/widgets/osm_tiles.dart';
import '../../../../core/widgets/route_drive.dart';
import '../../../../core/widgets/route_sketch.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../data/driver_analytics.dart';
import '../../data/rides_repository.dart';
import '../create/route_map_screen.dart';

/// Rides, people, distance and the routes a driver drove.
class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  static const routeName = '/driver-analytics';

  Future<void> open(BuildContext context) =>
      openScreen<void>(context, routeName, this);

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  DriverAnalytics? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await context.read<RidesRepository>().analytics();
      if (mounted) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    return Scaffold(
      appBar: const BrandBar(
        title: 'Driving statistics',
        subtitle: 'Your rides, people and routes',
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: d == null
            ? _error == null
                  ? const SkeletonList()
                  : ListView(
                      padding: const EdgeInsets.all(8),
                      children: [LoadProblem(_error!, onRetry: _load)],
                    )
            : d.rides == 0
            ? ListView(
                children: const [
                  EmptyState(
                    title: 'No finished rides yet',
                    message:
                        'After your first ride you see here how many people '
                        'you took, how far you drove and what you earned.',
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final (i, part) in [
                    _hero(d),
                    _tiles(d),
                    _WeekCard(d.weekdays),
                    if (d.routes.any((r) => r.line.length > 1)) _map(d),
                  ].indexed)
                    AppearIn(
                      index: i,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: part,
                      ),
                    ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 6, 4, 10),
                    child: Text('Route history', style: AppText.headlineSm),
                  ),
                  for (final (i, route) in d.routes.indexed)
                    AppearIn(
                      index: i,
                      child: _RouteRow(
                        route,
                        share: route.rides / d.routes.first.rides,
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _hero(DriverAnalytics d) => Container(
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
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Finished rides',
                style: AppText.bodyMd.copyWith(color: AppColors.onBrandSoft),
              ),
              _CountUp(
                d.rides,
                style: AppText.headlineLgMobile.copyWith(
                  color: Colors.white,
                  fontSize: 48,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${Formatters.rupees(d.earned)} earned',
                style: AppText.labelLg.copyWith(color: AppColors.accent),
              ),
              Text(
                '${Formatters.rupees(d.perRide)} per ride',
                style: AppText.bodySm.copyWith(color: AppColors.onBrandSoft),
              ),
            ],
          ),
        ),
        _Ring(percent: d.seatsFilledPercent),
      ],
    ),
  );

  Widget _tiles(DriverAnalytics d) => GridView.count(
    crossAxisCount: 2,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    mainAxisSpacing: 12,
    crossAxisSpacing: 12,
    childAspectRatio: 1.45,
    children: [
      _Tile(
        icon: Icons.groups_rounded,
        value: d.passengers,
        label: 'Passengers taken',
        colors: const [Color(0xFFC9F7E0), Color(0xFFEFFFF7)],
      ),
      _Tile(
        icon: Icons.route_rounded,
        value: d.km,
        unit: ' km',
        label: 'Driven together',
        colors: const [Color(0xFFCDEFFA), Color(0xFFF0FBFF)],
      ),
      _Tile(
        icon: Icons.eco_rounded,
        value: d.co2SavedKg,
        unit: ' kg',
        label: 'CO₂ saved, about',
        colors: const [Color(0xFFE2F7C4), Color(0xFFF7FFE9)],
      ),
      _Tile(
        icon: Icons.event_busy_rounded,
        value: d.cancelled,
        label: 'Rides cancelled',
        colors: const [Color(0xFFFFE4C4), Color(0xFFFFF6EA)],
      ),
    ],
  );

  Widget _map(DriverAnalytics d) {
    final lines = [
      for (final r in d.routes)
        if (r.line.length > 1) r,
    ];
    final all = [for (final r in lines) ...r.line];
    return Container(
      height: 230,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
        color: AppColors.greenTint,
      ),
      clipBehavior: Clip.antiAlias,
      child: FlutterMap(
        options: MapOptions(
          initialCameraFit: CameraFit.coordinates(
            coordinates: all,
            padding: const EdgeInsets.all(30),
            maxZoom: 14,
          ),
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.pinchZoom | InteractiveFlag.doubleTapZoom,
          ),
        ),
        children: [
          if (RouteMapScreen.showTiles) const OsmTiles(),
          PolylineLayer(
            polylines: [
              // The most driven route on top, and thicker.
              for (final r in lines.reversed)
                Polyline(
                  points: r.line,
                  strokeWidth: 3 + 5 * r.rides / lines.first.rides,
                  color: AppColors.secondary.withValues(alpha: .75),
                  borderStrokeWidth: 1.5,
                  borderColor: Colors.white,
                ),
            ],
          ),
          MarkerLayer(
            markers: [
              for (final r in lines) ...[
                _dot(r.line.first, AppColors.primary),
                _dot(r.line.last, const Color(0xFFC62828)),
              ],
            ],
          ),
          const Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: EdgeInsets.all(6),
              child: Text('© OpenStreetMap', style: TextStyle(fontSize: 9)),
            ),
          ),
        ],
      ),
    );
  }

  static Marker _dot(LatLng at, Color color) => Marker(
    point: at,
    width: 14,
    height: 14,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
    ),
  );
}

class _CountUp extends StatelessWidget {
  const _CountUp(this.value, {required this.style, this.unit = ''});

  final int value;
  final String unit;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.toDouble()),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 900),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => Text(
      '${NumberFormat.decimalPattern('en_PK').format(v.round())}$unit',
      style: style,
    ),
  );
}

class _Ring extends StatelessWidget {
  const _Ring({required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: percent / 100),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 1200),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => SizedBox.square(
      dimension: 112,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.square(
            dimension: 108,
            child: CircularProgressIndicator(
              value: v,
              strokeWidth: 10,
              strokeCap: StrokeCap.round,
              color: AppColors.accent,
              backgroundColor: const Color(0x33FFFFFF),
              semanticsLabel: tr('Seats filled'),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${(v * 100).round()}%',
                style: AppText.headlineSm.copyWith(color: Colors.white),
              ),
              Text(
                'seats filled',
                style: AppText.labelSm.copyWith(color: AppColors.onBrandSoft),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.value,
    required this.label,
    required this.colors,
    this.unit = '',
  });

  final IconData icon;
  final int value;
  final String unit;
  final String label;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ),
      borderRadius: BorderRadius.circular(22),
      boxShadow: AppColors.softShadow,
    ),
    child: FittedBox(
      alignment: AlignmentDirectional.centerStart,
      fit: BoxFit.scaleDown,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.primary, size: 26),
          const SizedBox(height: 8),
          _CountUp(value, unit: unit, style: AppText.headlineLgMobile),
          Text(label, style: AppText.bodySm),
        ],
      ),
    ),
  );
}

/// Which weekdays this driver drives.
class _WeekCard extends StatelessWidget {
  const _WeekCard(this.counts);

  final List<int> counts;

  @override
  Widget build(BuildContext context) {
    final top = counts.fold(1, (a, b) => b > a ? b : a);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Rides by weekday', style: AppText.labelLg),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (d, n) in counts.indexed)
                Expanded(
                  child: Column(
                    children: [
                      Text(n == 0 ? '' : '$n', style: AppText.labelMd),
                      const SizedBox(height: 4),
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: n / top),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : Duration(milliseconds: 500 + 80 * d),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, _) => Container(
                          height: 4 + 76 * v,
                          width: 22,
                          decoration: BoxDecoration(
                            color: n == 0
                                ? AppColors.greenTint
                                : n == top
                                ? AppColors.primary
                                : AppColors.secondaryFixedDim,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        DateFormat('EEE').format(DateTime(2024, 1, d + 1)),
                        maxLines: 1,
                        style: AppText.bodySm,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RouteRow extends StatelessWidget {
  const _RouteRow(this.route, {required this.share});

  final DrivenRoute route;

  /// Compared with the most driven route.
  final double share;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      boxShadow: AppColors.softShadow,
    ),
    child: Row(
      children: [
        RouteSketch(route.line, size: 68),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${route.from} → ${route.to}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.labelLg,
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: share,
                  minHeight: 6,
                  color: AppColors.secondary,
                  backgroundColor: AppColors.greenTint,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Last on ${Formatters.day(route.last)}',
                style: AppText.bodySm,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('${route.rides}×', style: AppText.headlineSm),
            Text(Formatters.rupees(route.earned), style: AppText.labelMd),
          ],
        ),
      ],
    ),
  );
}
