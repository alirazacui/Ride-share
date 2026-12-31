import 'package:material_ui/material_ui.dart' as m;

import 'app_language.dart';

/// The Text of the app: shows [data] in the chosen language.
class Text extends m.StatelessWidget {
  const Text(
    String this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.overflow,
    this.maxLines,
    this.softWrap,
    this.semanticsLabel,
  }) : textSpan = null,
       translate = true;

  /// What people wrote themselves (messages, reviews): never translated.
  const Text.asIs(
    String this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.overflow,
    this.maxLines,
    this.softWrap,
    this.semanticsLabel,
  }) : textSpan = null,
       translate = false;

  /// The parts of [textSpan] must be translated with [tr] already.
  const Text.rich(
    m.InlineSpan this.textSpan, {
    super.key,
    this.style,
    this.textAlign,
    this.overflow,
    this.maxLines,
    this.softWrap,
    this.semanticsLabel,
  }) : data = null,
       translate = false;

  final String? data;
  final m.InlineSpan? textSpan;
  final m.TextStyle? style;
  final m.TextAlign? textAlign;
  final m.TextOverflow? overflow;
  final int? maxLines;
  final bool? softWrap;
  final String? semanticsLabel;
  final bool translate;

  @override
  m.Widget build(m.BuildContext context) {
    m.Localizations.maybeLocaleOf(context); // built again when it changes
    // Space between the letters would tear Urdu words apart.
    final style = AppLanguage.isUrdu
        ? (this.style ?? const m.TextStyle()).copyWith(letterSpacing: 0)
        : this.style;
    if (textSpan != null) {
      return m.Text.rich(
        textSpan!,
        style: style,
        textAlign: textAlign,
        overflow: overflow,
        maxLines: maxLines,
        softWrap: softWrap,
        semanticsLabel: semanticsLabel,
      );
    }
    return m.Text(
      translate ? tr(data!) : data!,
      style: style,
      textAlign: textAlign,
      overflow: overflow,
      maxLines: maxLines,
      softWrap: softWrap,
      semanticsLabel: trOrNull(semanticsLabel),
    );
  }
}

/// Labels, hints and errors of text fields in the chosen language.
class InputDecoration extends m.InputDecoration {
  const InputDecoration({
    super.labelText,
    super.hintText,
    super.helperText,
    super.errorText,
    super.counterText,
    super.prefixText,
    super.suffixText,
    super.prefixIcon,
    super.suffixIcon,
    super.errorMaxLines,
    super.helperMaxLines,
    super.hintMaxLines,
    super.alignLabelWithHint,
    super.isDense,
    super.filled,
    super.fillColor,
    super.contentPadding,
    super.border,
    super.enabledBorder,
    super.focusedBorder,
    super.errorBorder,
    super.focusedErrorBorder,
    super.disabledBorder,
    super.labelStyle,
    super.hintStyle,
    super.floatingLabelBehavior,
    super.prefixIconConstraints,
    super.suffixIconConstraints,
  });

  @override
  String? get labelText => trOrNull(super.labelText);
  @override
  String? get hintText => trOrNull(super.hintText);
  @override
  String? get helperText => trOrNull(super.helperText);
  @override
  String? get errorText => trOrNull(super.errorText);
}
