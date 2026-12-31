import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../../core/widgets/osm_tiles.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/text_input_dialog.dart';
import '../../../maps/data/geo_service.dart';
import '../../data/rides_repository.dart';
import 'ride_details_screen.dart';

/// Step 1 of "Create ride": a full-screen map. The driver searches or taps
/// the map to drop 2+ stops (start = green, stops = orange, end = red).
class RouteMapScreen extends StatefulWidget {
  const RouteMapScreen({super.key, this.points});

  /// Null: step 1 of a new ride. Otherwise exactly this many points are chosen
  /// (1 a place, 2 a route) and returned.
  final int? points;

  /// Lets the user choose [points] points; null when they go back.
  static Future<RouteDraft?> pick(
    BuildContext context, {
    required int points,
  }) => Navigator.of(context).push<RouteDraft>(
    MaterialPageRoute(
      settings: const RouteSettings(name: '/pick-on-map'),
      builder: (_) => RouteMapScreen(points: points),
    ),
  );

  static const routeName = '/create-ride/route';

  /// Tests turn this off so no map tiles are downloaded.
  static bool showTiles = true;

  @override
  State<RouteMapScreen> createState() => _RouteMapScreenState();
}

class _Stop {
  _Stop(this.id, this.position);

  final int id;
  final LatLng position;
  String name = 'Finding place name…';
  String address = '';
  bool resolving = true;
}

class _RouteMapScreenState extends State<RouteMapScreen> {
  static const _lahore = LatLng(31.5204, 74.3587);
  int get maxStops => widget.points ?? 15;

  static const startColor = Color(0xFF2E7D32);
  static const middleColor = Color(0xFFEF6C00);
  static const endColor = Color(0xFFC62828);

  final _map = MapController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final List<_Stop> _stops = [];
  int _nextId = 0;

  List<Place> _results = const [];
  bool _searching = false;
  Timer? _searchDebounce;

  RoadRoute? _road;
  bool _routing = false;
  Timer? _routeDebounce;
  bool _locating = false;

  GeoService get _geo => context.read<GeoService>();

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _centerOnMe(quiet: true),
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _routeDebounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------
  // Stops
  // -------------------------------------------------------------------
  Future<void> _addStop(LatLng point, {Place? known}) async {
    if (widget.points == 1) {
      _stops.clear(); // tapping again moves the place
    } else if (_stops.length >= maxStops) {
      _toast(
        widget.points == null
            ? 'A ride can have at most $maxStops stops.'
            : 'Remove a point first to choose another one.',
      );
      return;
    }
    final stop = _Stop(_nextId++, point);
    if (known != null) {
      stop
        ..name = known.name
        ..address = known.address
        ..resolving = false;
    }
    setState(() => _stops.add(stop));
    _scheduleRoute();
    if (known == null) {
      final place = await _geo.reverse(point);
      if (!mounted) return;
      setState(() {
        stop
          ..name = place.name
          ..address = place.address
          ..resolving = false;
      });
    }
  }

  void _removeStop(_Stop stop) {
    setState(() => _stops.remove(stop));
    _scheduleRoute();
  }

  /// [newIndex] is already adjusted for the removed item (onReorderItem).
  void _reorder(int oldIndex, int newIndex) {
    setState(() => _stops.insert(newIndex, _stops.removeAt(oldIndex)));
    _scheduleRoute();
  }

  Future<void> _rename(_Stop stop) async {
    final name = await showTextInputDialog(
      context,
      title: 'Stop name',
      initialText: stop.name,
      hint: 'e.g. Kalma Chowk',
      confirmLabel: 'Save',
      maxLength: 200,
      allowEmpty: false,
    );
    if (name != null && name.isNotEmpty) setState(() => stop.name = name);
  }

  void _clearAll() {
    _routeDebounce?.cancel();
    setState(() {
      _stops.clear();
      _road = null;
      _routing = false;
    });
  }

  // -------------------------------------------------------------------
  // Road route (OSRM), debounced
  // -------------------------------------------------------------------
  void _scheduleRoute() {
    _routeDebounce?.cancel();
    if (_stops.length < 2) {
      setState(() {
        _road = null;
        _routing = false;
      });
      return;
    }
    setState(() {
      _road = null; // belongs to the old stops
      _routing = true;
    });
    _routeDebounce = Timer(const Duration(milliseconds: 500), () async {
      final points = [for (final s in _stops) s.position];
      RoadRoute? road;
      try {
        road = await _geo.route(points);
      } catch (_) {
        // Routing failed: straight lines are used instead.
      }
      if (!mounted) return;
      // Ignore answers for an older set of stops.
      final current = [for (final s in _stops) s.position];
      if (current.length != points.length ||
          !List.generate(
            points.length,
            (i) => points[i] == current[i],
          ).every((x) => x)) {
        return;
      }
      setState(() {
        _road = road;
        _routing = false;
      });
    });
  }

  // -------------------------------------------------------------------
  // Search (Nominatim), debounced
  // -------------------------------------------------------------------
  void _onSearchChanged(String text) {
    _searchDebounce?.cancel();
    if (text.trim().length < 3) {
      setState(() {
        _results = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _searchDebounce = Timer(const Duration(milliseconds: 600), () async {
      try {
        final results = await _geo.search(text);
        if (!mounted || _search.text != text) return;
        setState(() => _results = results);
      } catch (_) {
        if (mounted) setState(() => _results = const []);
      } finally {
        if (mounted) setState(() => _searching = false);
      }
    });
  }

  void _choose(Place place) {
    FocusScope.of(context).unfocus();
    _search.clear();
    setState(() => _results = const []);
    _map.move(place.position, 15);
    _addStop(place.position, known: place);
  }

  // -------------------------------------------------------------------
  // Location
  // -------------------------------------------------------------------
  Future<void> _centerOnMe({bool quiet = false}) async {
    setState(() => _locating = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && !quiet) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (!quiet) _toast('Allow location access to centre the map on you.');
        return;
      }
      final position = quiet
          ? await Geolocator.getLastKnownPosition()
          : await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(
                timeLimit: Duration(seconds: 15),
              ),
            );
      if (position != null && mounted) {
        _map.move(LatLng(position.latitude, position.longitude), 15);
      }
    } catch (_) {
      if (!quiet) _toast('Could not get your location.');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  void _next() {
    final draft = RouteDraft(
      stops: [
        for (final s in _stops)
          StopInput(
            name: s.name,
            address: s.address,
            latitude: s.position.latitude,
            longitude: s.position.longitude,
          ),
      ],
      road: _road,
    );
    if (widget.points != null) return Navigator.pop(context, draft);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: RideDetailsScreen.routeName),
        builder: (_) => RideDetailsScreen(draft: draft),
      ),
    );
  }

  Color _colorFor(int index) {
    if (index == 0) return startColor;
    if (index == _stops.length - 1 && _stops.length > 1) return endColor;
    return middleColor;
  }

  // -------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final line = _road?.points ?? [for (final s in _stops) s.position];
    // Wait for the road route, or the fare would use the previous stops' distance.
    final canContinue =
        _stops.length >= (widget.points ?? 2) &&
        !_routing &&
        _stops.every((s) => !s.resolving);

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _lahore,
              initialZoom: 12,
              onTap: (_, point) {
                if (_searchFocus.hasFocus) {
                  FocusScope.of(context).unfocus();
                  return;
                }
                _addStop(point);
              },
            ),
            children: [
              if (RouteMapScreen.showTiles) const OsmTiles(),
              if (line.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: line,
                      strokeWidth: 5,
                      color: AppColors.secondary,
                      borderStrokeWidth: 2,
                      borderColor: Colors.white,
                      // Dashed = straight lines (road route not available yet).
                      pattern: _road == null
                          ? StrokePattern.dashed(segments: const [10, 8])
                          : const StrokePattern.solid(),
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  for (var i = 0; i < _stops.length; i++)
                    Marker(
                      point: _stops[i].position,
                      width: 40,
                      height: 48,
                      alignment: Alignment.topCenter,
                      child: _Pin(color: _colorFor(i), label: '${i + 1}'),
                    ),
                ],
              ),
              const Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.all(4),
                  child: Text('© OpenStreetMap', style: TextStyle(fontSize: 9)),
                ),
              ),
            ],
          ),

          // Top bar: back, search, menu
          Positioned(
            top: top + 8,
            left: 12,
            right: 12,
            child: Column(
              children: [
                Row(
                  children: [
                    _RoundButton(
                      icon: Icons.arrow_back,
                      tooltip: tr('Back'),
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: _searchField()),
                    const SizedBox(width: 8),
                    _menu(),
                  ],
                ),
                if (_searchFocus.hasFocus && _results.isNotEmpty)
                  _resultsList(),
              ],
            ),
          ),

          // My location
          Positioned(
            right: 12,
            bottom: _panelHeight(context) + 16,
            child: _RoundButton(
              icon: Icons.my_location,
              tooltip: tr('Centre on my location'),
              busy: _locating,
              onTap: () => _centerOnMe(),
            ),
          ),

          // Bottom panel
          Positioned(left: 0, right: 0, bottom: 0, child: _panel(canContinue)),
        ],
      ),
    );
  }

  double _panelHeight(BuildContext context) {
    final rows = _stops.isEmpty ? 1 : _stops.length;
    final listHeight = (rows * 56.0).clamp(
      56.0,
      MediaQuery.sizeOf(context).height * 0.3,
    );
    return 150 + listHeight;
  }

  Widget _searchField() {
    return Material(
      elevation: 3,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(28),
      color: Colors.white,
      child: TextField(
        controller: _search,
        focusNode: _searchFocus,
        textInputAction: TextInputAction.search,
        onChanged: _onSearchChanged,
        style: AppText.bodyMd,
        decoration: InputDecoration(
          hintText: 'Search a place, road or landmark',
          filled: false,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _searching
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : _search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: tr('Clear'),
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _search.clear();
                    _onSearchChanged('');
                  },
                ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }

  Widget _resultsList() {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      constraints: const BoxConstraints(maxHeight: 280),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: _results.length,
        separatorBuilder: (_, _) => const Divider(height: 1, indent: 56),
        itemBuilder: (_, i) {
          final place = _results[i];
          return ListTile(
            leading: const Icon(
              Icons.place_outlined,
              color: AppColors.secondary,
            ),
            title: Text(place.name, style: AppText.labelLg),
            subtitle: Text(
              place.address,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.bodySm,
            ),
            onTap: () => _choose(place),
          );
        },
      ),
    );
  }

  Widget _menu() {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 3,
      shadowColor: Colors.black26,
      child: PopupMenuButton<String>(
        tooltip: tr('Menu'),
        icon: const Icon(Icons.more_vert, color: AppColors.onSurface),
        onSelected: (value) {
          if (value == 'clear') _clearAll();
          if (value == 'me') _centerOnMe();
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'me',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.my_location),
              title: Text('My location'),
            ),
          ),
          PopupMenuItem(
            value: 'clear',
            enabled: _stops.isNotEmpty,
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.delete_sweep_outlined),
              title: Text('Clear all stops'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel(bool canContinue) {
    final hint = switch ((widget.points, _stops.length)) {
      (1, _) => 'Tap the map or search. Tap again to move it.',
      (2, 0) => 'Tap where you start.',
      (2, 1) => 'Now tap where you go.',
      (2, _) => 'Drag ☰ to swap the two.',
      (_, 0) => 'Tap the map (or search) to set where your ride starts.',
      (_, 1) =>
        'Now tap where you are going. Add stops in between if you like.',
      _ => 'Tap the map to add more stops. Drag ☰ to reorder.',
    };
    final road = _road;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: Color(0x29000000),
            blurRadius: 24,
            offset: Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.points == 1 ? 'Choose the place' : 'Your route',
                      style: AppText.headlineSm,
                    ),
                  ),
                  if (_routing)
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else if (road != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.secondaryContainer.withValues(
                          alpha: 0.5,
                        ),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${Formatters.km(road.distanceKm)} • '
                        '${Formatters.duration(road.durationMinutes)}',
                        style: AppText.labelSm.copyWith(
                          color: AppColors.secondary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(hint, style: AppText.bodySm),
              const SizedBox(height: 8),
              if (_stops.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.3,
                  ),
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    buildDefaultDragHandles: false,
                    itemCount: _stops.length,
                    onReorderItem: _reorder,
                    itemBuilder: (context, i) => _stopTile(i),
                  ),
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: canContinue ? _next : null,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.arrow_forward),
                label: Text(
                  widget.points == 1
                      ? 'Use this place'
                      : _stops.length < 2
                      ? 'Add at least 2 points'
                      : widget.points == 2
                      ? 'Use this route'
                      : 'Next: ride details (${_stops.length} stops)',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stopTile(int i) {
    final stop = _stops[i];
    final label = widget.points == 1
        ? 'Place'
        : i == 0
        ? 'Start'
        : (i == _stops.length - 1 && _stops.length > 1 ? 'End' : 'Stop $i');
    return Material(
      key: ValueKey(stop.id),
      color: Colors.white,
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            ReorderableDragStartListener(
              index: i,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Icon(Icons.drag_indicator, color: AppColors.outline),
              ),
            ),
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: _colorFor(i),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: InkWell(
                onTap: stop.resolving ? null : () => _rename(stop),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr(label).toUpperCase(), style: AppText.fieldLabel),
                    Text(
                      stop.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.labelLg.copyWith(
                        color: stop.resolving ? AppColors.outline : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: tr('Rename'),
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: stop.resolving ? null : () => _rename(stop),
            ),
            IconButton(
              tooltip: tr('Remove stop'),
              icon: const Icon(Icons.close, size: 20),
              onPressed: () => _removeStop(stop),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stops picked on the map, handed to the details step.
class RouteDraft {
  const RouteDraft({required this.stops, this.road});

  final List<StopInput> stops;
  final RoadRoute? road;
}

class _Pin extends StatelessWidget {
  const _Pin({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        Icon(
          Icons.location_on,
          size: 44,
          color: color,
          shadows: const [Shadow(color: Colors.black38, blurRadius: 6)],
        ),
        Positioned(
          top: 9,
          child: Text(
            label,
            style: AppText.labelSm.copyWith(color: Colors.white, fontSize: 12),
          ),
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 3,
      shadowColor: Colors.black26,
      child: IconButton(
        tooltip: tooltip,
        onPressed: busy ? null : onTap,
        icon: busy
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(icon, color: AppColors.onSurface),
      ),
    );
  }
}
