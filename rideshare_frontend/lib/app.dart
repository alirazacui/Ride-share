import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/presentation/login_screen.dart';
import 'features/home/home_screen.dart';
import 'features/notifications/notifications_controller.dart';
import 'features/splash/splash_screen.dart';

class RideShareApp extends StatefulWidget {
  const RideShareApp({super.key});

  @override
  State<RideShareApp> createState() => _RideShareAppState();
}

class _RideShareAppState extends State<RideShareApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final AuthController _auth = context.read<AuthController>();
  late final Future<void> _sessionRestored = _auth.restoreSession();
  bool _splashDone = false;

  @override
  void initState() {
    super.initState();
    _auth.addListener(_onAuthChanged);
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    super.dispose();
  }

  /// If the session expires while using the app, go back to the login screen.
  void _onAuthChanged() {
    // Poll the notification count only while someone is logged in.
    final notifications = context.read<NotificationsController>();
    if (_auth.isLoggedIn) {
      notifications.start();
    } else {
      notifications.stop();
    }
    if (_splashDone && _auth.status == AuthStatus.unauthenticated) {
      final navigator = _navigatorKey.currentState;
      var onLogin = false;
      navigator?.popUntil((route) {
        onLogin = route.settings.name == LoginScreen.routeName;
        return true;
      });
      if (!onLogin) {
        navigator?.pushAndRemoveUntil(
          _fadeRoute(const LoginScreen(), LoginScreen.routeName),
          (_) => false,
        );
      }
    }
  }

  Future<void> _afterSplash() async {
    await _sessionRestored; // usually finished long before the animation
    _splashDone = true;
    final next = _auth.isLoggedIn
        ? _fadeRoute(const HomeScreen(), HomeScreen.routeName)
        : _fadeRoute(const LoginScreen(), LoginScreen.routeName);
    _navigatorKey.currentState?.pushReplacement(next);
  }

  static PageRoute<void> _fadeRoute(Widget page, String name) =>
      PageRouteBuilder<void>(
        settings: RouteSettings(name: name),
        transitionDuration: const Duration(milliseconds: 700),
        pageBuilder: (_, _, _) => page,
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ride Share',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: AppTheme.light,
      home: SplashScreen(onFinished: _afterSplash),
    );
  }
}
