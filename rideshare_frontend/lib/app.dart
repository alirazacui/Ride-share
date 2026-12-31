import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'core/ui.dart';

import 'package:provider/provider.dart';

import 'core/network/api_client.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/brand_backdrop.dart';
import 'core/widgets/load_problem.dart';
import 'features/chat/presentation/chat_screen.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/presentation/login_screen.dart';
import 'features/home/home_screen.dart';
import 'features/notifications/data/notifications_repository.dart';
import 'features/notifications/notifications_controller.dart';
import 'features/notifications/open_notification.dart';
import 'features/notifications/presentation/notification_banner.dart';
import 'features/tracking/live_tracker.dart';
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
  late final StreamSubscription<AppNotification> _arrivals;
  OverlayEntry? _banner;

  @override
  void initState() {
    super.initState();
    _auth.addListener(_onAuthChanged);
    AppLanguage.locale.addListener(_onLanguage);
    _arrivals = context.read<NotificationsController>().arrivals.listen(
      _showBanner,
    );
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    AppLanguage.locale.removeListener(_onLanguage);
    _arrivals.cancel();
    super.dispose();
  }

  /// Every text on the open screens is written again.
  void _onLanguage() {
    void again(Element element) {
      element.markNeedsBuild();
      element.visitChildren(again);
    }

    (context as Element).visitChildren(again);
  }

  void _showBanner(AppNotification notification) {
    final overlay = _navigatorKey.currentState?.overlay;
    if (!_splashDone || overlay == null) return;
    if (notification.type == 'CHAT' &&
        notification.bookingId == ChatScreen.openBookingId) {
      return; // already reading it
    }
    _hideBanner();
    final entry = _banner = OverlayEntry(
      builder: (_) => NotificationBanner(
        notification: notification,
        onTap: () => _openNotification(notification),
        onGone: _hideBanner,
      ),
    );
    overlay.insert(entry);
  }

  void _hideBanner() {
    _banner?.remove();
    _banner = null;
  }

  void _openNotification(AppNotification notification) {
    final controller = context.read<NotificationsController>();
    controller.repository
        .markRead(notification.id)
        .then((_) => controller.refresh())
        .ignore();
    final route = routeForNotification(notification);
    if (route != null) _navigatorKey.currentState?.push(route);
  }

  /// If the session expires while using the app, go back to the login screen.
  void _onAuthChanged() {
    // Poll the notification count only while someone is logged in.
    final notifications = context.read<NotificationsController>();
    if (_auth.isLoggedIn) {
      notifications.start();
    } else {
      notifications.stop();
      context.read<LiveTracker>().stop();
      _hideBanner();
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
        pageBuilder: (_, _, _) => BrandBackdrop(child: page),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
      );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: AppLanguage.locale,
    builder: (context, locale, _) => MaterialApp(
      title: 'Ride Share',
      locale: locale,
      supportedLocales: const [AppLanguage.english, AppLanguage.urdu],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: AppTheme.light,
      scrollBehavior: const _DragToScroll(),
      builder: (context, child) {
        final api = context.read<ApiClient?>();
        return api == null
            ? child!
            : OfflineBar(
                offline: api.offline,
                onRetry: api.checkConnection,
                child: child!,
              );
      },
      home: SplashScreen(onFinished: _afterSplash),
    ),
  );
}

/// In a browser Flutter scrolls only with the wheel. Dragging with the mouse
/// is allowed too, so pull down to refresh works there as on a phone.
class _DragToScroll extends MaterialScrollBehavior {
  const _DragToScroll();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
  };
}
