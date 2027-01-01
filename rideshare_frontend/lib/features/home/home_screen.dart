import '../../core/ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/robot_face.dart';
import '../assistant/presentation/assistant_screen.dart';
import '../profile/presentation/profile_tab.dart';
import '../rides/presentation/my_rides_tab.dart';
import '../rides/presentation/ride_gates.dart';
import 'explore_tab.dart';

/// Main screen after login: Explore (rides), Offer, the assistant, My Rides, Profile.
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

  void _onNav(_Item item) {
    if (item == _Item.offer) {
      openOfferRide(context);
    } else {
      setState(() => _tab = _pages.indexOf(item));
    }
  }

  static const _pages = [_Item.explore, _Item.myRides, _Item.profile];

  void _show(int tab) => setState(() => _tab = tab);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          _TabPage(
            active: _tab == 0,
            child: ExploreTab(onOpenProfile: () => setState(() => _tab = 2)),
          ),
          _TabPage(
            active: _tab == 1,
            child: MyRidesTab(active: _tab == 1),
          ),
          _TabPage(active: _tab == 2, child: const ProfileTab()),
        ],
      ),
      bottomNavigationBar: _BottomNav(selected: _pages[_tab], onTap: _onNav),
    );
  }
}

/// "Offer" and the assistant are actions; the others are pages.
enum _Item {
  explore(Icons.travel_explore, 'Explore'),
  offer(Icons.add_rounded, 'Offer'),
  assistant(Icons.smart_toy_rounded, 'Assistant'),
  myRides(Icons.commute_rounded, 'My Rides'),
  profile(Icons.person_rounded, 'Profile');

  const _Item(this.icon, this.label);

  final IconData icon;
  final String label;
}

/// Floating bar. The mint pill glides to the chosen tab, and the robot in the
/// middle looks over the edge.
class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.selected, required this.onTap});

  final _Item selected;
  final ValueChanged<_Item> onTap;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return SafeArea(
      top: false,
      child: Container(
        height: 68,
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: AppColors.brandGradient,
          ),
          borderRadius: BorderRadius.circular(26),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40055842),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedAlign(
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 380),
              curve: Curves.easeOutBack,
              alignment: AlignmentDirectional(
                -1 + 2 * selected.index / (_Item.values.length - 1),
                0,
              ),
              child: FractionallySizedBox(
                widthFactor: 1 / _Item.values.length,
                child: Container(
                  height: 54,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final item in _Item.values)
                  Expanded(
                    child: item == _Item.assistant
                        ? _RobotItem(greeting: selected.index)
                        : _NavItem(
                            icon: item.icon,
                            label: item.label,
                            selected: item == selected,
                            action: item == _Item.offer,
                            onTap: () => onTap(item),
                          ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the chatbot. The robot says hello whenever another tab is opened.
class _RobotItem extends StatelessWidget {
  const _RobotItem({required this.greeting});

  final int greeting;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      // This context is inside HomeScreen, which openAssistant needs.
      onTap: () => openAssistant(context),
      child: SizedBox(
        height: 68,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Positioned(
              top: -16,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x40004337),
                      blurRadius: 12,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: RobotFace(size: 52, greeting: greeting),
              ),
            ),
            Positioned(
              bottom: 12,
              child: Text(
                _Item.assistant.label,
                maxLines: 1,
                style: AppText.labelSm.copyWith(
                  color: AppColors.onBrandSoft,
                  letterSpacing: 0,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.action,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primaryDeep : AppColors.onBrandSoft;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: SizedBox(
            height: 68,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedScale(
                  scale: selected ? 1.12 : 1,
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  child: action
                      ? Container(
                          width: 40,
                          height: 26,
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Icon(
                            icon,
                            size: 22,
                            color: AppColors.primaryDeep,
                          ),
                        )
                      : Icon(icon, size: 24, color: color),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  style: AppText.labelSm.copyWith(
                    color: color,
                    letterSpacing: 0,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A tab rises softly when it is opened. It stays alive in the background.
class _TabPage extends StatefulWidget {
  const _TabPage({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_TabPage> createState() => _TabPageState();
}

class _TabPageState extends State<_TabPage>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );
  late final _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  @override
  void didUpdateWidget(_TabPage old) {
    super.didUpdateWidget(old);
    if (widget.active &&
        !old.active &&
        !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve,
    child: SlideTransition(
      position: Tween(
        begin: const Offset(0, .04),
        end: Offset.zero,
      ).animate(_curve),
      child: widget.child,
    ),
  );
}
