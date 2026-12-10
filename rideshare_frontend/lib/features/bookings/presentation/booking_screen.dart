import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/text_input_dialog.dart';
import '../../rides/presentation/ride_detail_screen.dart'
    show showFareOfferDialog;
import '../data/booking.dart';
import '../data/bookings_repository.dart';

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

  BookingsRepository get _repo => context.read<BookingsRepository>();
  bool get _myTurn =>
      _booking?.waitingFor == (widget.asDriver ? 'DRIVER' : 'PASSENGER');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final booking = await _repo.load(
        widget.bookingId,
        asDriver: widget.asDriver,
      );
      if (mounted) setState(() => _booking = booking);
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
    } on ApiException catch (e) {
      setState(() => _error = e.message);
      _load(); // the other side may have answered meanwhile
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
      min: 50,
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
    final reason = await _askReason(
      title: 'Cancel this booking?',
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
  }) => showTextInputDialog(
    context,
    title: title,
    hint: hint,
    confirmLabel: confirm,
    maxLength: 200,
    destructive: true,
  );

  @override
  Widget build(BuildContext context) {
    final b = _booking;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(
          widget.asDriver ? 'Booking request' : 'Your booking',
          style: AppText.headlineSm,
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: b == null
          ? Center(
              child: _loadError == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: ErrorBanner(
                        _loadError!,
                        actionLabel: 'Retry',
                        onAction: _load,
                      ),
                    ),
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
                  const SizedBox(height: 12),
                  _PersonCard(booking: b, asDriver: widget.asDriver),
                  const SizedBox(height: 12),
                  _TripCard(booking: b),
                  const SizedBox(height: 12),
                  _FareCard(booking: b),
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

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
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
  const _PersonCard({required this.booking, required this.asDriver});

  final Booking booking;
  final bool asDriver;

  @override
  Widget build(BuildContext context) {
    final person = booking.other;
    return _Card(
      title: asDriver ? 'Passenger' : 'Driver',
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: AppColors.primaryContainer,
            foregroundImage: person.photoUrl == null
                ? null
                : NetworkImage(person.photoUrl!),
            child: Text(
              person.fullName.isEmpty ? '?' : person.fullName[0].toUpperCase(),
              style: AppText.labelLg.copyWith(color: Colors.white),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(person.fullName, style: AppText.labelLg),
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
            Text(label.toUpperCase(), style: AppText.fieldLabel),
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
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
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
