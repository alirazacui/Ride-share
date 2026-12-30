import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/error_banner.dart';
import '../../bookings/data/booking.dart';

/// Driver: choose passengers (all are chosen at first) and write once.
/// [send] does the call. Returns how many got it, or null when closed.
Future<int?> showBroadcastSheet(
  BuildContext context, {
  required List<Booking> passengers,
  required Future<void> Function(List<int> bookingIds, String text) send,
}) => showModalBottomSheet<int>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: Colors.white,
  builder: (_) => _BroadcastSheet(passengers: passengers, send: send),
);

class _BroadcastSheet extends StatefulWidget {
  const _BroadcastSheet({required this.passengers, required this.send});

  final List<Booking> passengers;
  final Future<void> Function(List<int> bookingIds, String text) send;

  @override
  State<_BroadcastSheet> createState() => _BroadcastSheetState();
}

class _BroadcastSheetState extends State<_BroadcastSheet> {
  final _text = TextEditingController();
  late final _chosen = {for (final b in widget.passengers) b.id};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.send(_chosen.toList(), _text.text.trim());
      if (mounted) Navigator.pop(context, _chosen.length);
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
    final count = _chosen.length;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Message passengers', style: AppText.headlineSm),
            const SizedBox(height: 4),
            const Text(
              'Each passenger gets it in their own chat. They do not see each '
              'other or the answers.',
              style: AppText.bodyMd,
            ),
            const SizedBox(height: 8),
            for (final b in widget.passengers)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(b.other.fullName, style: AppText.labelLg),
                subtitle: Text(
                  b.pickup.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodySm,
                ),
                value: _chosen.contains(b.id),
                onChanged: _busy
                    ? null
                    : (on) => setState(
                        () => on! ? _chosen.add(b.id) : _chosen.remove(b.id),
                      ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final text in const [
                  'I am on my way',
                  'Leaving in 5 minutes',
                  'Running 10 minutes late',
                ])
                  ActionChip(
                    label: Text(text),
                    onPressed: _busy
                        ? null
                        : () => setState(() => _text.text = text),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _text,
              enabled: !_busy,
              minLines: 2,
              maxLines: 5,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Write a message',
                counterText: '',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              ErrorBanner(_error!),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy || count == 0 || _text.text.trim().isEmpty
                  ? null
                  : _send,
              child: Text(
                _busy
                    ? 'Sending…'
                    : count == 0
                    ? 'Choose a passenger'
                    : 'Send to $count passenger${count == 1 ? '' : 's'}',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
