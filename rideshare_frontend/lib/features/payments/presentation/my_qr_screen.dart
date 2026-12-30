import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/auth_controller.dart';
import 'account_details.dart';
import 'payment_details_screen.dart';

/// The driver holds this up; the passenger scans it with their bank app.
class MyQrScreen extends StatelessWidget {
  const MyQrScreen({super.key, this.amount});

  static const routeName = '/my-qr';

  /// What this passenger owes, when opened from a booking.
  final int? amount;

  Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: routeName),
      builder: (_) => this,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController?>()?.user;
    final to = user?.payTo;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: const Text('Get paid', style: AppText.headlineSm),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          if (amount != null)
            Text(
              Formatters.rupees(amount!),
              textAlign: TextAlign.center,
              style: AppText.headlineLgMobile.copyWith(
                fontSize: 44,
                height: 1.2,
                color: AppColors.primaryDeep,
              ),
            ),
          if (to == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Add your bank or wallet and passengers can pay you without '
                'cash. Without it, they pay you in cash.',
                textAlign: TextAlign.center,
                style: AppText.bodyMd,
              ),
            ),
          if (to?.qrUrl != null) ...[
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (_, box) => QrPicture(
                to!.qrUrl!,
                size: box.maxWidth.clamp(0, 340).toDouble(),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Ask your passenger to scan this with their bank app.',
              textAlign: TextAlign.center,
              style: AppText.bodyMd,
            ),
          ],
          if (to != null && to.accountNumber.isNotEmpty) ...[
            const SizedBox(height: 20),
            AccountDetails(to),
          ],
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => const PaymentDetailsScreen().open(context),
            child: Text(to == null ? 'Add bank details' : 'Change details'),
          ),
        ],
      ),
    );
  }
}
