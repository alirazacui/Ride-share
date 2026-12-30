import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../profile/presentation/profile_tab.dart';
import '../rides/presentation/my_rides_tab.dart';
import '../rides/presentation/ride_gates.dart';
import 'explore_tab.dart';

/// Main screen after login: Explore (rides), Offer, My Rides, Profile.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  static const routeName = '/home';

  /// 0 Explore, 1 My Rides, 2 Profile. [context] must be inside this screen.
  static void showTab(BuildContext context, int tab) =>
      context.findAncestorStateOfType<_HomeScreenState>()?._show(tab);

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0; // 0 Explore, 1 My Rides, 2 Profile

  void _onNav(int item) {
    // Item 1 ("Offer") is an action, not a page.
    if (item == 1) {
      openOfferRide(context);
      return;
    }
    setState(() => _tab = item == 0 ? 0 : item - 1);
  }

  void _show(int tab) => setState(() => _tab = tab);

  int get _selectedItem => _tab == 0 ? 0 : _tab + 1;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          ExploreTab(onOpenProfile: () => setState(() => _tab = 2)),
          MyRidesTab(active: _tab == 1),
          const ProfileTab(),
        ],
      ),
      bottomNavigationBar: _BottomNav(selected: _selectedItem, onTap: _onNav),
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.selected, required this.onTap});

  final int selected;
  final ValueChanged<int> onTap;

  static const _items = [
    (Icons.travel_explore, 'Explore'),
    (Icons.add_circle_outline, 'Offer'),
    (Icons.commute_outlined, 'My Rides'),
    (Icons.verified_user_outlined, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.9),
            boxShadow: [
              BoxShadow(
                color: AppColors.primaryContainer.withValues(alpha: 0.06),
                blurRadius: 20,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 64,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (var i = 0; i < _items.length; i++)
                    _NavItem(
                      icon: _items[i].$1,
                      label: _items[i].$2,
                      selected: i == selected,
                      onTap: () => onTap(i),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primaryDeep : AppColors.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(
          width: 72,
          height: 52,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: EdgeInsets.symmetric(horizontal: selected ? 16 : 6),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.secondaryContainer
                      : AppColors.secondaryContainer.withValues(alpha: 0),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Icon(icon, size: 22, color: color),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: AppText.labelSm.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
