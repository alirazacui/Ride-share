import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/success_tick.dart';
import '../../bookings/data/booking.dart';
import '../data/payment.dart';

/// Digital receipt of a payment both people confirmed.
Future<void> showReceipt(
  BuildContext context,
  Booking b, {
  required bool asDriver,
}) {
  final payment = b.payment!;
  Widget row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 104, child: Text(label, style: AppText.bodyMd)),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: AppText.labelLg,
          ),
        ),
      ],
    ),
  );

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SuccessTick(),
            Text(
              Formatters.rupees(payment.amount),
              textAlign: TextAlign.center,
              style: AppText.headlineLgMobile.copyWith(
                fontSize: 40,
                height: 1.25,
              ),
            ),
            const Text(
              'Paid and confirmed',
              textAlign: TextAlign.center,
              style: AppText.bodyMd,
            ),
            const Divider(height: 32),
            row(asDriver ? 'From' : 'Paid to', b.other.fullName),
            row('Method', methodLabel(payment.method)),
            if (payment.settledAt != null)
              row('Confirmed', Formatters.dayTime(payment.settledAt!)),
            row('Pickup', b.pickup.name),
            row('Drop-off', b.dropoff.name),
            row('Seats', '${b.seats}'),
            row('Receipt no.', 'RS-${payment.id.toString().padLeft(6, '0')}'),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The picture the passenger added.
Future<void> showReceiptPicture(
  BuildContext context,
  String url,
) => showDialog<void>(
  context: context,
  builder: (context) => Dialog(
    clipBehavior: Clip.antiAlias,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: InteractiveViewer(
            child: Image.network(
              url,
              errorBuilder: (_, _, _) => const Padding(
                padding: EdgeInsets.all(32),
                child: Text('The picture did not load.'),
              ),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            'Pictures can be edited. Check your account before you confirm.',
            style: AppText.bodySm,
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  ),
);
