import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../auth/auth_controller.dart';
import '../../auth/presentation/login_screen.dart';
import 'profile_status_banner.dart';

/// Basic profile page: who you are, verification status, log out.
class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});

  Future<void> _logout(BuildContext context) async {
    await context.read<AuthController>().logout();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: LoginScreen.routeName),
        builder: (_) => const LoginScreen(),
      ),
      (_) => false,
    );
  }

  static (String, Color) _statusLabel(String status) => switch (status) {
    'VERIFIED' => ('Verified', AppColors.secondary),
    'PENDING' => ('In review', AppColors.tertiary),
    'REJECTED' => ('Needs attention', AppColors.error),
    'NONE' => ('Not added', AppColors.outline),
    _ => ('Incomplete', AppColors.outline),
  };

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final user = auth.user;
    if (user == null) return const SizedBox.shrink();
    final photo = user.profilePhoto;

    Widget statusRow(IconData icon, String title, String status) {
      final (label, color) = _statusLabel(status);
      return ListTile(
        leading: Icon(icon, color: AppColors.primaryDeep),
        title: Text(title, style: AppText.labelLg),
        trailing: Text(label, style: AppText.labelSm.copyWith(color: color)),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: const Text('Profile', style: AppText.headlineSm),
        backgroundColor: AppColors.surface,
      ),
      body: RefreshIndicator(
        onRefresh: () => auth.refreshUser().catchError((_) {}),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 32,
                  backgroundColor: AppColors.primaryContainer,
                  foregroundImage: photo == null ? null : NetworkImage(photo),
                  child: Text(
                    user.firstName.isEmpty
                        ? '?'
                        : user.firstName[0].toUpperCase(),
                    style: AppText.headlineSm.copyWith(color: Colors.white),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(user.fullName, style: AppText.headlineSm),
                      Text(user.email, style: AppText.bodySm),
                      if (user.phone != null)
                        Text(user.phone!, style: AppText.bodySm),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const ProfileStatusBanner(),
            const SizedBox(height: 12),
            Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  statusRow(
                    Icons.badge_outlined,
                    'CNIC verification',
                    user.status,
                  ),
                  const Divider(height: 1),
                  statusRow(
                    Icons.directions_car_outlined,
                    'Driver (license)',
                    user.driverStatus,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (user.canEditProfile || user.canEditDriver)
              OutlinedButton.icon(
                onPressed: () => ProfileStatusBanner.openWizard(context),
                icon: const Icon(Icons.upload_file_outlined),
                label: Text(
                  user.canEditProfile
                      ? 'Complete your profile'
                      : 'Add driving license',
                ),
              ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () => _logout(context),
              style: TextButton.styleFrom(foregroundColor: AppColors.error),
              icon: const Icon(Icons.logout),
              label: const Text('Log out'),
            ),
          ],
        ),
      ),
    );
  }
}
