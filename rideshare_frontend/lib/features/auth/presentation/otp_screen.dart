import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/error_banner.dart';
import '../../home/home_screen.dart';
import '../auth_controller.dart';

/// Enter the 6-digit code emailed after sign-up. On success the user is
/// logged in and taken to the home screen.
class OtpScreen extends StatefulWidget {
  const OtpScreen({super.key, required this.email, this.codeJustSent = true});

  static const routeName = '/verify-email';
  static const codeLength = 6;
  static const resendCooldown = 60; // seconds, same as the backend

  final String email;

  /// false when opened from login for an account whose code may have expired.
  final bool codeJustSent;

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();

  bool _verifying = false;
  bool _resending = false;
  String? _error;
  String? _info;
  int _secondsLeft = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.codeJustSent) _startCooldown();
    _code.addListener(() => setState(() {}));
    _focus.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _startCooldown([int seconds = OtpScreen.resendCooldown]) {
    _timer?.cancel();
    setState(() => _secondsLeft = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsLeft <= 1) timer.cancel();
      if (mounted) setState(() => _secondsLeft--);
    });
  }

  Future<void> _verify() async {
    if (_code.text.length != OtpScreen.codeLength || _verifying) return;
    setState(() {
      _verifying = true;
      _error = null;
      _info = null;
    });
    try {
      await context.read<AuthController>().verifyEmail(
        widget.email,
        _code.text,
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
      if (e.code == 'already_verified') {
        // Nothing to verify — send them back to log in.
        if (!mounted) return;
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Email already verified. Please log in.'),
          ),
        );
        return;
      }
      setState(() => _error = e.message);
      _code.clear();
      HapticFeedback.mediumImpact();
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _error = null;
      _info = null;
    });
    try {
      await context.read<AuthController>().resendOtp(widget.email);
      _code.clear();
      setState(() => _info = 'A new code has been sent to your email.');
      _startCooldown();
    } on ApiException catch (e) {
      // "Please wait N seconds…" — restart the timer with the server's number.
      final wait = int.tryParse(
        RegExp(r'(\d+) second').firstMatch(e.message)?.group(1) ?? '',
      );
      if (e.code == 'otp_cooldown' && wait != null) {
        _startCooldown(wait);
      } else {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _MailBadge(),
                    const SizedBox(height: 24),
                    Text(
                      'Verify your email',
                      textAlign: TextAlign.center,
                      style: textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text.rich(
                      TextSpan(
                        text: 'Enter the 6-digit code we sent to\n',
                        children: [
                          TextSpan(
                            text: widget.email,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 28),
                    if (_error != null) ...[
                      ErrorBanner(_error!),
                      const SizedBox(height: 16),
                    ],
                    _CodeInput(
                      controller: _code,
                      focusNode: _focus,
                      enabled: !_verifying,
                      hasError: _error != null,
                      onCompleted: _verify,
                    ),
                    if (_info != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _info!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.primary),
                      ),
                    ],
                    const SizedBox(height: 28),
                    FilledButton(
                      onPressed:
                          _verifying ||
                              _code.text.length != OtpScreen.codeLength
                          ? null
                          : _verify,
                      child: _verifying
                          ? const SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Verify'),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          "Didn't get the code?",
                          style: textTheme.bodyMedium?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        TextButton(
                          onPressed: _secondsLeft > 0 || _resending
                              ? null
                              : _resend,
                          child: Text(
                            _secondsLeft > 0
                                ? 'Resend in 0:${_secondsLeft.toString().padLeft(2, '0')}'
                                : 'Resend code',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'The code expires in 5 minutes. Check your spam folder too.',
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (kDebugMode) ...[
                      const SizedBox(height: 20),
                      Text(
                        'Testing: the code is printed in the Django server console.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.warning,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Envelope icon in a soft mint circle.
class _MailBadge extends StatelessWidget {
  const _MailBadge();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 88,
        height: 88,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.accent.withValues(alpha: 0.3),
        ),
        child: const Icon(
          Icons.mark_email_unread_outlined,
          size: 42,
          color: AppColors.primary,
        ),
      ),
    );
  }
}

/// Six boxes backed by one invisible text field (so paste and SMS/email
/// autofill work, and the keyboard behaves normally).
class _CodeInput extends StatelessWidget {
  const _CodeInput({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.hasError,
    required this.onCompleted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final bool hasError;
  final VoidCallback onCompleted;

  @override
  Widget build(BuildContext context) {
    final code = controller.text;
    return Semantics(
      label:
          'Verification code, ${code.length} of ${OtpScreen.codeLength} digits entered',
      child: Stack(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < OtpScreen.codeLength; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: _Box(
                      digit: i < code.length ? code[i] : '',
                      active:
                          focusNode.hasFocus &&
                          i == code.length.clamp(0, OtpScreen.codeLength - 1),
                      hasError: hasError,
                    ),
                  ),
                ),
            ],
          ),
          Positioned.fill(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              autofocus: true,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              maxLength: OtpScreen.codeLength,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              showCursor: false,
              enableInteractiveSelection: false,
              style: const TextStyle(color: Colors.transparent, fontSize: 1),
              decoration: const InputDecoration(
                counterText: '',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
              onChanged: (value) {
                if (value.length == OtpScreen.codeLength) onCompleted();
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    required this.digit,
    required this.active,
    required this.hasError,
  });

  final String digit;
  final bool active;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final borderColor = hasError
        ? AppColors.error
        : active
        ? AppColors.primary
        : digit.isNotEmpty
        ? AppColors.primary.withValues(alpha: 0.5)
        : AppColors.border;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      height: 58,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: digit.isEmpty
            ? AppColors.inputFill
            : AppColors.accent.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor, width: active ? 2 : 1.2),
      ),
      child: Text(
        digit,
        style: const TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }
}
