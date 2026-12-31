import 'dart:async';

import '../ui.dart';

import '../network/api_exception.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'error_banner.dart';
import 'skeleton.dart';

/// Shown in place of a list or page that could not be loaded. Without internet
/// that is the page's skeleton, which fills by itself when the internet is back.
class LoadProblem extends StatelessWidget {
  const LoadProblem(
    this.message, {
    super.key,
    required this.onRetry,
    this.cardHeight = 132,
  });

  final String message;
  final Future<void> Function() onRetry;
  final double cardHeight;

  @override
  Widget build(BuildContext context) => message == ApiException.offline
      ? Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RetryWhileOffline(onRetry: onRetry),
            SkeletonList(cardHeight: cardHeight, shrinkWrap: true),
          ],
        )
      : Padding(
          padding: const EdgeInsets.all(8),
          child: ErrorBanner(message, actionLabel: 'Retry', onAction: onRetry),
        );
}

/// Calls [onRetry] every few seconds for as long as it is on screen.
class RetryWhileOffline extends StatefulWidget {
  const RetryWhileOffline({super.key, required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  State<RetryWhileOffline> createState() => _RetryWhileOfflineState();
}

class _RetryWhileOfflineState extends State<RetryWhileOffline> {
  late final Timer _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (_busy) return;
      _busy = true;
      try {
        await widget.onRetry();
      } finally {
        _busy = false;
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Slides in above the whole app while the server cannot be reached.
class OfflineBar extends StatelessWidget {
  const OfflineBar({
    super.key,
    required this.offline,
    required this.onRetry,
    required this.child,
  });

  final ValueNotifier<bool> offline;

  /// Looks for the server again; pages without a list have nothing to reload.
  final Future<void> Function() onRetry;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: child),
      ValueListenableBuilder(
        valueListenable: offline,
        builder: (context, off, _) => AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: !off
              ? const SizedBox(width: double.infinity)
              : Material(
                  color: AppColors.primaryDeep,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          RetryWhileOffline(onRetry: onRetry),
                          const Icon(
                            Icons.wifi_off_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              'No connection. Trying again…',
                              style: AppText.labelLg.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    ],
  );
}
