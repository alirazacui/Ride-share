import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/widgets/appear_in.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/load_problem.dart';
import '../../../core/widgets/route_drive.dart';
import '../../../core/widgets/skeleton.dart';
import '../../bookings/data/booking.dart';
import '../../bookings/data/bookings_repository.dart';
import '../../bookings/presentation/booking_screen.dart';
import '../data/ride.dart';
import '../data/rides_repository.dart';
import 'mine/manage_ride_screen.dart';
import 'mine/my_ride_cards.dart';

/// "My Rides": seats I booked and rides I offer, each split into upcoming
/// and past.
class MyRidesTab extends StatefulWidget {
  const MyRidesTab({super.key, this.active = true});

  /// The tab is on screen. It stays alive in the background, so it reloads
  /// every time it is opened again.
  final bool active;

  @override
  State<MyRidesTab> createState() => _MyRidesTabState();
}

class _MyRidesTabState extends State<MyRidesTab> {
  bool _offered = false;
  bool _past = false;

  /// Bookings or rides, depending on [_offered].
  List<Object>? _items;
  bool _hasMore = false;
  bool _loadingMore = false;
  int _page = 1;
  String? _error;

  /// Answers for an older tab/filter are ignored.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(MyRidesTab old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _load();
  }

  Future<(List<Object>, bool)> _fetch(int page) async {
    if (_offered) {
      final result = await context.read<RidesRepository>().myRides(
        past: _past,
        page: page,
      );
      return (result.rides, result.hasMore);
    }
    final result = await context.read<BookingsRepository>().myBookings(
      past: _past,
      page: page,
    );
    return (result.bookings, result.hasMore);
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      if (_error != ApiException.offline) _error = null;
      _loadingMore = false;
    });
    try {
      final (items, hasMore) = await _fetch(1);
      if (!mounted || request != _request) return;
      setState(() {
        _items = items;
        _error = null;
        _hasMore = hasMore;
        _page = 1;
      });
    } on ApiException catch (e) {
      if (mounted && request == _request) setState(() => _error = e.message);
    }
  }

  Future<void> _more() async {
    final request = _request;
    setState(() => _loadingMore = true);
    try {
      final (items, hasMore) = await _fetch(_page + 1);
      if (!mounted || request != _request) return;
      setState(() {
        _items = [...?_items, ...items];
        _hasMore = hasMore;
        _page++;
      });
    } on ApiException catch (e) {
      if (mounted && request == _request) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted && request == _request) setState(() => _loadingMore = false);
    }
  }

  void _show({bool? offered, bool? past}) {
    setState(() {
      _offered = offered ?? _offered;
      _past = past ?? _past;
      _items = null;
      _error = null;
    });
    _load();
  }

  Future<void> _open(Object item) async {
    await Navigator.of(context).push(
      item is Booking
          ? MaterialPageRoute<void>(
              settings: const RouteSettings(name: BookingScreen.routeName),
              builder: (_) =>
                  BookingScreen(bookingId: item.id, asDriver: false),
            )
          : MaterialPageRoute<void>(
              settings: const RouteSettings(name: ManageRideScreen.routeName),
              builder: (_) => ManageRideScreen(rideId: (item as Ride).id),
            ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: const Text('My Rides', style: AppText.headlineSm),
        backgroundColor: AppColors.surface,
        scrolledUnderElevation: 0,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: _Switch(
              labels: const ['Booked by me', 'Offered by me'],
              selected: _offered ? 1 : 0,
              onChanged: (i) => _show(offered: i == 1),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final (label, past) in const [
                  ('Upcoming', false),
                  ('Past', true),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _past == past,
                      onSelected: (_) => _show(past: past),
                      showCheckmark: false,
                      labelStyle: AppText.labelMd.copyWith(
                        color: _past == past
                            ? Colors.white
                            : AppColors.onSurfaceVariant,
                      ),
                      selectedColor: AppColors.primaryDeep,
                      backgroundColor: AppColors.surfaceContainer,
                      side: BorderSide.none,
                      shape: const StadiumBorder(),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(onRefresh: _load, child: _list()),
          ),
        ],
      ),
    );
  }

  Widget _list() {
    final items = _items;
    if (_error != null && (items == null || _error != ApiException.offline)) {
      return ListView(
        padding: const EdgeInsets.all(8),
        children: [LoadProblem(_error!, onRetry: _load, cardHeight: 160)],
      );
    }
    if (items == null) return const SkeletonList(cardHeight: 160);
    if (items.isEmpty) return _empty();
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: items.length + (_hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, i) {
        if (i == items.length) {
          return OutlinedButton(
            onPressed: _loadingMore ? null : _more,
            child: Text(_loadingMore ? 'Loading…' : 'Show more'),
          );
        }
        final item = items[i];
        return AppearIn(
          key: ObjectKey(item),
          index: i,
          child: item is Booking
              ? MyBookingCard(booking: item, onTap: () => _open(item))
              : OfferedRideCard(ride: item as Ride, onTap: () => _open(item)),
        );
      },
    );
  }

  Widget _empty() {
    final (title, text) = switch ((_offered, _past)) {
      (false, false) => (
        'No seats booked',
        'Find a ride going your way in Explore and book a seat.',
      ),
      (true, false) => (
        'No rides offered',
        'Tap Offer below to share your next trip and split the fuel cost.',
      ),
      _ => ('Nothing here yet', 'Finished and cancelled rides are kept here.'),
    };
    return ListView(
      children: [
        EmptyState(
          // A new drive for every list.
          key: ValueKey(title),
          title: title,
          message: text,
        ),
      ],
    );
  }
}

/// Two-way switch at the top of the tab.
class _Switch extends StatelessWidget {
  const _Switch({
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: AppColors.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Stack(
      children: [
        // The white part slides to the chosen side.
        Positioned.fill(
          child: AnimatedAlign(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment(selected == 0 ? -1 : 1, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / labels.length,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
            ),
          ),
        ),
        Row(
          children: [
            for (var i = 0; i < labels.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == selected,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: i == selected ? null : () => onChanged(i),
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          child: Text(
                            labels[i],
                            style: AppText.labelLg.copyWith(
                              color: i == selected
                                  ? AppColors.primaryDeep
                                  : AppColors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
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
