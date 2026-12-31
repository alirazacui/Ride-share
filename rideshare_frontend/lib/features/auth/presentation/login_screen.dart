import 'package:flutter/services.dart';

import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/config/api_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_logo.dart';
import '../../../core/utils/open_screen.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/appear.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/language_switch.dart';
import '../../../core/widgets/password_field.dart';
import '../../../core/widgets/route_drive.dart';
import '../../home/home_screen.dart';
import '../auth_controller.dart';
import 'forgot_password_screen.dart';
import 'otp_screen.dart';
import 'register_screen.dart';
import 'server_button.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  static const routeName = '/login';

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();

  bool _loading = false;
  bool _keepSignedIn = true;
  String? _error;
  bool _needsVerification = false;

  // Fields fade/slide in one after another once the logo has landed.
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..forward();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    _entrance.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _needsVerification = false;
    });
    if (!_formKey.currentState!.validate()) return;

    setState(() => _loading = true);
    try {
      await context.read<AuthController>().login(
        _email.text,
        _password.text,
        keepSignedIn: _keepSignedIn,
      );
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: HomeScreen.routeName),
          builder: (_) => const HomeScreen(),
        ),
        (_) => false,
      );
    } on ApiException catch (e) {
      setState(() {
        _error = _messageFor(e);
        _needsVerification = e.code == 'email_not_verified';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _messageFor(ApiException e) => switch (e.code) {
    'email_not_verified' =>
      'Your email is not verified yet. Tap "Verify now" to get a new code.',
    'account_banned' => 'This account has been banned. Please contact support.',
    _ => e.message,
  };

  Future<void> _forgotPassword() async {
    final email = await openScreen<String>(
      context,
      ForgotPasswordScreen.routeName,
      ForgotPasswordScreen(email: _email.text.trim()),
    );
    if (email == null || !mounted) return;
    setState(() {
      _error = null;
      _email.text = email;
      _password.clear();
    });
    showNote(context, 'Password changed. Log in with your new password.');
  }

  void _openRegister() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: RegisterScreen.routeName),
        builder: (_) => const RegisterScreen(),
      ),
    );
  }

  /// Account exists but email was never verified: send a fresh code and
  /// open the code screen.
  Future<void> _verifyNow() async {
    final email = _email.text.trim().toLowerCase();
    var codeSent = true;
    try {
      await context.read<AuthController>().resendOtp(email);
    } on ApiException catch (e) {
      // A code sent less than a minute ago is still valid; anything else is shown.
      if (e.code != 'otp_cooldown') {
        setState(() => _error = e.message);
        return;
      }
      codeSent = false;
    }
    if (!mounted) return;
    setState(() {
      _error = null;
      _needsVerification = false;
    });
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: OtpScreen.routeName),
        builder: (_) => OtpScreen(email: email, codeJustSent: codeSent),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget appear(int i, Widget child) =>
        Appear(controller: _entrance, index: i, child: child);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: AutofillGroup(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: LanguageSwitch()),
                        const SizedBox(height: 14),
                        const Center(child: AppLogo(width: 210)),
                        const SizedBox(height: 8),
                        const RouteDrive(
                          height: 72,
                          carColor: AppColors.secondary,
                        ),
                        const SizedBox(height: 16),
                        appear(
                          0,
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Welcome back',
                                style: textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Log in to find or offer a ride.',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        if (_error != null) ...[
                          ErrorBanner(
                            _error!,
                            actionLabel: _needsVerification
                                ? 'Verify now'
                                : null,
                            onAction: _needsVerification ? _verifyNow : null,
                          ),
                          const SizedBox(height: 16),
                        ],
                        appear(
                          1,
                          TextFormField(
                            controller: _email,
                            enabled: !_loading,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.email],
                            autocorrect: false,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                              prefixIcon: Icon(Icons.mail_outline),
                            ),
                            validator: Validators.email,
                            onFieldSubmitted: (_) =>
                                _passwordFocus.requestFocus(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        appear(
                          2,
                          PasswordField(
                            controller: _password,
                            focusNode: _passwordFocus,
                            enabled: !_loading,
                            validator: (value) => (value ?? '').isEmpty
                                ? 'Please enter your password'
                                : null,
                            onSubmitted: (_) => _submit(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        appear(
                          3,
                          Material(
                            type: MaterialType.transparency,
                            child: CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              secondary: TextButton(
                                onPressed: _loading ? null : _forgotPassword,
                                child: const Text('Forgot password?'),
                              ),
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(
                                'Keep me signed in',
                                style: textTheme.bodyMedium,
                              ),
                              value: _keepSignedIn,
                              onChanged: _loading
                                  ? null
                                  : (on) => setState(() => _keepSignedIn = on!),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        appear(
                          3,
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
                                : const Text('Log in'),
                          ),
                        ),
                        const SizedBox(height: 20),
                        appear(
                          4,
                          Row(
                            children: [
                              const Expanded(
                                child: Divider(color: AppColors.border),
                              ),
                              Flexible(
                                flex: 3,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Text(
                                    'New to Ride Share?',
                                    textAlign: TextAlign.center,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                              const Expanded(
                                child: Divider(color: AppColors.border),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        appear(
                          5,
                          OutlinedButton(
                            onPressed: _loading ? null : _openRegister,
                            child: const Text('Create an account'),
                          ),
                        ),
                        if (ApiConfig.testBuild) ...[
                          const SizedBox(height: 8),
                          const ServerButton(),
                        ],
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
