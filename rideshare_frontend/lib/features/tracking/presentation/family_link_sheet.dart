import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/error_banner.dart';
import '../data/live_repository.dart';

/// "Share with family": a link that opens in any browser and shows this ride.
Future<void> showFamilyLink(
  BuildContext context,
  LiveRepository repository,
  int tripId,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _FamilyLinkSheet(repository, tripId),
);

class _FamilyLinkSheet extends StatefulWidget {
  const _FamilyLinkSheet(this.repository, this.tripId);

  final LiveRepository repository;
  final int tripId;

  @override
  State<_FamilyLinkSheet> createState() => _FamilyLinkSheetState();
}

class _FamilyLinkSheetState extends State<_FamilyLinkSheet> {
  String? _url;
  String? _error;
  bool _busy = true;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _run(() => widget.repository.familyLink(widget.tripId));
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _copied = false;
    });
    try {
      final url = await action();
      if (mounted) setState(() => _url = url);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _url!));
    if (mounted) setState(() => _copied = true);
  }

  Future<void> _whatsApp() async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.https('wa.me', '/', {'text': 'Follow my ride live: $_url'}),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // No browser or WhatsApp: the link can still be copied.
    }
    if (!opened && mounted) await _copy();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Share with family', style: AppText.headlineSm),
          const SizedBox(height: 6),
          const Text(
            'They see the car on a map, the driver, the number plate and the '
            'arrival time. It opens in the browser, without the app, and ends '
            'when you arrive.',
            style: AppText.bodyMd,
          ),
          const SizedBox(height: 16),
          if (_error != null) ...[
            ErrorBanner(_error!),
            const SizedBox(height: 12),
          ],
          if (_url == null)
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(
                      () => widget.repository.createFamilyLink(widget.tripId),
                    ),
              child: const Text('Create link'),
            )
          else ...[
            FilledButton.icon(
              onPressed: _busy ? null : _whatsApp,
              icon: const Icon(Icons.send_rounded),
              label: const Text('Send on WhatsApp'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _copy,
              icon: Icon(_copied ? Icons.check : Icons.copy_rounded),
              label: Text(_copied ? 'Copied' : 'Copy link'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      await widget.repository.stopFamilyLink(widget.tripId);
                      return null;
                    }),
              style: TextButton.styleFrom(foregroundColor: AppColors.error),
              child: const Text('Stop this link'),
            ),
          ],
        ],
      ),
    ),
  );
}
