import 'dart:async';

import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/widgets/brand_bar.dart';
import '../../../core/widgets/person_avatar.dart';
import 'early_warning.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/load_problem.dart';
import '../../../core/widgets/skeleton.dart';
import '../../../core/widgets/text_input_dialog.dart';
import '../../notifications/notifications_controller.dart';
import '../../safety/presentation/sos_button.dart';
import '../../rides/presentation/ride_detail_screen.dart'
    show showFareOfferDialog;
import '../../../core/widgets/appear_in.dart';
import '../../../core/utils/open_screen.dart';
import '../../disputes/presentation/disputes_screen.dart';
import '../../disputes/presentation/report_screen.dart';
import '../data/booking.dart';
import '../data/bookings_repository.dart';
import '../../tracking/presentation/live_ride_card.dart';
import '../../tracking/presentation/live_ride_screen.dart';
import '../../payments/presentation/pay_sheet.dart';
import '../../payments/presentation/payment_card.dart';
import '../../ratings/presentation/rate_sheet.dart';
import '../../ratings/presentation/rating_card.dart';
import '../../ratings/presentation/reviews_screen.dart';
import '../../../core/widgets/stars.dart';
import '../../chat/presentation/chat_button.dart';
import 'pickup_code_card.dart';

/// One booking, seen by the passenger ([asDriver] = false) or the driver.
/// Shows the status, the fare negotiation and the actions for whoever must
/// reply next (accept / counter / reject / cancel).
class BookingScreen extends StatefulWidget {
  const BookingScreen({
    super.key,
    required this.bookingId,
    required this.asDriver,
    this.justSent = false,
  });

  static const routeName = '/booking';

  final int bookingId;
  final bool asDriver;

  /// Opened right after the passenger sent the request.
  final bool justSent;

  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  Booking? _booking;
  String? _loadError;
  bool _busy = false;
  String? _error;
  PickupCode? _code;
  Timer? _codeTimer;
  bool _askedToPay = false;
  NotificationsController? _notifications;

  BookingsRepository get _repo => context.read<BookingsRepository>();
  bool get _myTurn =>
      _booking?.waitingFor == (widget.asDriver ? 'DRIVER' : 'PASSENGER');

  @override
  void initState() {
    super.initState();
    _load();
    // The other person did something: show it without a manual refresh.
    _notifications = context.read<NotificationsController?>()
      ?..addListener(_load);
  }

  @override
  void dispose() {
    _codeTimer?.cancel();
    _notifications?.removeListener(_load);
    super.dispose();
  }

  Future<void> _getCode() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = await _repo.pickupCode(widget.bookingId);
      if (!mounted) return;
      setState(() => _code = code);
      // Turns into "Ride in progress" soon after the driver enters it.
      _codeTimer ??= Timer.periodic(const Duration(seconds: 4), (_) => _load());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Hide a code that was used or ran out.
  void _checkCode() {
    final code = _code;
    if (code == null) return;
    final over = _booking?.status != 'ACCEPTED';
    if (over || DateTime.now().isAfter(code.expiresAt)) {
      _code = null;
      _codeTimer?.cancel();
      _codeTimer = null;
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loadError = null);
    try {
      final booking = await _repo.load(
        widget.bookingId,
        asDriver: widget.asDriver,
      );
      if (mounted) {
        var boarded = false;
        setState(() {
          boarded = _code != null && booking.status == 'IN_PROGRESS';
          _booking = booking;
          _checkCode();
        });
        // The driver entered the code: show the way to the destination.
        if (boarded && (ModalRoute.of(context)?.isCurrent ?? false)) {
          await LiveRideScreen.open(context, booking.tripId);
          return await _load(); // the ride may be over by now
        }
        _askToPay();
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  Future<void> _run(Future<Booking> Function() action, String done) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final booking = await action();
      if (!mounted) return;
      setState(() => _booking = booking);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done)));
    } on ChangedMind {
      // Nothing was sent.
    } on ApiException catch (e) {
      setState(() => _error = e.message);
      _load(); // the other side may have answered meanwhile
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The ride is over: the payment opens by itself, once.
  void _askToPay() {
    if (_askedToPay ||
        widget.asDriver ||
        _booking?.payment == null ||
        _booking!.paymentStatus != 'PENDING' ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return;
    }
    _askedToPay = true;
    _pay();
  }

  Future<void> _pay() async {
    final b = _booking!;
    final sent = await showPaySheet(
      context,
      payment: b.payment!,
      driverName: b.other.fullName,
      send: (method, receipt) => _repo.pay(b.id, method, receipt: receipt),
    );
    if (!mounted) return;
    if (sent) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'We asked ${b.other.fullName.split(' ').first} to confirm.',
          ),
        ),
      );
    }
    _load();
  }

  Future<void> _answerPayment(bool received) async {
    final b = _booking!;
    if (!received) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Money not received?'),
          content: Text(
            'We ask ${b.other.fullName.split(' ').first} to check it. If you '
            'still disagree, our team decides.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Go back'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Not received'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    await _run(
      () => _repo.confirmPayment(b.id, received: received),
      received ? 'Added to your earnings.' : 'We told the passenger.',
    );
  }

  Future<void> _reached() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Have you arrived?'),
        content: const Text(
          'Your ride ends here and you can pay the driver. The others keep '
          'riding.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not yet'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('I have arrived'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
      () => askIfEarly(
        context,
        (sure) => _repo.reached(widget.bookingId, asDriver: false, sure: sure),
        question: 'Did you really get off here?',
      ),
      'You have arrived.',
    );
    if (mounted) _askToPay();
  }

  /// A wrong tap, or the driver said "dropped off" too early.
  Future<void> _undoReached() => _run(
    () => _repo.undoReached(widget.bookingId, asDriver: widget.asDriver),
    'The ride goes on.',
  );

  Future<void> _rate() async {
    final b = _booking!;
    final sent = await showRateSheet(
      context,
      name: b.other.fullName,
      driver: !widget.asDriver,
      send: (score, comment) => _repo.rate(
        b.id,
        asDriver: widget.asDriver,
        score: score,
        comment: comment,
      ),
    );
    if (!mounted) return;
    if (sent) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Thank you for your rating.')),
      );
    }
    _load();
  }

  Future<void> _counter() async {
    final b = _booking!;
    final fare = await showFareOfferDialog(
      context,
      title: 'Counter-offer',
      message: widget.asDriver
          ? 'Passenger offers ${Formatters.rupees(b.farePerSeat)}. Your listed price is '
                '${Formatters.rupees(b.listedFarePerSeat)} per seat.'
          : 'Driver asks ${Formatters.rupees(b.farePerSeat)} per seat. '
                '${b.offersLeft} offer(s) left.',
      min: b.minFare,
      max: b.listedFarePerSeat,
    );
    if (fare == null) return;
    await _run(
      () => widget.asDriver
          ? _repo.counterAsDriver(b.id, fare)
          : _repo.counterAsPassenger(b.id, fare),
      'Counter-offer sent.',
    );
  }

  Future<void> _reject() async {
    final reason = await _askReason(
      title: 'Reject this request?',
      hint: 'Reason (optional), e.g. route changed',
      confirm: 'Reject',
    );
    if (reason == null) return;
    await _run(
      () => _repo.reject(_booking!.id, reason: reason),
      'Request rejected.',
    );
  }

  Future<void> _cancel() async {
    await _load(); // the warning depends on the time left
    if (!mounted) return;
    final hours = _booking?.cancelPauseHours ?? 0;
    final reason = await _askReason(
      title: 'Cancel this booking?',
      message: hours == 0
          ? null
          : 'The ride leaves soon and your seat is confirmed. If you cancel '
                'now, you cannot book rides for $hours hours.',
      hint: 'Reason (optional)',
      confirm: 'Cancel booking',
    );
    if (reason == null) return;
    await _run(
      () => _repo.cancel(_booking!.id, reason: reason),
      'Booking cancelled.',
    );
  }

  Future<String?> _askReason({
    required String title,
    required String hint,
    required String confirm,
    String? message,
  }) => showTextInputDialog(
    context,
    title: title,
    message: message,
    hint: hint,
    confirmLabel: confirm,
    maxLength: 200,
    destructive: true,
  );

  @override
  Widget build(BuildContext context) {
    final b = _booking;
    return Scaffold(
      appBar: BrandBar(
        title: widget.asDriver ? 'Booking request' : 'Your booking',
        actions: [
          if (b != null &&
              (b.status == 'IN_PROGRESS' || b.status == 'ACCEPTED'))
            const SosButton(),
          IconButton(
            tooltip: tr('Refresh'),
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
          if (b != null)
            ReportMenu(
              bookingId: b.id,
              name: b.other.fullName.split(' ').first,
              canReport: b.canReport,
              onReport: () => openScreen<void>(
                context,
                ReportScreen.routeName,
                ReportScreen(
                  bookingId: b.id,
                  otherName: b.other.fullName.split(' ').first,
                ),
              ),
              onBlocked: _load,
            ),
        ],
      ),
      body: b == null
          ? _loadError == null
                ? const SkeletonList()
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(8),
                    child: LoadProblem(_loadError!, onRetry: _load),
                  )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _StatusCard(
                    booking: b,
                    asDriver: widget.asDriver,
                    justSent: widget.justSent,
                  ),
                  if (b.payment != null) ...[
                    const SizedBox(height: 12),
                    PaymentCard(
                      booking: b,
                      asDriver: widget.asDriver,
                      busy: _busy,
                      onPay: _pay,
                      onAnswer: _answerPayment,
                    ),
                  ],
                  if (b.canUndoDrop) ...[
                    const SizedBox(height: 12),
                    UndoDropCard(
                      asDriver: widget.asDriver,
                      onUndo: _busy ? null : _undoReached,
                    ),
                  ],
                  if (RatingCard.shownFor(b)) ...[
                    const SizedBox(height: 12),
                    RatingCard(booking: b, onRate: _rate),
                  ],
                  if (b.isLive) ...[
                    const SizedBox(height: 12),
                    LiveRideCard(
                      tripId: b.tripId,
                      asDriver: widget.asDriver,
                      onClosed: _load,
                    ),
                  ],
                  if (!widget.asDriver && b.status == 'ACCEPTED') ...[
                    const SizedBox(height: 12),
                    PickupCodeCard(
                      booking: b,
                      code: _code,
                      onGetCode: _busy ? null : _getCode,
                    ),
                  ],
                  const SizedBox(height: 12),
                  AppearIn(
                    key: const ValueKey('card-1'),
                    index: 1,
                    child: _PersonCard(
                      booking: b,
                      asDriver: widget.asDriver,
                      onChatClosed: _load,
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppearIn(
                    key: const ValueKey('card-2'),
                    index: 2,
                    child: _TripCard(booking: b),
                  ),
                  const SizedBox(height: 12),
                  AppearIn(
                    key: const ValueKey('card-3'),
                    index: 3,
                    child: _FareCard(booking: b),
                  ),
                  if (b.offers.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _OffersCard(booking: b, asDriver: widget.asDriver),
                  ],
                ],
              ),
            ),
      bottomNavigationBar: b == null ? null : _actions(b),
    );
  }

  Widget? _actions(Booking b) {
    final buttons = <Widget>[];
    final canCounter = b.isNegotiable && b.offersLeft > 0;

    if (_myTurn && widget.asDriver) {
      buttons.addAll([
        FilledButton.icon(
          onPressed: _busy
              ? null
              : () => _run(() => _repo.accept(b.id), 'Booking accepted.'),
          icon: const Icon(Icons.check),
          label: Text('Accept • ${Formatters.rupees(b.farePerSeat)} / seat'),
        ),
        Row(
          children: [
            if (canCounter) ...[
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : _counter,
                  child: const Text('Counter'),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: OutlinedButton(
                onPressed: _busy ? null : _reject,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.error),
                ),
                child: const Text('Reject'),
              ),
            ),
          ],
        ),
      ]);
    } else if (_myTurn && !widget.asDriver) {
      buttons.addAll([
        FilledButton.icon(
          onPressed: _busy
              ? null
              : () => _run(
                  () => _repo.acceptDriverOffer(b.id),
                  'Fare agreed — you\'re booked!',
                ),
          icon: const Icon(Icons.check),
          label: Text('Accept ${Formatters.rupees(b.farePerSeat)} / seat'),
        ),
        Row(
          children: [
            if (canCounter) ...[
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : _counter,
                  child: const Text('Counter'),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: OutlinedButton(
                onPressed: _busy ? null : _cancel,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.error),
                ),
                child: const Text('Decline'),
              ),
            ),
          ],
        ),
      ]);
    } else if (!widget.asDriver &&
        (b.status == 'REQUESTED' || b.status == 'ACCEPTED')) {
      buttons.add(
        OutlinedButton(
          onPressed: _busy ? null : _cancel,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.error,
            side: const BorderSide(color: AppColors.error),
          ),
          child: Text(
            b.status == 'ACCEPTED' ? 'Cancel booking' : 'Cancel request',
          ),
        ),
      );
    }
    if (!widget.asDriver && b.status == 'IN_PROGRESS') {
      buttons.add(
        FilledButton(
          onPressed: _busy ? null : _reached,
          child: const Text('I have arrived'),
        ),
      );
    }
    if (buttons.isEmpty && _error == null) return null;

    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        color: Colors.white,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              ErrorBanner(_error!),
              const SizedBox(height: 8),
            ],
            for (var i = 0; i < buttons.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              buttons[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.booking,
    required this.asDriver,
    required this.justSent,
  });

  final Booking booking;
  final bool asDriver;
  final bool justSent;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final other = b.other.fullName.split(' ').first;
    final myTurn = b.waitingFor == (asDriver ? 'DRIVER' : 'PASSENGER');

    final (
      IconData icon,
      Color color,
      String title,
      String text,
    ) = switch (b.status) {
      'REQUESTED' when myTurn && asDriver => (
        Icons.notifications_active_outlined,
        AppColors.tertiary,
        'Your reply is needed',
        b.hasOffer
            ? '$other offers ${Formatters.rupees(b.farePerSeat)} per seat. Accept, counter or reject.'
            : '$other wants to join your ride. Accept or reject.',
      ),
      'REQUESTED' when myTurn => (
        Icons.handshake_outlined,
        AppColors.tertiary,
        'Counter-offer from the driver',
        '$other can do ${Formatters.rupees(b.farePerSeat)} per seat. Accept it or make another offer.',
      ),
      'REQUESTED' => (
        Icons.hourglass_top_rounded,
        AppColors.secondary,
        justSent && !asDriver ? 'Request sent!' : 'Waiting for a reply',
        asDriver
            ? 'Waiting for $other to answer your counter-offer.'
            : 'We notified $other. Your seat is held while they decide (up to 30 minutes).',
      ),
      'ACCEPTED' => (
        Icons.check_circle,
        AppColors.secondary,
        'Booking confirmed',
        asDriver
            ? '$other is coming on this ride.'
            : 'You\'re booked! $other\'s number is shown below.',
      ),
      'REJECTED' => (
        Icons.cancel_outlined,
        AppColors.error,
        'Request rejected',
        b.rejectionReason ?? 'The driver could not take this booking.',
      ),
      'CANCELLED' => (
        Icons.block,
        AppColors.error,
        'Booking cancelled',
        'This booking was cancelled.',
      ),
      'EXPIRED' => (
        Icons.timer_off_outlined,
        AppColors.outline,
        'Request expired',
        'There was no reply in time. The seat has been released.',
      ),
      'IN_PROGRESS' => (
        Icons.directions_car,
        AppColors.secondary,
        'Ride in progress',
        'Have a safe trip!',
      ),
      _ => (
        Icons.flag_outlined,
        AppColors.secondary,
        'Ride completed',
        'Thanks for riding together.',
      ),
    };

    // Solid tints: a see-through green turned grey on the screen background.
    final tint = switch (color) {
      AppColors.error => AppColors.errorSurface,
      AppColors.tertiary => AppColors.amberTint,
      AppColors.outline => AppColors.greyTint,
      _ => AppColors.greenTint,
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.headlineSm.copyWith(color: color)),
                const SizedBox(height: 4),
                Text(text, style: AppText.bodyMd),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      boxShadow: AppColors.softShadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: AppText.labelLg),
        const SizedBox(height: 10),
        child,
      ],
    ),
  );
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.booking,
    required this.asDriver,
    required this.onChatClosed,
  });

  final VoidCallback onChatClosed;

  final Booking booking;
  final bool asDriver;

  @override
  Widget build(BuildContext context) {
    final person = booking.other;
    return _Card(
      title: asDriver ? 'Passenger' : 'Driver',
      child: Row(
        children: [
          PersonAvatar(
            name: person.fullName,
            photoUrl: person.photoUrl,
            radius: 26,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(person.fullName, style: AppText.labelLg),
                RatingSummary(rating: person.rating, count: person.ratingCount),
                Text(
                  person.phone ??
                      'Phone number is shared once the booking is confirmed',
                  style: person.phone != null
                      ? AppText.labelMd.copyWith(color: AppColors.secondary)
                      : AppText.bodySm,
                ),
              ],
            ),
          ),
          if (person.ratingCount > 0)
            TextButton(
              onPressed: () => ReviewsScreen(
                userId: person.id,
                title: person.fullName,
                asDriver: !asDriver,
                rating: person.rating,
                count: person.ratingCount,
              ).open(context),
              child: const Text('Reviews'),
            ),
          if (ChatButton.shownFor(booking))
            ChatButton(
              booking: booking,
              asDriver: asDriver,
              onClosed: onChatClosed,
            ),
        ],
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final seats = [
      if (b.femaleSeats > 0)
        '${b.femaleSeats} ${b.femaleSeats == 1 ? 'woman' : 'women'}',
      if (b.maleSeats > 0) '${b.maleSeats} ${b.maleSeats == 1 ? 'man' : 'men'}',
    ].join(' • ');
    return _Card(
      title: 'Trip',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(b.routeName, style: AppText.bodySm),
          const SizedBox(height: 4),
          Text(Formatters.dayTime(b.departureTime), style: AppText.labelLg),
          const SizedBox(height: 12),
          _point(const Color(0xFF2E7D32), 'Pickup', b.pickup.name),
          const SizedBox(height: 8),
          _point(const Color(0xFFC62828), 'Drop-off', b.dropoff.name),
          const SizedBox(height: 12),
          Text(
            '${b.seats} seat${b.seats == 1 ? '' : 's'} — $seats',
            style: AppText.labelMd,
          ),
          if (b.specialRequest.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Message: "${b.specialRequest}"', style: AppText.bodySm),
          ],
        ],
      ),
    );
  }

  Widget _point(Color color, String label, String name) => Row(
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr(label).toUpperCase(), style: AppText.fieldLabel),
            Text(name, style: AppText.labelMd),
          ],
        ),
      ),
    ],
  );
}

class _FareCard extends StatelessWidget {
  const _FareCard({required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    Widget row(String label, String value, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: bold ? AppText.labelLg : AppText.bodySm),
          ),
          Text(
            value,
            style: (bold ? AppText.headlineSm : AppText.labelMd).copyWith(
              color: bold ? AppColors.primaryDeep : null,
            ),
          ),
        ],
      ),
    );
    return _Card(
      title: 'Fare',
      child: Column(
        children: [
          row(
            'Driver\'s price per seat',
            Formatters.rupees(b.listedFarePerSeat),
          ),
          if (b.farePerSeat != b.listedFarePerSeat)
            row(
              b.isPending ? 'Offer on the table' : 'Agreed fare per seat',
              Formatters.rupees(b.farePerSeat),
            ),
          row('Seats', '${b.seats}'),
          const Divider(height: 16),
          row('Total', Formatters.rupees(b.totalFare), bold: true),
        ],
      ),
    );
  }
}

class _OffersCard extends StatelessWidget {
  const _OffersCard({required this.booking, required this.asDriver});

  final Booking booking;
  final bool asDriver;

  @override
  Widget build(BuildContext context) {
    final mine = asDriver ? 'DRIVER' : 'PASSENGER';
    return _Card(
      title: 'Negotiation',
      child: Column(
        children: [
          for (final offer in booking.offers)
            Align(
              alignment: offer.madeBy == mine
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: offer.madeBy == mine
                      ? AppColors.secondaryContainer.withValues(alpha: 0.5)
                      : AppColors.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${offer.madeBy == mine ? 'You' : (offer.madeBy == 'DRIVER' ? 'Driver' : 'Passenger')} offered',
                      style: AppText.bodySm,
                    ),
                    Text(
                      '${Formatters.rupees(offer.farePerSeat)} / seat',
                      style: AppText.labelLg,
                    ),
                    Text(
                      Formatters.time(offer.at),
                      style: AppText.bodySm.copyWith(fontSize: 10),
                    ),
                  ],
                ),
              ),
            ),
          if (booking.isPending && booking.isNegotiable)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${booking.offersLeft} offer(s) left in this negotiation.',
                style: AppText.bodySm,
              ),
            ),
        ],
      ),
    );
  }
}
