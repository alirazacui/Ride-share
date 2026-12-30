import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/photo_picker.dart';
import '../../../core/widgets/error_banner.dart';
import '../data/payment.dart';
import 'account_details.dart';

/// Opens when the ride is over: how much, how to pay, "I have paid".
/// [send] does the call; the sheet stays open with the message when it fails.
Future<bool> showPaySheet(
  BuildContext context, {
  required Payment payment,
  required String driverName,
  required Future<void> Function(String method, PickedPhoto? receipt) send,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) =>
          _PaySheet(payment: payment, driverName: driverName, send: send),
    ) ??
    false;

class _PaySheet extends StatefulWidget {
  const _PaySheet({
    required this.payment,
    required this.driverName,
    required this.send,
  });

  final Payment payment;
  final String driverName;
  final Future<void> Function(String method, PickedPhoto? receipt) send;

  @override
  State<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<_PaySheet> {
  late String _method =
      widget.payment.payTo != null && widget.payment.method == 'BANK'
      ? 'BANK'
      : 'CASH';
  PickedPhoto? _receipt;
  bool _busy = false;
  String? _error;

  Future<void> _pickReceipt() async {
    try {
      final photo = await context.read<PhotoPicker>().pick(PhotoSource.gallery);
      if (photo != null && mounted) setState(() => _receipt = photo);
    } on PhotoTooLargeException {
      if (mounted) setState(() => _error = 'That picture is too large.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open your pictures.');
    }
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.send(_method, _method == 'BANK' ? _receipt : null);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.driverName.split(' ').first;
    final to = widget.payment.payTo;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Pay $name',
              textAlign: TextAlign.center,
              style: AppText.headlineSm,
            ),
            Text(
              Formatters.rupees(widget.payment.amount),
              textAlign: TextAlign.center,
              style: AppText.headlineLgMobile.copyWith(
                fontSize: 44,
                height: 1.25,
                color: AppColors.primaryDeep,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'You pay the driver directly. RideShare does not take money.',
              textAlign: TextAlign.center,
              style: AppText.bodyMd,
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: _Choice(
                    icon: Icons.payments_outlined,
                    label: 'Cash',
                    selected: _method == 'CASH',
                    onTap: _busy
                        ? null
                        : () => setState(() => _method = 'CASH'),
                  ),
                ),
                if (to != null) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: _Choice(
                      icon: Icons.account_balance_outlined,
                      label: 'Bank or wallet',
                      selected: _method == 'BANK',
                      onTap: _busy
                          ? null
                          : () => setState(() => _method = 'BANK'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              alignment: Alignment.topCenter,
              child: _method == 'BANK' && to != null
                  ? _bank(to, name)
                  : Text(
                      to == null
                          ? '$name has not added bank details, so please hand '
                                'over the cash.'
                          : 'Hand the cash to $name before you leave.',
                      textAlign: TextAlign.center,
                      style: AppText.bodyMd,
                    ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              ErrorBanner(_error!),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _send,
              child: Text(_busy ? 'Sending…' : 'I have paid'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bank(PayTo to, String name) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (to.accountNumber.isNotEmpty) AccountDetails(to),
      if (to.qrUrl != null) ...[
        const SizedBox(height: 14),
        QrPicture(to.qrUrl!, size: 180),
        const SizedBox(height: 8),
        Text(
          'Scan the QR on $name\'s phone with your bank app.',
          textAlign: TextAlign.center,
          style: AppText.bodySm,
        ),
      ],
      const SizedBox(height: 8),
      TextButton.icon(
        onPressed: _busy ? null : _pickReceipt,
        icon: Icon(_receipt == null ? Icons.attach_file : Icons.check),
        label: Text(
          _receipt == null
              ? 'Add receipt picture (optional)'
              : 'Receipt added. Change it',
        ),
      ),
    ],
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? AppColors.greenTint : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.border,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
          child: Column(
            children: [
              Icon(icon, color: AppColors.primaryDeep, size: 28),
              const SizedBox(height: 6),
              Text(label, style: AppText.labelLg),
            ],
          ),
        ),
      ),
    ),
  );
}
