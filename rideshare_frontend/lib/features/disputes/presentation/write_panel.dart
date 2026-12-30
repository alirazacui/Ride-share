import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/photo_picker.dart';
import '../../../core/widgets/busy_button.dart';
import '../../../core/widgets/error_banner.dart';
import '../../profile/presentation/document_photo_card.dart';

/// Text, an optional picture and a send button: used to report, answer and
/// ask for a second look. What was written stays if sending fails.
class WritePanel extends StatefulWidget {
  const WritePanel({
    super.key,
    required this.label,
    required this.button,
    required this.onSend,
    this.hint,
  });

  final String label;
  final String? hint;
  final String button;
  final Future<void> Function(String text, PickedPhoto? photo) onSend;

  @override
  State<WritePanel> createState() => _WritePanelState();
}

class _WritePanelState extends State<WritePanel> {
  final _text = TextEditingController();
  PickedPhoto? _photo;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick(PhotoSource source) async {
    try {
      final photo = await context.read<PhotoPicker>().pick(source);
      if (photo != null && mounted) setState(() => _photo = photo);
    } on PhotoTooLargeException {
      setState(() => _error = 'That photo is too large. Please try another.');
    } catch (_) {
      setState(() => _error = 'Could not open the camera or gallery.');
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.length < 10) {
      setState(() => _error = 'Please write a little more, so we understand.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSend(text, _photo);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _text,
        enabled: !_busy,
        minLines: 4,
        maxLines: 8,
        maxLength: 2000,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hint,
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 8),
      const Text('Picture (optional)', style: AppText.labelLg),
      const SizedBox(height: 8),
      DocumentPhotoCard(
        label: 'a picture',
        icon: Icons.add_a_photo_outlined,
        aspectRatio: 2.2,
        enabled: !_busy,
        localPhoto: _photo,
        onPick: _pick,
      ),
      const SizedBox(height: 16),
      if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
      BusyButton(label: widget.button, busy: _busy, onPressed: _send),
      const SizedBox(height: 8),
      Text(
        'Only our team reads this.',
        textAlign: TextAlign.center,
        style: AppText.bodySm.copyWith(color: AppColors.onSurfaceVariant),
      ),
    ],
  );
}
