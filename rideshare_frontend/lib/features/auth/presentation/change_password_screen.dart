import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/open_screen.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/busy_button.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/password_field.dart';
import '../../../core/widgets/password_rules.dart';
import '../auth_controller.dart';

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  static const routeName = '/change-password';

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _old = TextEditingController();
  final _new = TextEditingController();
  bool _busy = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _fieldErrors = const {};
    });
    try {
      await context.read<AuthController>().changePassword(_old.text, _new.text);
      if (!mounted) return;
      showNote(context, 'Password changed. Your other phones are signed out.');
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _fieldErrors = e.fieldErrors;
        _error = e.message;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surface,
    appBar: AppBar(
      title: const Text('Change password', style: AppText.headlineSm),
    ),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) ...[
            ErrorBanner(_error!),
            const SizedBox(height: 16),
          ],
          PasswordField(
            controller: _old,
            label: 'Current password',
            enabled: !_busy,
            textInputAction: TextInputAction.next,
            errorText: _fieldErrors['old_password'],
            validator: (v) =>
                (v ?? '').isEmpty ? 'Please enter your current password' : null,
          ),
          const SizedBox(height: 16),
          PasswordField(
            controller: _new,
            label: 'New password',
            enabled: !_busy,
            autofillHints: const [AutofillHints.newPassword],
            errorText: _fieldErrors['new_password'],
            validator: (v) => v == _old.text && v!.isNotEmpty
                ? 'Choose a different password'
                : Validators.newPassword(v),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 6),
          PasswordRules(password: _new.text),
          const SizedBox(height: 24),
          BusyButton(label: 'Change password', busy: _busy, onPressed: _save),
        ],
      ),
    ),
  );
}
