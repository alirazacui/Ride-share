import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/open_screen.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/busy_button.dart';
import '../../../core/widgets/code_input.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/password_field.dart';
import '../../../core/widgets/password_rules.dart';
import '../../../core/widgets/route_drive.dart';
import '../auth_controller.dart';

/// Email, then the emailed code with a new password.
/// Pops with the email once the password is changed.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = ''});

  static const routeName = '/forgot-password';
  final String email;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _codeFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final Listenable l in [_code, _password, _codeFocus]) {
      l.addListener(_redraw);
    }
  }

  @override
  void dispose() {
    for (final ChangeNotifier c in [
      _email,
      _code,
      _password,
      _codeFocus,
      _passwordFocus,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _redraw() => setState(() {});

  Future<void> _run(Future<void> Function(AuthController auth) action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(context.read<AuthController>());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    if (!_codeSent && !_form.currentState!.validate()) return;
    await _run((auth) async {
      await auth.forgotPassword(_email.text);
      if (!mounted) return;
      if (_codeSent) showNote(context, 'We sent a new code.');
      setState(() {
        _codeSent = true;
        _code.clear();
      });
    });
  }

  Future<void> _save() async {
    if (_code.text.length < 6) {
      setState(() => _error = 'Please enter the 6-digit code.');
      return;
    }
    if (!_form.currentState!.validate()) return;
    await _run((auth) async {
      await auth.resetPassword(
        email: _email.text,
        otp: _code.text,
        newPassword: _password.text,
      );
      if (mounted) Navigator.pop(context, _email.text.trim());
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              children: [
                const RouteDrive(height: 80, carColor: AppColors.secondary),
                const SizedBox(height: 20),
                Text(
                  _codeSent ? 'Choose a new password' : 'Forgot your password?',
                  style: AppText.headlineLgMobile,
                ),
                const SizedBox(height: 6),
                Text(
                  _codeSent
                      ? 'If ${_email.text.trim()} has an account, a 6-digit '
                            'code is in its inbox.'
                      : 'Enter your email and we send you a code to choose a '
                            'new one.',
                  style: AppText.bodyMd.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                if (_error != null) ...[
                  ErrorBanner(_error!),
                  const SizedBox(height: 16),
                ],
                if (_codeSent) ..._newPassword() else ..._askEmail(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _askEmail() => [
    TextFormField(
      controller: _email,
      enabled: !_busy,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      autocorrect: false,
      decoration: const InputDecoration(
        labelText: 'Email',
        prefixIcon: Icon(Icons.mail_outline),
      ),
      validator: Validators.email,
      onFieldSubmitted: (_) => _sendCode(),
    ),
    const SizedBox(height: 20),
    BusyButton(label: 'Send code', busy: _busy, onPressed: _sendCode),
  ];

  List<Widget> _newPassword() => [
    CodeInput(
      controller: _code,
      focusNode: _codeFocus,
      enabled: !_busy,
      hasError: false,
      onCompleted: _passwordFocus.requestFocus,
    ),
    const SizedBox(height: 20),
    PasswordField(
      controller: _password,
      focusNode: _passwordFocus,
      label: 'New password',
      enabled: !_busy,
      autofillHints: const [AutofillHints.newPassword],
      validator: Validators.newPassword,
      onSubmitted: (_) => _save(),
    ),
    const SizedBox(height: 6),
    PasswordRules(password: _password.text),
    const SizedBox(height: 20),
    BusyButton(label: 'Change password', busy: _busy, onPressed: _save),
    const SizedBox(height: 8),
    TextButton(
      onPressed: _busy ? null : _sendCode,
      child: const Text('Send the code again'),
    ),
  ];
}
