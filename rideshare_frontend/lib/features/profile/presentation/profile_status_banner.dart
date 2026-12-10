import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/auth_controller.dart';
import '../../auth/data/app_user.dart';
import 'profile_wizard_screen.dart';

/// Shown at the top of Home. Tells the user what (if anything) they still need
/// to do — the app never forces the profile flow on them.
class ProfileStatusBanner extends StatelessWidget {
  const ProfileStatusBanner({super.key});

  static Future<void> openWizard(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: ProfileWizardScreen.routeName),
        builder: (_) => const ProfileWizardScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user;
    if (user == null) return const SizedBox.shrink();
    final content = _contentFor(user);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: content == null
          ? const SizedBox.shrink()
          : _BannerCard(
              key: ValueKey('${user.status}-${user.driverStatus}'),
              content: content,
              onAction: () => openWizard(context),
            ),
    );
  }

  _BannerContent? _contentFor(AppUser user) {
    switch (user.status) {
      case 'INCOMPLETE':
        return const _BannerContent(
          icon: Icons.assignment_ind_outlined,
          title: 'Complete your profile to book rides',
          message:
              'Add your gender, mobile number and CNIC pictures. '
              'It takes about 2 minutes.',
          action: 'Complete now',
          tone: _Tone.attention,
        );
      case 'REJECTED':
        return _BannerContent(
          icon: Icons.error_outline,
          title: 'Your documents need attention',
          message:
              user.rejectionReason ?? 'Please upload your documents again.',
          action: 'Fix now',
          tone: _Tone.error,
        );
      case 'PENDING':
        return _BannerContent(
          icon: Icons.hourglass_top_rounded,
          title: 'Documents under review',
          message:
              'You can book rides once an admin verifies your CNIC '
              '(usually within 24 hours). Pull down to refresh.',
          action: user.canEditDriver ? 'Add driving license' : null,
          tone: _Tone.info,
        );
    }
    // Profile verified — only the driver side may still need something.
    if (user.driverStatus == 'REJECTED') {
      return _BannerContent(
        icon: Icons.error_outline,
        title: 'Driving license rejected',
        message:
            user.driverRejectionReason ?? 'Please upload your license again.',
        action: 'Fix now',
        tone: _Tone.error,
      );
    }
    if (user.driverStatus == 'PENDING') {
      return const _BannerContent(
        icon: Icons.hourglass_top_rounded,
        title: 'Driving license under review',
        message:
            'You can already book rides. Offering rides unlocks once your '
            'license is verified.',
        tone: _Tone.info,
      );
    }
    return null;
  }
}

enum _Tone { attention, info, error }

class _BannerContent {
  const _BannerContent({
    required this.icon,
    required this.title,
    required this.message,
    required this.tone,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? action;
  final _Tone tone;
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({super.key, required this.content, required this.onAction});

  final _BannerContent content;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (content.tone) {
      _Tone.attention => (AppColors.primary, Colors.white),
      _Tone.info => (
        AppColors.accent.withValues(alpha: 0.22),
        AppColors.primary,
      ),
      _Tone.error => (AppColors.errorSurface, AppColors.error),
    };
    final onDark = content.tone == _Tone.attention;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(content.icon, color: onDark ? AppColors.accent : foreground),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      content.title,
                      style: TextStyle(
                        color: foreground,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      content.message,
                      style: TextStyle(
                        color: onDark
                            ? Colors.white.withValues(alpha: 0.85)
                            : AppColors.textPrimary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (content.action != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  foregroundColor: onDark ? AppColors.accent : foreground,
                ),
                child: Text(
                  content.action!,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            )
          else
            const SizedBox(height: 4),
        ],
      ),
    );
  }
}
