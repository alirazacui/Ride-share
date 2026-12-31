import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';

/// English or Urdu.
///
/// Texts are written in English in the code and on the server. They are looked
/// up in assets/i18n/ur.json only when they are shown, so notifications, error
/// messages and the answers of the assistant are in Urdu too.
abstract final class AppLanguage {
  static const english = Locale('en');
  static const urdu = Locale('ur');
  static const _key = 'language';
  static const _storage = FlutterSecureStorage();

  static final locale = ValueNotifier<Locale>(english);
  static bool get isUrdu => locale.value == urdu;

  static Translator? _translator;

  /// Sets the language chosen last time.
  static Future<void> load() async {
    try {
      if (await _storage.read(key: _key) == 'ur') await _use(urdu);
    } catch (_) {
      // Storage not readable: English.
    }
  }

  static Future<void> choose(Locale language) async {
    await _use(language);
    try {
      await _storage.write(key: _key, value: language.languageCode);
    } catch (_) {
      // Only not remembered.
    }
  }

  static Future<void> _use(Locale language) async {
    if (language == urdu && _translator == null) {
      final json = await rootBundle.loadString('assets/i18n/ur.json');
      _translator = Translator(
        (jsonDecode(json) as Map<String, dynamic>).cast<String, String>(),
      );
    }
    Intl.defaultLocale = language.languageCode;
    locale.value = language;
  }
}

/// [text] in the language of the app.
String tr(String text) =>
    AppLanguage.isUrdu ? AppLanguage._translator!.translate(text) : text;

String? trOrNull(String? text) => text == null ? null : tr(text);

/// Finds a sentence in the dictionary, also when it has names and numbers in
/// it: "{0} is here" matches "Hamza is here".
class Translator {
  Translator(Map<String, String> dictionary) {
    dictionary.forEach((english, urdu) {
      if (_slot.hasMatch(english)) {
        _templates.add(_Template(english, urdu));
      } else {
        _exact[english] = urdu;
      }
    });
    // The most exact template first.
    _templates.sort((a, b) => b.fixed - a.fixed);
  }

  static const _log = bool.fromEnvironment('LOG_MISSING_TEXTS');
  static final _slot = RegExp(r'\{\d\}');
  static final _line = RegExp(r'\n+');
  static final _sentence = RegExp(r'(?<=[.!?])(?<!Rs\.) +');
  static final _latin = RegExp('[A-Za-z]');
  static final _arabic = RegExp('[\u0600-\u06FF]');

  final _exact = <String, String>{};
  final _templates = <_Template>[];
  final _seen = <String, String>{};

  /// Texts without a translation, to find gaps while testing.
  final missing = <String>{};

  String translate(String text) {
    if (!_latin.hasMatch(text)) return text;
    final known = _seen[text];
    if (known != null) return known;
    final found = _find(text, 0);
    if (found == null && missing.add(text) && _log) {
      debugPrint('i18n missing: $text');
    }
    if (_seen.length > 1500) _seen.remove(_seen.keys.first);
    return _seen[text] = found ?? text;
  }

  String? _find(String text, int depth) {
    final plain = text.trim();
    if (plain.isEmpty || depth > 4) return null;
    final exact = _exact[plain];
    if (exact != null) return text.replaceFirst(plain, exact);
    // Sentence by sentence when all of them are known. Otherwise a name's place
    // in one sentence could swallow the next one.
    for (final between in [_line, _sentence]) {
      final gaps = between.allMatches(plain).toList();
      if (gaps.isEmpty) continue;
      final done = [for (final p in plain.split(between)) _find(p, depth + 1)];
      if (done.contains(null)) continue;
      final out = StringBuffer(done[0]!);
      for (final (i, gap) in gaps.indexed) {
        out.write('${gap[0]}${done[i + 1]}');
      }
      return text.replaceFirst(plain, '$out');
    }
    for (final t in _templates) {
      final values = t.match(plain);
      if (values == null) continue;
      return text.replaceFirst(
        plain,
        t.fill([for (final v in values) _find(v, depth + 1) ?? v]),
      );
    }
    // Several texts in one: translate the parts that are known.
    for (final (between, joined) in [
      (_line, null),
      (RegExp(r' [•·] '), null),
      (_sentence, null),
      (RegExp(' → '), ' ← '),
      (RegExp(', '), '، '),
    ]) {
      final gaps = between.allMatches(plain).toList();
      if (gaps.isEmpty) continue;
      final parts = plain.split(between);
      final done = [for (final p in parts) _find(p, depth + 1)];
      if (done.every((d) => d == null)) continue;
      final out = StringBuffer(done[0] ?? parts[0]);
      for (var i = 0; i < gaps.length; i++) {
        out.write(joined ?? gaps[i][0]);
        out.write(done[i + 1] ?? parts[i + 1]);
      }
      final result = '$out';
      if (_arabic.hasMatch(result)) return result;
    }
    return null;
  }
}

class _Template {
  _Template(String english, this.urdu) {
    final pieces = english.split(Translator._slot);
    fixed = pieces.fold(0, (n, p) => n + p.length);
    _anchor = pieces.reduce((a, b) => b.length > a.length ? b : a);
    _slots = [
      for (final m in Translator._slot.allMatches(english)) int.parse(m[0]![1]),
    ];
    _pattern = RegExp('^${pieces.map(RegExp.escape).join('(.+?)')}\$');
  }

  final String urdu;
  late final int fixed;
  late final String _anchor;
  late final List<int> _slots;
  late final RegExp _pattern;

  List<String>? match(String text) {
    if (text.length < fixed || !text.contains(_anchor)) return null;
    final m = _pattern.firstMatch(text);
    if (m == null) return null;
    final values = List.filled(_slots.length, '');
    for (var i = 0; i < _slots.length; i++) {
      values[_slots[i]] = m[i + 1]!;
    }
    return values;
  }

  String fill(List<String> values) =>
      urdu.replaceAllMapped(Translator._slot, (m) {
        final value = values[int.parse(m[0]![1])];
        // An English name keeps to itself, or it would pull numbers next to it
        // to its other side.
        return Translator._latin.hasMatch(value) && !value.contains('\u2069')
            ? '\u2068$value\u2069'
            : value;
      });
}
