import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../bookings/data/booking.dart';
import 'my_qr_screen.dart';
import 'receipt_sheet.dart';

/// Where the payment of a finished booking stands, and what to do next.
class PaymentCard extends StatelessWidget {
  const PaymentCard({
    super.key,
    required this.booking,
    required this.asDriver,
    required this.busy,
    required this.onPay,
    required this.onAnswer,
  });

  final Booking booking;
  final bool asDriver;
  final bool busy;
  final VoidCallback onPay;

  /// Driver: did the money arrive?
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final payment = b.payment!;
    final name = b.other.fullName.split(' ').first;
    final amount = Formatters.rupees(payment.amount);

    final (Color tint, String title, String text) = switch (b.paymentStatus) {
      'PENDING' when asDriver => (
        AppColors.amberTint,
        'Collect $amount from $name',
        'In cash, or let $name scan your QR. We ask you to confirm once '
            '$name says it is paid.',
      ),
      'PENDING' => (
        AppColors.amberTint,
        'Pay $name $amount',
        'In cash or to their bank, directly to the driver.',
      ),
      'PASSENGER_CONFIRMED' when asDriver => (
        AppColors.amberTint,
        'Did you receive $amount?',
        payment.method == 'BANK'
            ? '$name says they sent it to your bank or wallet. Check your '
                  'account first.'
            : '$name says they paid you in cash.',
      ),
      'PASSENGER_CONFIRMED' => (
        AppColors.greenTint,
        'Waiting for $name',
        'You said you paid $amount. $name will confirm it.',
      ),
      'NOT_RECEIVED' when asDriver => (
        AppColors.amberTint,
        'You did not receive $amount',
        'We asked $name to check it.',
      ),
      'NOT_RECEIVED' => (
        AppColors.errorSurface,
        '$name did not receive $amount',
        'Please check it, then confirm again. For a bank transfer, add a '
            'picture of the receipt.',
      ),
      'IN_REVIEW' => (
        AppColors.amberTint,
        'Our team is checking $amount',
        'This payment is not settled. We may call you.',
      ),
      'UNPAID' => (
        AppColors.errorSurface,
        '$amount was not paid',
        asDriver
            ? 'Our team checked it. It is not in your earnings.'
            : 'Our team checked it. Please still pay $name.',
      ),
      _ => (
        AppColors.greenTint,
        asDriver ? 'You received $amount' : 'You paid $amount',
        'Confirmed by both of you.',
      ),
    };

    final answered =
        b.paymentStatus == 'NOT_RECEIVED' ||
        b.paymentStatus == 'IN_REVIEW' ||
        b.paymentStatus == 'UNPAID';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AppText.headlineSm),
          const SizedBox(height: 2),
          Text(text, style: AppText.bodyMd),
          if (asDriver && payment.receiptUrl != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    showReceiptPicture(context, payment.receiptUrl!),
                icon: const Icon(Icons.receipt_long_outlined),
                label: Text('See $name\'s receipt'),
              ),
            ),
          if (!asDriver && b.mustPay) ...[
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy ? null : onPay,
              child: Text(
                b.paymentStatus == 'PENDING' ? 'Pay now' : 'Check and confirm',
              ),
            ),
          ] else if (asDriver && b.paymentStatus == 'PENDING') ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => MyQrScreen(amount: payment.amount).open(context),
              icon: const Icon(Icons.qr_code_2),
              label: const Text('Show my QR'),
            ),
          ] else if (asDriver && b.paymentStatus == 'PASSENGER_CONFIRMED') ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy ? null : () => onAnswer(false),
                    child: const Text('No'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: busy ? null : () => onAnswer(true),
                    child: const Text('Yes, received'),
                  ),
                ),
              ],
            ),
          ] else if (asDriver && answered) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: busy ? null : () => onAnswer(true),
              child: const Text('I received it now'),
            ),
          ] else if (b.paymentStatus == 'COMPLETED') ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => showReceipt(context, b, asDriver: asDriver),
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('View receipt'),
            ),
          ],
        ],
      ),
    );
  }
}
