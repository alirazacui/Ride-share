import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';

/// A dialog with one text field. Owns its controller (disposed only after the
/// dialog is gone). Returns the entered text, or null if cancelled.
Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String? message,
  String initialText = '',
  String? label,
  String? hint,
  String? helper,
  String? prefixText,
  int? maxLength,
  bool numeric = false,
  bool destructive = false,
  bool allowEmpty = true,
  String? Function(String text)? validator,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextInputDialog(
      title: title,
      confirmLabel: confirmLabel,
      message: message,
      initialText: initialText,
      label: label,
      hint: hint,
      helper: helper,
      prefixText: prefixText,
      maxLength: maxLength,
      numeric: numeric,
      destructive: destructive,
      allowEmpty: allowEmpty,
      validator: validator,
    ),
  );
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.confirmLabel,
    required this.initialText,
    required this.numeric,
    required this.destructive,
    required this.allowEmpty,
    this.message,
    this.label,
    this.hint,
    this.helper,
    this.prefixText,
    this.maxLength,
    this.validator,
  });

  final String title;
  final String confirmLabel;
  final String? message;
  final String initialText;
  final String? label;
  final String? hint;
  final String? helper;
  final String? prefixText;
  final int? maxLength;
  final bool numeric;
  final bool destructive;
  final bool allowEmpty;
  final String? Function(String text)? validator;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final _controller = TextEditingController(text: widget.initialText);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    final error = (!widget.allowEmpty && text.isEmpty)
        ? 'Please enter a value'
        : widget.validator?.call(text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.message != null) ...[
            Text(widget.message!, style: AppText.bodySm),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: widget.maxLength,
            keyboardType: widget.numeric
                ? TextInputType.number
                : TextInputType.text,
            textCapitalization: widget.numeric
                ? TextCapitalization.none
                : TextCapitalization.sentences,
            inputFormatters: widget.numeric
                ? [FilteringTextInputFormatter.digitsOnly]
                : null,
            decoration: InputDecoration(
              labelText: widget.label,
              hintText: widget.hint,
              helperText: widget.helper,
              prefixText: widget.prefixText,
              errorText: _error,
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: widget.destructive
              ? FilledButton.styleFrom(backgroundColor: AppColors.error)
              : null,
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
