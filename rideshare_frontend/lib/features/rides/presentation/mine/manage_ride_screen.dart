import '../../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../../core/widgets/brand_bar.dart';
import '../../../../core/widgets/person_avatar.dart';
import '../../../bookings/presentation/early_warning.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/error_banner.dart';
import '../../../../core/widgets/load_problem.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../core/widgets/status_pill.dart';
import '../../../../core/widgets/text_input_dialog.dart';
import '../../../bookings/data/booking.dart';
import '../../../bookings/data/bookings_repository.dart';
import '../../../bookings/presentation/booking_screen.dart';
import '../../../home/widgets/ride_card.dart' show RouteTimeline;
import '../../../notifications/notifications_controller.dart';
import '../../../safety/presentation/sos_button.dart';
import '../../../../core/widgets/stars.dart';
import '../../../chat/data/chat_repository.dart';
import '../../../chat/presentation/broadcast_sheet.dart';
import '../../../chat/presentation/chat_button.dart';
import '../../../payments/presentation/my_qr_screen.dart';
import '../../../ratings/presentation/rate_sheet.dart';
import '../../../tracking/presentation/live_ride_card.dart';
import '../../../tracking/presentation/live_ride_screen.dart';
import '../../data/ride.dart';
import '../../data/rides_repository.dart';
import 'edit_ride_screen.dart';

/// The driver's own ride: requests to answer, passengers on board, and
/// start / complete / edit / cancel.
class ManageRideScreen extends StatefulWidget {
  const ManageRideScreen({super.key, required this.rideId});

  static const routeName = '/my-ride';

  /// Same rule as the backend.
  static const startWindow = Duration(minutes: 30);

  final int rideId;

  @override
  State<ManageRideScreen> createState() => _ManageRideScreenState();
}

class _ManageRideScreenState extends State<ManageRideScreen> {
  Ride? _ride;
  List<Booking> _bookings = const [];
  String? _loadError;
  String? _error;
  bool _busy = false;
  NotificationsController? _notifications;

  RidesRepository get _rides => context.read<RidesRepository>();
  BookingsRepository get _repo => context.read<BookingsRepository>();

  @override
  void initState() {
    super.initState();
    _load();
    // A new request, or a passenger at the pickup: show it straight away.
    _notifications = context.read<NotificationsController?>()
      ?..addListener(_load);
  }

  @override
  void dispose() {
    _notifications?.removeListener(_load);
    super.dispose();
  }

  Future<void> _enterCode(Booking b) async {
    final name = b.other.fullName.split(' ').first;
    final code = await showTextInputDialog(
      context,
      title: "$name's pickup code",
      message: 'Ask $name to tap "Get pickup code" and read it to you.',
      label: '6-digit code',
      confirmLabel: 'Confirm',
      maxLength: 6,
      numeric: true,
      allowEmpty: false,
      validator: (text) => text.length == 6 ? null : 'The code has 6 digits',
    );
    if (code == null || !mounted) return;
    var matched = false;
    await _run(() async {
      await _repo.verifyPickup(b.id, code);
      matched = true;
    }, '$name is on board.');
    // Everyone is in: straight to the map with the way to go.
    if (matched && mounted && _withStatus('ACCEPTED').isEmpty) {
      await LiveRideScreen.open(context, widget.rideId);
      if (mounted) _load();
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    try {
      final ride = _rides.myRide(widget.rideId);
      final bookings = _repo.requestsForRide(widget.rideId);
      await Future.wait([ride, bookings]);
      final (loadedRide, loadedBookings) = (await ride, await bookings);
      if (!mounted) return;
      setState(() {
        _ride = loadedRide;
        _bookings = loadedBookings;
        _loadError = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done)));
    } on ChangedMind {
      // Nothing was sent.
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) await _load(); // seats and statuses changed on the server
    if (mounted) setState(() => _busy = false);
  }

  Future<bool> _confirm(String title, String text, String confirm) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not yet'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(confirm),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _start() async {
    final waiting = _withStatus('REQUESTED').length;
    final ok = await _confirm(
      'Start without passengers?',
      waiting > 0
          ? '$waiting unanswered request${waiting == 1 ? '' : 's'} will expire.'
          : 'Nobody has a confirmed seat on this ride.',
      'Start ride',
    );
    if (ok) await _run(() => _rides.startRide(widget.rideId), 'Ride started.');
  }

  Future<void> _droppedOff(Booking b) async {
    final name = b.other.fullName.split(' ').first;
    final ok = await _confirm(
      'Did $name get off?',
      'Their ride ends here and we ask them to pay you '
          '${Formatters.rupees(b.totalFare)}.',
      'Yes, dropped off',
    );
    if (ok) {
      await _run(
        () => askIfEarly(
          context,
          (sure) => _repo.reached(b.id, asDriver: true, sure: sure),
          question: 'Did $name really get off here?',
        ),
        '$name has been dropped off.',
      );
    }
  }

  Future<void> _broadcast() async {
    final chat = context.read<ChatRepository>();
    final sent = await showBroadcastSheet(
      context,
      passengers: _bookings.where((b) => b.canChat).toList(),
      send: (ids, text) => chat.broadcast(widget.rideId, ids, text),
    );
    if (sent == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Sent to $sent passenger${sent == 1 ? '' : 's'}.'),
      ),
    );
  }

  /// Payment state of a passenger who got off.
  static StatusPill _paymentPill(Booking b) {
    final (label, color) = switch (b.paymentStatus) {
      'COMPLETED' => ('Paid', AppColors.secondary),
      'PENDING' => ('Not paid yet', AppColors.tertiary),
      'PASSENGER_CONFIRMED' => ('Says paid', AppColors.tertiary),
      'IN_REVIEW' => ('Our team is checking', AppColors.tertiary),
      'NOT_RECEIVED' => ('Not received', AppColors.error),
      _ => ('Not paid', AppColors.error),
    };
    return StatusPill(label: label, color: color);
  }

  Future<void> _rate(Booking b) async {
    final sent = await showRateSheet(
      context,
      name: b.other.fullName,
      driver: false,
      send: (score, comment) =>
          _repo.rate(b.id, asDriver: true, score: score, comment: comment),
    );
    if (sent && mounted) await _load();
  }

  Future<void> _complete() async {
    final ok = await _confirm(
      'Complete this ride?',
      _withStatus('ACCEPTED').isEmpty
          ? 'Do this once every passenger has been dropped off.'
          : '${_withStatus('ACCEPTED').map((b) => b.other.fullName).join(', ')} '
                'never gave you a pickup code. Their booking will be closed as '
                'not picked up.',
      'Complete ride',
    );
    if (ok) {
      await _run(
        () => askIfEarly(
          context,
          (sure) => _rides.completeRide(widget.rideId, sure: sure),
          question:
              'Completing ends the ride for everyone and cannot be undone. Did '
              'everyone get off?',
        ),
        'Ride completed.',
      );
    }
  }

  Future<void> _cancel() async {
    await _load(); // the warning depends on the time left
    final ride = _ride;
    if (!mounted || ride == null) return;
    var laterToo = false;
    if (ride.laterInSeries > 0) {
      final later = ride.laterInSeries;
      final choice = await showDialog<bool>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('This ride repeats'),
          children: [
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel only this day', style: AppText.labelLg),
            ),
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                'Cancel this and $later later ride${later == 1 ? '' : 's'}',
                style: AppText.labelLg,
              ),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      laterToo = choice;
    }
    final hours = ride.cancelPauseHours;
    final reason = await showTextInputDialog(
      context,
      title: 'Cancel this ride?',
      message: hours > 0
          ? 'The ride leaves soon and passengers are counting on you. If you '
                'cancel now, you cannot offer new rides for $hours hours.'
          : _active.isEmpty && !laterToo
          ? null
          : 'Your passengers will be notified and their seats released.',
      hint: 'Reason, e.g. car trouble',
      confirmLabel: 'Cancel ride',
      maxLength: 200,
      destructive: true,
      allowEmpty: false,
    );
    if (reason == null || reason.isEmpty) return;
    await _run(
      () => _rides.cancelRide(widget.rideId, reason, laterToo: laterToo),
      laterToo ? 'Rides cancelled.' : 'Ride cancelled.',
    );
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        settings: const RouteSettings(name: EditRideScreen.routeName),
        builder: (_) => EditRideScreen(ride: _ride!),
      ),
    );
    if (saved == true && mounted) _load();
  }

  Future<void> _openBooking(Booking b) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: BookingScreen.routeName),
        builder: (_) => BookingScreen(bookingId: b.id, asDriver: true),
      ),
    );
    if (mounted) _load();
  }

  List<Booking> _withStatus(String status) =>
      _bookings.where((b) => b.status == status).toList();

  List<Booking> get _active => [
    ..._withStatus('REQUESTED'),
    ..._withStatus('ACCEPTED'),
  ];

  @override
  Widget build(BuildContext context) {
    final ride = _ride;
    final editable =
        ride != null && ride.status == 'SCHEDULED' && _active.isEmpty;
    return Scaffold(
      appBar: BrandBar(
        title: 'Your ride',
        actions: [
          if (ride?.status == 'IN_PROGRESS')
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: SosButton(),
            ),
          if (editable)
            TextButton(
              onPressed: _busy ? null : _edit,
              child: const Text('Edit'),
            ),
        ],
      ),
      body: ride == null
          ? _loadError == null
                ? const SkeletonList()
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(8),
                    child: LoadProblem(_loadError!, onRetry: _load),
                  )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  if (_loadError != null) ...[
                    ErrorBanner(
                      _loadError!,
                      actionLabel: 'Retry',
                      onAction: _load,
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_isLive(ride)) ...[
                    LiveRideCard(
                      tripId: ride.id,
                      asDriver: true,
                      onClosed: _load,
                    ),
                    const SizedBox(height: 12),
                  ],
                  _summary(ride),
                  ..._people(ride),
                ],
              ),
            ),
      bottomNavigationBar: ride == null ? null : _actions(ride),
    );
  }

  /// Same rule as the backend: from 30 minutes before departure.
  bool _isLive(Ride ride) =>
      ride.status == 'IN_PROGRESS' ||
      ride.status == 'SCHEDULED' &&
          _withStatus('ACCEPTED').isNotEmpty &&
          !DateTime.now().isBefore(
            ride.departureTime.subtract(ManageRideScreen.startWindow),
          );

  Widget _summary(Ride ride) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      boxShadow: AppColors.softShadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                Formatters.dayTime(ride.departureTime),
                style: AppText.headlineSm,
              ),
            ),
            StatusPill.ride(ride.status),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          [
            ride.vehicle.summary,
            if (ride.vehicle.plateNumber.isNotEmpty) ride.vehicle.plateNumber,
          ].join(' • '),
          style: AppText.bodySm,
        ),
        const SizedBox(height: 14),
        RouteTimeline(ride: ride, showAllStops: true),
        const SizedBox(height: 14),
        Row(
          children: [
            _fact('Seats taken', '${ride.bookedSeats} of ${ride.totalSeats}'),
            _fact('Per seat', Formatters.rupees(ride.farePerSeat)),
            _fact(
              'Distance',
              '${Formatters.km(ride.distanceKm)}, '
                  '${Formatters.duration(ride.durationMinutes)}',
            ),
          ],
        ),
        if (ride.notes.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(ride.notes, style: AppText.bodyMd),
        ],
        if (ride.cancellationReason.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Cancelled: ${ride.cancellationReason}',
            style: AppText.bodyMd.copyWith(color: AppColors.error),
          ),
        ],
      ],
    ),
  );

  Widget _fact(String label, String value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.bodySm),
        const SizedBox(height: 2),
        Text(value, style: AppText.labelLg),
      ],
    ),
  );

  List<Widget> _people(Ride ride) {
    final requests = _withStatus('REQUESTED');
    final passengers = [
      ..._withStatus('IN_PROGRESS'),
      ..._withStatus('ACCEPTED'),
      ..._withStatus('COMPLETED'),
    ];
    final closed = _bookings
        .where((b) => !requests.contains(b) && !passengers.contains(b))
        .toList();
    final agreed = passengers.fold(0, (sum, b) => sum + b.totalFare);

    return [
      if (requests.isNotEmpty) ...[
        _heading('Requests'),
        for (final b in requests) _personTile(b),
      ],
      if (passengers.isNotEmpty) ...[
        _heading('Passengers', trailing: 'Total ${Formatters.rupees(agreed)}'),
        if (passengers.where((b) => b.canChat).length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                textStyle: AppText.labelLg,
              ),
              onPressed: _broadcast,
              icon: const Icon(Icons.campaign_outlined),
              label: const Text('Message passengers'),
            ),
          ),
        for (final b in passengers) _personTile(b),
      ],
      if (closed.isNotEmpty) ...[
        _heading('Not travelling'),
        for (final b in closed) _personTile(b),
      ],
      if (_bookings.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 28, 8, 0),
          child: Text(
            ride.status == 'SCHEDULED'
                ? 'No requests yet. We will notify you when someone wants a seat.'
                : 'Nobody booked this ride.',
            textAlign: TextAlign.center,
            style: AppText.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
          ),
        ),
    ];
  }

  Widget _heading(String text, {String? trailing}) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Row(
      children: [
        Expanded(child: Text(text, style: AppText.headlineSm)),
        if (trailing != null)
          Text(
            trailing,
            style: AppText.labelLg.copyWith(color: AppColors.primaryDeep),
          ),
      ],
    ),
  );

  Widget _personTile(Booking b) {
    final myTurn = b.waitingFor == 'DRIVER';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openBooking(b),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    PersonAvatar(
                      name: b.other.fullName,
                      photoUrl: b.other.photoUrl,
                      radius: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(b.other.fullName, style: AppText.labelLg),
                          Text(
                            '${b.pickup.name} to ${b.dropoff.name}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.bodySm,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          Formatters.rupees(b.totalFare),
                          style: AppText.labelLg.copyWith(
                            color: AppColors.primaryDeep,
                          ),
                        ),
                        Text(
                          '${b.seats} seat${b.seats == 1 ? '' : 's'}',
                          style: AppText.bodySm,
                        ),
                      ],
                    ),
                    if (ChatButton.shownFor(b)) ...[
                      const SizedBox(width: 8),
                      ChatButton(booking: b, asDriver: true, onClosed: _load),
                    ],
                  ],
                ),
                if (myTurn) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            textStyle: AppText.labelLg,
                          ),
                          onPressed: _busy ? null : () => _openBooking(b),
                          child: const Text('View request'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            textStyle: AppText.labelLg,
                          ),
                          onPressed: _busy
                              ? null
                              : () => _run(
                                  () => _repo.accept(b.id),
                                  '${b.other.fullName} is booked on your ride.',
                                ),
                          child: Text(
                            b.hasOffer
                                ? 'Accept ${Formatters.rupees(b.farePerSeat)}'
                                : 'Accept',
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else if (b.other.phone != null &&
                    (b.status == 'ACCEPTED' || b.status == 'IN_PROGRESS')) ...[
                  // Needed most at pickup, so it stays visible during the ride.
                  const SizedBox(height: 10),
                  SelectableText(
                    b.other.phone!,
                    style: AppText.labelMd.copyWith(color: AppColors.secondary),
                  ),
                  if (b.pickupOpen) ...[
                    const SizedBox(height: 10),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        textStyle: AppText.labelLg,
                      ),
                      onPressed: _busy ? null : () => _enterCode(b),
                      child: const Text('Enter pickup code'),
                    ),
                  ] else if (b.status == 'IN_PROGRESS') ...[
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 8,
                      children: [
                        const StatusPill(
                          label: 'On board',
                          color: AppColors.secondary,
                        ),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            textStyle: AppText.labelLg,
                          ),
                          onPressed: _busy ? null : () => _droppedOff(b),
                          child: const Text('Dropped off'),
                        ),
                      ],
                    ),
                  ],
                ],
                if (b.canUndoDrop) ...[
                  const SizedBox(height: 10),
                  UndoDropCard(
                    asDriver: true,
                    onUndo: _busy
                        ? null
                        : () => _run(
                            () => _repo.undoReached(b.id, asDriver: true),
                            '${b.other.fullName} is on board again.',
                          ),
                  ),
                ],
                if (b.payment != null) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _paymentPill(b),
                  ),
                ],
                if (b.driverMustConfirm) ...[
                  const SizedBox(height: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      textStyle: AppText.labelLg,
                    ),
                    onPressed: _busy ? null : () => _openBooking(b),
                    child: Text(
                      'Did you receive ${Formatters.rupees(b.totalFare)}?',
                    ),
                  ),
                ] else if (b.canRate) ...[
                  const SizedBox(height: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      textStyle: AppText.labelLg,
                    ),
                    onPressed: _busy ? null : () => _rate(b),
                    child: Text('Rate ${b.other.fullName.split(' ').first}'),
                  ),
                ] else if (b.myScore != null) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Stars(b.myScore!),
                  ),
                ] else if (const {
                      'REJECTED',
                      'CANCELLED',
                      'EXPIRED',
                    }.contains(b.status) ||
                    b.status == 'REQUESTED' && !myTurn) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: StatusPill.booking(b.status),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget? _actions(Ride ride) {
    final buttons = <Widget>[];
    if (ride.status == 'SCHEDULED') {
      final opens = ride.departureTime.subtract(ManageRideScreen.startWindow);
      final canStart = !DateTime.now().isBefore(opens);
      final waiting = _withStatus('ACCEPTED').isNotEmpty;
      buttons.addAll([
        if (canStart && waiting)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'The ride starts when you enter the first pickup code.',
              textAlign: TextAlign.center,
              style: AppText.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
            ),
          )
        else
          FilledButton(
            onPressed: _busy || !canStart ? null : _start,
            style: canStart
                ? null
                : FilledButton.styleFrom(
                    disabledBackgroundColor: AppColors.surfaceContainer,
                    disabledForegroundColor: AppColors.onSurfaceVariant,
                  ),
            child: Text(
              canStart
                  ? 'Start ride'
                  : 'Start opens ${Formatters.dayTime(opens)}',
            ),
          ),
        TextButton(
          onPressed: _busy ? null : _cancel,
          style: TextButton.styleFrom(
            foregroundColor: AppColors.error,
            minimumSize: const Size.fromHeight(48),
          ),
          child: const Text('Cancel ride'),
        ),
      ]);
    } else if (ride.status == 'IN_PROGRESS') {
      buttons.add(
        FilledButton(
          onPressed: _busy ? null : _complete,
          child: const Text('Complete ride'),
        ),
      );
    }
    if (_bookings.any((b) => b.mustPay)) {
      buttons.insert(
        0,
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: OutlinedButton.icon(
            onPressed: () => const MyQrScreen().open(context),
            icon: const Icon(Icons.qr_code_2),
            label: const Text('Show my QR'),
          ),
        ),
      );
    }
    if (buttons.isEmpty && _error == null) return null;
    return Material(
      color: Colors.white,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null) ...[
                ErrorBanner(_error!),
                const SizedBox(height: 8),
              ],
              ...buttons,
            ],
          ),
        ),
      ),
    );
  }
}
