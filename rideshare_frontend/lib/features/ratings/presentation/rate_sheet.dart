import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/stars.dart';

/// Asks for 1 to 5 stars and an optional comment. [send] does the call; the
/// sheet stays open with the message when it fails. True once it is sent.
Future<bool> showRateSheet(
  BuildContext context, {
  required String name,
  required bool driver,
  required Future<void> Function(int score, String comment) send,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _RateSheet(name: name, driver: driver, send: send),
    ) ??
    false;

class _RateSheet extends StatefulWidget {
  const _RateSheet({
    required this.name,
    required this.driver,
    required this.send,
  });

  final String name;

  /// The person being rated is the driver.
  final bool driver;
  final Future<void> Function(int score, String comment) send;

  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  static const _words = ['Very bad', 'Bad', 'Okay', 'Good', 'Excellent'];

  final _comment = TextEditingController();
  int _score = 0;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.send(_score, _comment.text.trim());
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final first = widget.name.split(' ').first;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'How was your ride with $first?',
              textAlign: TextAlign.center,
              style: AppText.headlineLgMobile,
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i star${i == 1 ? '' : 's'}',
                    isSelected: i <= _score,
                    constraints: const BoxConstraints.tightFor(
                      width: 56,
                      height: 56,
                    ),
                    onPressed: _busy ? null : () => setState(() => _score = i),
                    icon: AnimatedScale(
                      scale: i <= _score ? 1.12 : 1,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : Duration(milliseconds: 140 + 40 * i),
                      curve: Curves.easeOutBack,
                      child: Icon(
                        i <= _score
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        size: 44,
                        color: i <= _score ? starColor : AppColors.outline,
                      ),
                    ),
                  ),
              ],
            ),
            Text(
              _score == 0 ? 'Tap a star' : _words[_score - 1],
              textAlign: TextAlign.center,
              style: AppText.labelLg,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _comment,
              enabled: !_busy,
              maxLength: 500,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Comment (optional)',
                hintText: widget.driver
                    ? 'Driving, timing, the car…'
                    : 'Was the passenger on time and polite?',
              ),
            ),
            Text(
              '$first sees the stars and comment without your name. '
              'Our team can see who wrote it.',
              style: AppText.bodySm,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              ErrorBanner(_error!),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy || _score == 0 ? null : _send,
              child: Text(_busy ? 'Sending…' : 'Send rating'),
            ),
          ],
        ),
      ),
    );
  }
}
