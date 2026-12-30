import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../data/notifications_repository.dart';

/// Slides in from the top when something happens while the app is open.
/// Tap to open it, swipe up to dismiss; it leaves by itself after 6 seconds.
class NotificationBanner extends StatefulWidget {
  const NotificationBanner({
    super.key,
    required this.notification,
    required this.onTap,
    required this.onGone,
  });

  final AppNotification notification;
  final VoidCallback onTap;
  final VoidCallback onGone;

  @override
  State<NotificationBanner> createState() => _NotificationBannerState();
}

class _NotificationBannerState extends State<NotificationBanner>
    with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..forward();
  late final Timer _timer = Timer(const Duration(seconds: 6), _leave);

  @override
  void initState() {
    super.initState();
    _timer; // start counting
  }

  @override
  void dispose() {
    _timer.cancel();
    _slide.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (!mounted) return;
    await _slide.reverse();
    widget.onGone();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.notification;
    return Align(
      alignment: Alignment.topCenter,
      child: SafeArea(
        child: SlideTransition(
          position: Tween(begin: const Offset(0, -1.4), end: Offset.zero)
              .animate(
                CurvedAnimation(parent: _slide, curve: Curves.easeOutCubic),
              ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Material(
              color: AppColors.primaryDeep,
              elevation: 6,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  widget.onTap();
                  widget.onGone();
                },
                child: GestureDetector(
                  onVerticalDragEnd: (d) {
                    if ((d.primaryVelocity ?? 0) < 0) _leave();
                  },
                  child: Semantics(
                    liveRegion: true,
                    child: Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxWidth: 480),
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            n.title,
                            style: AppText.labelLg.copyWith(
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            n.message,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.bodySm.copyWith(
                              color: Colors.white.withValues(alpha: 0.85),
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
      ),
    );
  }
}
