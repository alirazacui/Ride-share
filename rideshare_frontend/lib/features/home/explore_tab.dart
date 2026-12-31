import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/widgets/appear_in.dart';
import '../../core/widgets/section_card.dart';
import '../assistant/presentation/assistant_screen.dart';
import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/location_service.dart';
import '../../core/widgets/load_problem.dart';
import '../auth/auth_controller.dart';
import '../profile/presentation/profile_status_banner.dart';
import '../rides/data/ride.dart';
import '../rides/data/ride_query.dart';
import '../rides/data/rides_repository.dart';
import '../notifications/notifications_controller.dart';
import '../rides/presentation/ride_detail_screen.dart';
import '../rides/presentation/ride_gates.dart';
import 'widgets/home_sections.dart';
import 'widgets/ride_card.dart';
import 'widgets/rides_for_you.dart';
import 'widgets/search_widgets.dart';

/// Home / Explore: greeting, search, preferences and the list of upcoming
/// rides from the backend (follows assets/main ride screen/).
class ExploreTab extends StatefulWidget {
  const ExploreTab({super.key, required this.onOpenProfile});

  final VoidCallback onOpenProfile;

  @override
  State<ExploreTab> createState() => _ExploreTabState();
}

class _ExploreTabState extends State<ExploreTab> {
  static const _previewCount = 3; // cards shown before "See all"

  RideQuery _query = const RideQuery();
  final List<Ride> _rides = [];
  int _total = 0;
  RidesForUser? _forYou;

  /// About where the phone is; null until it is known.
  LatLng? _here;
  bool _everywhere = false; // the user asked for rides in all of Pakistan

  /// A route search decides by itself where the rides are.
  LatLng? get _near => _everywhere || _query.hasRoute ? null : _here;

  /// The floating bar makes room while the user scrolls down.
  bool _barHidden = false;

  bool _onScroll(UserScrollNotification n) {
    if (n.metrics.axis == Axis.vertical &&
        n.direction != ScrollDirection.idle) {
      final hide = n.direction == ScrollDirection.reverse;
      if (hide != _barHidden) setState(() => _barHidden = hide);
    }
    return false;
  }

  int? _upcomingCount; // for the greeting card (unfiltered)
  int _page = 1;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _locating = false;
  bool _showAll = false;
  String? _error;

  RidesRepository get _repo => context.read<RidesRepository>();

  bool get _filtered =>
      _query.hasRoute ||
      _query.hasPreferences ||
      _query.date != null ||
      _query.seats > 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // The position usually arrives at once; do not hold the list for it.
      final found = _locate();
      await found.timeout(const Duration(seconds: 2), onTimeout: () => false);
      if (!mounted) return;
      final waiting = _here == null;
      _load().ignore();
      if (waiting && await found && mounted) _load().ignore();
    });
  }

  Future<bool> _locate() async {
    final here = await context.read<LocationService?>()?.area();
    if (here == null || !mounted) return false;
    _here = here;
    return true;
  }

  void _showEverywhere(bool on) {
    setState(() => _everywhere = on);
    _load();
  }

  /// Extra, so a failure simply shows nothing.
  Future<void> _loadForYou() async {
    try {
      final forYou = await _repo.recommended(near: _near);
      if (mounted) setState(() => _forYou = forYou);
    } on ApiException catch (_) {}
  }

  int _request = 0; // answers to an older question are ignored

  Future<void> _load() async {
    final request = ++_request;
    final auth = context.read<AuthController>();
    if (auth.user == null) auth.refreshUser().ignore(); // started offline
    if (!_filtered) _loadForYou().ignore();
    setState(() {
      // Without internet the skeleton stays until something arrives.
      if (_error != ApiException.offline) {
        _loading = true;
        _error = null;
      }
    });
    try {
      final page = await _repo.browse(_query, near: _near);
      if (!mounted || request != _request) return;
      setState(() {
        _error = null;
        _page = 1;
        _rides
          ..clear()
          ..addAll(page.rides);
        _total = page.total;
        _hasMore = page.hasMore;
        if (!_filtered) _upcomingCount = page.total;
        // Search results are shown in full; the default feed starts collapsed.
        _showAll = _query.hasRoute;
      });
    } on ApiException catch (e) {
      if (mounted && request == _request) setState(() => _error = e.message);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final request = _request;
    setState(() => _loadingMore = true);
    try {
      final page = await _repo.browse(_query, page: _page + 1, near: _near);
      if (!mounted || request != _request) return;
      setState(() {
        _page++;
        _rides.addAll(page.rides);
        _hasMore = page.hasMore;
      });
    } on ApiException catch (_) {
      // Keep what we have; the next scroll retries.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _search(RideQuery query) {
    setState(() => _query = query);
    _load();
  }

  Future<void> _refresh() async {
    await _locate().timeout(const Duration(seconds: 2), onTimeout: () => false);
    if (!mounted) return;
    await Future.wait([
      context.read<AuthController>().refreshUser().catchError((_) {}),
      context.read<NotificationsController>().refresh(),
      _load(),
    ]);
  }

  Future<void> _useMyLocation() async {
    final messenger = ScaffoldMessenger.of(context);
    void tell(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

    setState(() => _locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        tell('Turn on location (GPS) to use your current position.');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        tell('Location permission is needed to find rides near you.');
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      _search(
        _query.copyWith(
          pickupText: '',
          pickupPoint: () => LatLng(position.latitude, position.longitude),
        ),
      );
    } catch (_) {
      tell('Could not get your location. Please type your pickup instead.');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _openDetails(Ride ride) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: RideDetailScreen.routeName),
        builder: (_) => RideDetailScreen(ride: ride),
      ),
    );
    if (mounted) {
      _load(); // seats may have changed
      context.read<NotificationsController>().refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user;
    final visible = _showAll ? _rides : _rides.take(_previewCount).toList();

    final (title, subtitle) = _query.hasRoute
        ? (
            'Matching your route',
            [
              _query.pickupPoint != null ? 'Near you' : _query.pickupText,
              _query.dropoffText,
            ].where((s) => s.isNotEmpty).join(' → '),
          )
        : (
            _near == null ? 'Upcoming Shared Rides' : 'Rides near you',
            _near == null
                ? 'Soonest departures first'
                : 'Within 100 km, soonest first',
          );

    return Scaffold(
      backgroundColor: AppColors.surface,
      extendBodyBehindAppBar: true,
      appBar: HomeHeader(user: user, onAvatarTap: widget.onOpenProfile),
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (_showAll && n.metrics.extentAfter < 600) _loadMore();
              return false;
            },
            child: RefreshIndicator(
              onRefresh: _refresh,
              edgeOffset: MediaQuery.paddingOf(context).top + 64,
              child: NotificationListener<UserScrollNotification>(
                onNotification: _onScroll,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: MediaQuery.paddingOf(context).top + 64 + 4,
                      ),
                    ),
                    _padded(
                      GreetingCard(
                        firstName: user?.firstName ?? '',
                        activeRides: _upcomingCount,
                      ),
                    ),
                    _padded(const ProfileStatusBanner(), top: 16),
                    _padded(
                      SearchCard(
                        query: _query,
                        locating: _locating,
                        onSearch: _search,
                        onUseMyLocation: _useMyLocation,
                      ),
                      top: 16,
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: PreferenceChips(
                          query: _query,
                          userGender: user?.gender,
                          onChanged: _search,
                        ),
                      ),
                    ),
                    if (!_filtered && (_forYou?.rides.isNotEmpty ?? false))
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 20, bottom: 4),
                          child: RidesForYou(
                            data: _forYou!,
                            onOpen: _openDetails,
                          ),
                        ),
                      ),
                    _padded(
                      RidesSectionHeader(
                        title: title,
                        subtitle: subtitle,
                        count: _loading ? null : _total,
                        onClear: _filtered
                            ? () => _search(const RideQuery())
                            : null,
                      ),
                      top: 16,
                    ),
                    if (_here != null && !_query.hasRoute)
                      _padded(
                        Row(
                          children: [
                            _areaChip('Near me', !_everywhere),
                            const SizedBox(width: 8),
                            _areaChip('All Pakistan', _everywhere),
                          ],
                        ),
                        top: 8,
                      ),
                    ..._rideSlivers(visible),
                    if (!_loading && _rides.isNotEmpty) ...[
                      _padded(MapPreviewCard(rides: _rides), top: 16),
                    ],
                    _padded(
                      SectionCard(
                        children: [
                          LinkRow(
                            icon: Icons.forum_outlined,
                            title: 'Ask RideShare',
                            subtitle: const Text(
                              'Questions in English or Roman Urdu',
                            ),
                            onTap: () => openAssistant(context),
                          ),
                        ],
                      ),
                      top: 16,
                    ),
                    _padded(const SafetyPromiseCard(), top: 16),
                    const SliverToBoxAdapter(child: SizedBox(height: 96)),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 12,
            child: AnimatedSlide(
              offset: Offset(0, _barHidden ? 1.6 : 0),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              child: OfferRideBar(onOffer: () => openOfferRide(context)),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _rideSlivers(List<Ride> visible) {
    if (_loading) {
      return [
        _padded(const RideCardSkeleton(), top: 12),
        _padded(const RideCardSkeleton(), top: 12),
      ];
    }
    if (_error == ApiException.offline) {
      return [
        SliverToBoxAdapter(child: RetryWhileOffline(onRetry: _load)),
        if (_rides.isEmpty) ...[
          _padded(const RideCardSkeleton(), top: 12),
          _padded(const RideCardSkeleton(), top: 12),
          _padded(const RideCardSkeleton(), top: 12),
        ] else
          ..._loaded(visible),
      ];
    }
    if (_error != null) {
      return [
        _padded(LoadErrorCard(message: _error!, onRetry: _load), top: 12),
      ];
    }
    if (_rides.isEmpty) {
      return [
        _padded(
          NoRidesCard(
            searching: _filtered,
            onOffer: () => openOfferRide(context),
            onEverywhere: _near == null ? null : () => _showEverywhere(true),
          ),
          top: 12,
        ),
      ];
    }
    return _loaded(visible);
  }

  Widget _areaChip(String label, bool selected) => ChoiceChip(
    label: Text(label),
    selected: selected,
    onSelected: (on) {
      if (on) _showEverywhere(label != 'Near me');
    },
    showCheckmark: false,
    labelStyle: AppText.labelMd.copyWith(
      color: selected ? Colors.white : AppColors.primaryDeep,
    ),
    selectedColor: AppColors.primaryDeep,
    backgroundColor: Colors.white,
    side: const BorderSide(color: AppColors.surfaceHigh),
    shape: const StadiumBorder(),
  );

  List<Widget> _loaded(List<Ride> visible) {
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        sliver: SliverList.separated(
          itemCount: visible.length,
          separatorBuilder: (_, _) => const SizedBox(height: 16),
          itemBuilder: (context, i) {
            final ride = visible[i];
            return AppearIn(
              key: ValueKey(ride.id),
              index: i,
              child: RideCard(
                ride: ride,
                isRouteMatch: _query.hasRoute,
                onBook: () => _openDetails(ride),
                onDetails: () => _openDetails(ride),
              ),
            );
          },
        ),
      ),
      if (!_showAll && _total > _previewCount)
        _padded(
          Center(
            child: TextButton.icon(
              onPressed: () => setState(() => _showAll = true),
              icon: const Icon(Icons.expand_more),
              label: Text('See all $_total rides'),
            ),
          ),
          top: 8,
        ),
      if (_loadingMore)
        _padded(
          const Center(
            child: Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          ),
          top: 8,
        ),
    ];
  }

  static Widget _padded(Widget child, {double top = 0}) => SliverToBoxAdapter(
    child: Padding(padding: EdgeInsets.fromLTRB(16, top, 16, 0), child: child),
  );
}
