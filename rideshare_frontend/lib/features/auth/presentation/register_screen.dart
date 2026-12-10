import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/cnic_input_formatter.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_logo.dart';
import '../../../core/widgets/appear.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/password_field.dart';
import '../../../core/widgets/password_rules.dart';
import '../auth_controller.dart';
import 'otp_screen.dart';

/// Sign up with only: first name, email, password and CNIC.
/// The rest of the profile is completed later inside the app.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  static const routeName = '/register';

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _firstName = TextEditingController();
  final _email = TextEditingController();
  final _cnic = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();

  bool _loading = false;
  bool _showRules = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..forward();

  @override
  void initState() {
    super.initState();
    _passwordFocus.addListener(() {
      if (_passwordFocus.hasFocus && !_showRules) {
        setState(() => _showRules = true);
      }
    });
  }

  @override
  void dispose() {
    _firstName.dispose();
    _email.dispose();
    _cnic.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    _entrance.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _fieldErrors = const {};
    });
    if (!_formKey.currentState!.validate()) {
      setState(() => _showRules = true);
      return;
    }

    setState(() => _loading = true);
    final email = _email.text.trim().toLowerCase();
    try {
      await context.read<AuthController>().register(
        firstName: _firstName.text,
        email: email,
        password: _password.text,
        cnic: _cnic.text,
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: OtpScreen.routeName),
          builder: (_) => OtpScreen(email: email),
        ),
      );
    } on ApiException catch (e) {
      setState(() {
        _fieldErrors = e.fieldErrors;
        // Field problems are shown under the fields; anything else in the banner.
        final shownOnField = e.fieldErrors.keys.any(
          (k) => const {'first_name', 'email', 'cnic', 'password'}.contains(k),
        );
        _error = shownOnField ? null : e.message;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Clear a server error as soon as the user edits that field.
  void _clearFieldError(String field) {
    if (_fieldErrors.containsKey(field)) {
      setState(() => _fieldErrors = Map.of(_fieldErrors)..remove(field));
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget appear(int i, Widget child) =>
        Appear(controller: _entrance, index: i, child: child);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          leading: BackButton(
            onPressed: _loading ? null : () => Navigator.of(context).pop(),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: AutofillGroup(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: AppLogo(width: 150)),
                        const SizedBox(height: 24),
                        appear(
                          0,
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Create your account',
                                style: textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'It only takes a minute. You can add the rest later.',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        if (_error != null) ...[
                          ErrorBanner(_error!),
                          const SizedBox(height: 16),
                        ],
                        appear(
                          1,
                          TextFormField(
                            controller: _firstName,
                            enabled: !_loading,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.givenName],
                            decoration: InputDecoration(
                              labelText: 'First name',
                              prefixIcon: const Icon(Icons.person_outline),
                              errorText: _fieldErrors['first_name'],
                            ),
                            validator: Validators.firstName,
                            onChanged: (_) => _clearFieldError('first_name'),
                          ),
                        ),
                        const SizedBox(height: 16),
                        appear(
                          2,
                          TextFormField(
                            controller: _email,
                            enabled: !_loading,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.email],
                            autocorrect: false,
                            decoration: InputDecoration(
                              labelText: 'Email',
                              prefixIcon: const Icon(Icons.mail_outline),
                              errorText: _fieldErrors['email'],
                            ),
                            validator: Validators.email,
                            onChanged: (_) => _clearFieldError('email'),
                          ),
                        ),
                        const SizedBox(height: 16),
                        appear(
                          3,
                          TextFormField(
                            controller: _cnic,
                            enabled: !_loading,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            inputFormatters: [CnicInputFormatter()],
                            decoration: InputDecoration(
                              labelText: 'CNIC',
                              hintText: '35202-1234567-1',
                              prefixIcon: const Icon(Icons.badge_outlined),
                              errorText: _fieldErrors['cnic'],
                            ),
                            validator: Validators.cnic,
                            onChanged: (_) => _clearFieldError('cnic'),
                            onFieldSubmitted: (_) =>
                                _passwordFocus.requestFocus(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        appear(
                          4,
                          PasswordField(
                            controller: _password,
                            focusNode: _passwordFocus,
                            enabled: !_loading,
                            errorText: _fieldErrors['password'],
                            autofillHints: const [AutofillHints.newPassword],
                            validator: Validators.newPassword,
                            onChanged: (_) {
                              _clearFieldError('password');
                              setState(() {}); // refresh the rules checklist
                            },
                            onSubmitted: (_) => _submit(),
                          ),
                        ),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOut,
                          child: _showRules
                              ? Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    4,
                                    8,
                                    4,
                                    0,
                                  ),
                                  child: PasswordRules(
                                    password: _password.text,
                                  ),
                                )
                              : const SizedBox(width: double.infinity),
                        ),
                        const SizedBox(height: 28),
                        appear(
                          5,
                          FilledButton(
                            onPressed: _loading ? null : _submit,
                            child: _loading
                                ? const SizedBox.square(
                                    dimension: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text('Create account'),
                          ),
                        ),
                        const SizedBox(height: 16),
                        appear(
                          6,
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Already have an account?',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              TextButton(
                                onPressed: _loading
                                    ? null
                                    : () => Navigator.of(context).pop(),
                                child: const Text(
                                  'Log in',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
