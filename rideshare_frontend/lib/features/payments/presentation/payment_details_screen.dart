import 'package:flutter/services.dart';

import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/widgets/brand_bar.dart';
import '../../../core/widgets/intro_card.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/photo_picker.dart';
import '../../../core/widgets/error_banner.dart';
import '../../auth/auth_controller.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/presentation/document_photo_card.dart';

/// Optional: the bank or wallet where passengers pay this user, and its QR.
class PaymentDetailsScreen extends StatefulWidget {
  const PaymentDetailsScreen({super.key});

  static const routeName = '/payment-details';

  Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: routeName),
      builder: (_) => this,
    ),
  );

  @override
  State<PaymentDetailsScreen> createState() => _PaymentDetailsScreenState();
}

class _PaymentDetailsScreenState extends State<PaymentDetailsScreen> {
  final _form = GlobalKey<FormState>();
  late final _user = context.read<AuthController>().user;
  late final _bank = TextEditingController(text: _user?.payTo?.bankName);
  late final _title = TextEditingController(
    text: _user?.payTo?.accountTitle ?? _user?.fullName,
  );
  late final _number = TextEditingController(text: _user?.payTo?.accountNumber);
  late String? _qrUrl = _user?.payTo?.qrUrl;
  PickedPhoto? _qr;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _bank.dispose();
    _title.dispose();
    _number.dispose();
    super.dispose();
  }

  Future<void> _pick(PhotoSource source) async {
    try {
      final photo = await context.read<PhotoPicker>().pick(source);
      if (photo != null && mounted) {
        setState(() {
          _qr = photo;
          _error = null;
        });
      }
    } on PhotoTooLargeException {
      if (mounted) {
        setState(
          () => _error = 'That picture is too large. Please try another one.',
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open your pictures.');
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final auth = context.read<AuthController>();
    final hasAccount = _number.text.isNotEmpty;
    try {
      final user = await context.read<ProfileRepository>().savePaymentDetails(
        bankName: _bank.text.trim(),
        accountTitle: hasAccount ? _title.text.trim() : '',
        accountNumber: _number.text,
        qr: _qr,
        removeQr: _qr == null && _qrUrl == null && _user?.payTo?.qrUrl != null,
      );
      auth.updateUser(user);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Payment details saved.')));
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasQr = _qr != null || _qrUrl != null;
    return Scaffold(
      appBar: BrandBar(
        title: 'Payment details',
        subtitle: 'How passengers pay you',
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            const IntroCard(
              icon: Icons.account_balance_wallet_rounded,
              around: [
                Icons.qr_code_2_rounded,
                Icons.payments_rounded,
                Icons.check_rounded,
              ],
              title: 'Get paid without cash',
              text:
                  'Optional. When you drive, a passenger sees this after their '
                  'ride and pays you directly. Without it, they pay you in '
                  'cash.',
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _bank,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Bank or wallet',
                prefixIcon: Icon(Icons.account_balance_outlined),
                hintText: 'Meezan Bank',
                counterText: '',
              ),
              validator: (value) =>
                  value!.trim().isEmpty && _number.text.isNotEmpty
                  ? 'Please enter the bank or wallet'
                  : null,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final name in ['JazzCash', 'Easypaisa'])
                  ActionChip(
                    label: Text(name),
                    onPressed: () => _bank.text = name,
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _title,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Name on the account',
                prefixIcon: Icon(Icons.person_outline),
                counterText: '',
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _number,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
              ],
              maxLength: 34,
              decoration: const InputDecoration(
                labelText: 'Account number or IBAN',
                prefixIcon: Icon(Icons.tag_rounded),
                counterText: '',
              ),
              validator: (value) {
                if (value!.isEmpty) {
                  return _bank.text.trim().isEmpty
                      ? null
                      : 'Please enter the account number';
                }
                return value.length < 8 ? 'This number is too short' : null;
              },
            ),
            const SizedBox(height: 24),
            const Text('QR code', style: AppText.headlineSm),
            const SizedBox(height: 4),
            const Text(
              'Save the QR picture from your bank app and add it here. '
              'Crop it so only the QR is left.',
              style: AppText.bodyMd,
            ),
            const SizedBox(height: 12),
            Center(
              child: SizedBox(
                width: 240,
                child: DocumentPhotoCard(
                  label: 'QR code',
                  icon: Icons.qr_code_2,
                  aspectRatio: 1,
                  fit: BoxFit.contain,
                  localPhoto: _qr,
                  remoteUrl: _qrUrl,
                  enabled: !_saving,
                  onPick: _pick,
                ),
              ),
            ),
            if (hasQr)
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        _qr = null;
                        _qrUrl = null;
                      }),
                child: const Text('Remove QR code'),
              ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null) ...[
                ErrorBanner(_error!),
                const SizedBox(height: 8),
              ],
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Saving…' : 'Save payment details'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
