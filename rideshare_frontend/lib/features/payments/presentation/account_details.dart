import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../data/payment.dart';

/// Bank or wallet name, account title and number with a copy button.
class AccountDetails extends StatefulWidget {
  const AccountDetails(this.to, {super.key});

  final PayTo to;

  @override
  State<AccountDetails> createState() => _AccountDetailsState();
}

class _AccountDetailsState extends State<AccountDetails> {
  /// Said on the button: a snack bar would hide behind the payment sheet.
  bool _copied = false;

  PayTo get to => widget.to;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: to.accountNumber));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.surfaceLow,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(to.bankName, style: AppText.labelLg),
        if (to.accountTitle.isNotEmpty)
          Text(to.accountTitle, style: AppText.bodyMd),
        const SizedBox(height: 8),
        SelectableText(to.accountNumber, style: AppText.headlineSm),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(44),
            textStyle: AppText.labelLg,
          ),
          onPressed: _copy,
          icon: Icon(_copied ? Icons.check : Icons.copy, size: 18),
          label: Text(_copied ? 'Copied' : 'Copy account number'),
        ),
      ],
    ),
  );
}

/// The whole QR picture on white, so a camera can read it.
class QrPicture extends StatelessWidget {
  const QrPicture(this.url, {super.key, this.size = 220});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Image.network(
        url,
        fit: BoxFit.contain,
        semanticLabel: 'Payment QR code',
        errorBuilder: (_, _, _) => const Center(
          child: Text(
            'The QR picture did not load.',
            textAlign: TextAlign.center,
            style: AppText.bodySm,
          ),
        ),
      ),
    ),
  );
}
