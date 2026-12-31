import '../../../core/ui.dart';

import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/open_screen.dart';
import '../../../core/widgets/appear_in.dart';
import '../../../core/widgets/route_drive.dart';
import '../../../core/widgets/language_switch.dart';
import '../../../core/widgets/section_card.dart';
import '../../../core/widgets/stars.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../core/network/api_exception.dart';
import '../../assistant/presentation/assistant_screen.dart';
import '../../assistant/presentation/support_screen.dart';
import '../data/profile_repository.dart';
import '../../auth/auth_controller.dart';
import '../../../core/widgets/skeleton.dart';
import '../../auth/data/app_user.dart';
import '../../auth/presentation/change_password_screen.dart';
import '../../auth/presentation/login_screen.dart';
import '../../disputes/presentation/disputes_screen.dart';
import '../../payments/presentation/money_screen.dart';
import '../../payments/presentation/payment_details_screen.dart';
import '../../ratings/presentation/reviews_screen.dart';
import '../../rides/presentation/mine/analytics_screen.dart';
import '../../safety/data/safety_repository.dart';
import '../../saved/presentation/safe_places_screen.dart';
import '../../saved/presentation/saved_routes_screen.dart';
import '../../safety/presentation/emergency_contact_screen.dart';
import '../../vehicles/presentation/my_vehicles_screen.dart';
import 'edit_profile_screen.dart';
import 'profile_status_banner.dart';

/// Who you are, your money, your vehicles, safety and account settings.
class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});

  Future<void> _logout(BuildContext context) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You need your password to come back.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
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

  Future<void> _setSuggestions(BuildContext context, bool on) async {
    final auth = context.read<AuthController>();
    try {
      auth.updateUser(
        await context.read<ProfileRepository>().setPersonalRecommendations(on),
      );
    } on ApiException catch (e) {
      if (context.mounted) showNote(context, e.message);
    }
  }

  static Widget _status(String status) {
    final (label, color) = switch (status) {
      'VERIFIED' => ('Verified', AppColors.secondary),
      'PENDING' => ('In review', AppColors.tertiary),
      'REJECTED' => ('Needs attention', AppColors.error),
      'NONE' => ('Not added', AppColors.outline),
      _ => ('Incomplete', AppColors.outline),
    };
    return StatusPill(label: label, color: color);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final user = auth.user;
    if (user == null) return const SafeArea(child: SkeletonList());

    Widget rating(String title, double value, int count, bool asDriver) =>
        LinkRow(
          icon: Icons.star_outline_rounded,
          tint: AppColors.amberTint,
          color: AppColors.tertiary,
          title: title,
          subtitle: RatingSummary(rating: value, count: count),
          onTap: count == 0
              ? null
              : () => ReviewsScreen(
                  userId: user.id,
                  title: title,
                  asDriver: asDriver,
                  rating: value,
                  count: count,
                ).open(context),
        );

    final sections = [
      const ProfileStatusBanner(),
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
      Row(
        children: [
          Expanded(
            child: _MoneyTile(
              icon: Icons.savings_outlined,
              title: 'My earnings',
              text: 'Paid to you',
              dark: true,
              onTap: () => const MoneyScreen(asDriver: true).open(context),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _MoneyTile(
              icon: Icons.payments_outlined,
              title: 'My spending',
              text: 'Paid by you',
              onTap: () => const MoneyScreen(asDriver: false).open(context),
            ),
          ),
        ],
      ),
      SectionCard(
        title: 'My travels',
        children: [
          LinkRow(
            icon: Icons.add_road_rounded,
            title: 'My routes',
            subtitle: const Text('Hear about new rides on your way'),
            onTap: () => const SavedRoutesScreen().open(context),
          ),
          LinkRow(
            icon: Icons.family_restroom_rounded,
            tint: AppColors.amberTint,
            color: AppColors.tertiary,
            title: 'Safe places',
            subtitle: const Text('Your family knows you arrived'),
            onTap: () => const SafePlacesScreen().open(context),
          ),
        ],
      ),
      SectionCard(
        title: 'Driving',
        children: [
          if (user.canOfferRides)
            LinkRow(
              icon: Icons.insights_rounded,
              title: 'Driving statistics',
              subtitle: const Text('Rides, passengers and route history'),
              onTap: () => const AnalyticsScreen().open(context),
            ),
          LinkRow(
            icon: Icons.directions_car_outlined,
            title: 'My vehicles',
            subtitle: const Text('Add, edit or delete'),
            onTap: () => openScreen<void>(
              context,
              MyVehiclesScreen.routeName,
              const MyVehiclesScreen(),
            ),
          ),
          LinkRow(
            icon: Icons.qr_code_2,
            title: 'Payment details',
            subtitle: Text(
              user.payTo == null
                  ? 'Add a bank or wallet to be paid without cash'
                  : 'Your bank or wallet and QR code',
            ),
            onTap: () => const PaymentDetailsScreen().open(context),
          ),
          if (user.canOfferRides || user.driverRatingCount > 0)
            rating(
              'My rating as driver',
              user.driverRating,
              user.driverRatingCount,
              true,
            ),
        ],
      ),
      SectionCard(
        title: 'Safety',
        children: [
          LinkRow(
            icon: Icons.contact_emergency_outlined,
            tint: AppColors.errorContainer,
            color: AppColors.onErrorContainer,
            title: 'Emergency contact',
            subtitle: const Text('Who we alert when you press SOS'),
            onTap: () => openScreen<EmergencyContact>(
              context,
              EmergencyContactScreen.routeName,
              const EmergencyContactScreen(),
            ),
          ),
          LinkRow(
            icon: Icons.gavel_rounded,
            title: 'My reports',
            subtitle: const Text('Problems you told us about'),
            onTap: () => openScreen<void>(
              context,
              DisputesScreen.routeName,
              const DisputesScreen(),
            ),
          ),
          LinkRow(
            icon: Icons.person_off_outlined,
            title: 'Blocked people',
            onTap: () => openScreen<void>(
              context,
              BlockedPeopleScreen.routeName,
              const BlockedPeopleScreen(),
            ),
          ),
        ],
      ),
      SectionCard(
        title: 'Help',
        children: [
          LinkRow(
            icon: Icons.forum_outlined,
            title: 'Ask RideShare',
            subtitle: const Text('Questions in English or Urdu'),
            onTap: () => openAssistant(context),
          ),
          LinkRow(
            icon: Icons.support_agent,
            title: 'Write to our team',
            onTap: () => openScreen<void>(
              context,
              SupportScreen.routeName,
              const SupportScreen(),
            ),
          ),
        ],
      ),
      SectionCard(
        title: 'Account',
        children: [
          const LinkRow(
            icon: Icons.translate_rounded,
            title: 'Language',
            trailing: LanguageSwitch(),
          ),
          LinkRow(
            icon: Icons.badge_outlined,
            title: 'CNIC check',
            trailing: _status(user.status),
          ),
          LinkRow(
            icon: Icons.credit_card,
            title: 'Driving license',
            trailing: _status(user.driverStatus),
          ),
          rating(
            'My rating as passenger',
            user.passengerRating,
            user.passengerRatingCount,
            false,
          ),
          LinkRow(
            icon: Icons.recommend_outlined,
            title: 'Personal ride suggestions',
            subtitle: const Text('Uses your past rides and searches'),
            trailing: Switch(
              value: user.personalRecommendations,
              onChanged: (on) => _setSuggestions(context, on),
            ),
          ),
          LinkRow(
            icon: Icons.lock_outline,
            title: 'Change password',
            onTap: () => openScreen<void>(
              context,
              ChangePasswordScreen.routeName,
              const ChangePasswordScreen(),
            ),
          ),
          LinkRow(
            icon: Icons.logout_rounded,
            title: 'Log out',
            color: AppColors.error,
            tint: AppColors.errorSurface,
            trailing: const SizedBox.shrink(),
            onTap: () => _logout(context),
          ),
        ],
      ),
    ];

    return Scaffold(
      body: RefreshIndicator(
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: () => auth.refreshUser().catchError((_) {}),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _Header(user: user),
            for (final (i, section) in sections.indexed)
              AppearIn(
                index: i,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: section,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Green top of the page: photo with a ring that fills up with the profile,
/// name, and the little car on its way.
class _Header extends StatelessWidget {
  const _Header({required this.user});

  final AppUser user;

  /// Gender, phone, both CNIC sides, then the check by our team.
  double get _progress => user.status == 'VERIFIED'
      ? 1
      : user.status == 'PENDING'
      ? .85
      : ((5 - user.missingProfileFields.length) / 6).clamp(.05, .8);

  @override
  Widget build(BuildContext context) {
    final photo = user.profilePhoto;
    final still = MediaQuery.disableAnimationsOf(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.paddingOf(context).top + 20,
        12,
        10,
      ),
      child: Column(
        children: [
          Row(
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: _progress),
                duration: still
                    ? Duration.zero
                    : const Duration(milliseconds: 1200),
                curve: Curves.easeOutCubic,
                builder: (_, value, child) => Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.square(
                      dimension: 84,
                      child: CircularProgressIndicator(
                        value: value,
                        strokeWidth: 4,
                        strokeCap: StrokeCap.round,
                        color: AppColors.accent,
                        backgroundColor: AppColors.primaryDeep,
                        semanticsLabel: tr('Profile complete'),
                        semanticsValue: '${(_progress * 100).round()}%',
                      ),
                    ),
                    child!,
                  ],
                ),
                child: CircleAvatar(
                  radius: 34,
                  backgroundColor: AppColors.primaryDeep,
                  foregroundImage: photo == null ? null : NetworkImage(photo),
                  child: Text(
                    user.firstName.isEmpty
                        ? '?'
                        : user.firstName[0].toUpperCase(),
                    style: AppText.headlineLgMobile.copyWith(
                      color: AppColors.accent,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            user.fullName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.headlineLgMobile.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ),
                        if (user.status == 'VERIFIED') ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.verified,
                            color: AppColors.accent,
                            size: 22,
                            semanticLabel: tr('Verified'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [user.email, ?user.phone].join('\n'),
                      style: AppText.bodySm.copyWith(color: Colors.white),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Edit profile'),
                onPressed: () => openScreen<void>(
                  context,
                  EditProfileScreen.routeName,
                  const EditProfileScreen(),
                ),
                icon: const Icon(Icons.edit_outlined, color: Colors.white),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 4, right: 8),
            child: RouteDrive(height: 58, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _MoneyTile extends StatelessWidget {
  const _MoneyTile({
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
    this.dark = false,
  });

  final IconData icon;
  final String title;
  final String text;
  final VoidCallback onTap;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final ink = dark ? Colors.white : AppColors.primaryDeep;
    return Material(
      color: dark ? AppColors.primaryDeep : AppColors.accent,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: dark ? AppColors.accent : ink, size: 28),
              const SizedBox(height: 18),
              Text(title, style: AppText.labelLg.copyWith(color: ink)),
              Text(text, style: AppText.bodySm.copyWith(color: ink)),
            ],
          ),
        ),
      ),
    );
  }
}
