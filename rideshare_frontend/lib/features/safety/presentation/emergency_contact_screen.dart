import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/widgets/brand_bar.dart';
import '../../../core/widgets/intro_card.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/phone_input_formatter.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/error_banner.dart';
import '../data/safety_repository.dart';

/// Add or change the person who is emailed when the user presses SOS.
/// Pops with the saved [EmergencyContact].
class EmergencyContactScreen extends StatefulWidget {
  const EmergencyContactScreen({super.key});

  static const routeName = '/emergency-contact';

  @override
  State<EmergencyContactScreen> createState() => _EmergencyContactScreenState();
}

class _EmergencyContactScreenState extends State<EmergencyContactScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _relation = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _relation, _phone, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final contact = await context.read<SafetyRepository>().contact();
      if (!mounted) return;
      if (contact != null) {
        _name.text = contact.name;
        _relation.text = contact.relation;
        _phone.text = contact.phone;
        _email.text = contact.email;
      }
    } on ApiException catch (e) {
      _loadError = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await context.read<SafetyRepository>().saveContact(
        EmergencyContact(
          name: _name.text.trim(),
          relation: _relation.text.trim(),
          phone: _phone.text.trim(),
          email: _email.text.trim(),
        ),
      );
      if (mounted) Navigator.pop(context, saved);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String? Function(String?) _required(String what) =>
      (value) => (value?.trim().isEmpty ?? true) ? 'Please enter $what' : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BrandBar(
        title: 'Emergency contact',
        subtitle: 'Who we alert when you press SOS',
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? Padding(
              padding: const EdgeInsets.all(24),
              child: ErrorBanner(
                _loadError!,
                actionLabel: 'Retry',
                onAction: _load,
              ),
            )
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  const IntroCard(
                    icon: Icons.favorite_rounded,
                    around: [
                      Icons.call_rounded,
                      Icons.location_on_rounded,
                      Icons.mail_rounded,
                    ],
                    colors: IntroCard.danger,
                    color: AppColors.error,
                    title: 'Someone you trust',
                    text:
                        'When you press SOS, we email this person your '
                        'location, your number and the details of your ride. '
                        'Tell them you added them.',
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Full name',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                    validator: _required('their name'),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _relation,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Relation',
                      prefixIcon: Icon(Icons.diversity_1_outlined),
                      hintText: 'Father, sister, friend',
                    ),
                    validator: _required('how you know them'),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    inputFormatters: [PhoneInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Mobile number',
                      prefixIcon: Icon(Icons.phone_outlined),
                      hintText: '03001234567',
                    ),
                    validator: Validators.phone,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.mail_outline),
                    ),
                    validator: Validators.email,
                  ),
                ],
              ),
            ),
      bottomNavigationBar: _loading || _loadError != null
          ? null
          : SafeArea(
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
                      child: Text(_saving ? 'Saving…' : 'Save contact'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
