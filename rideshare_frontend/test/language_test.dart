import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as m;
import 'package:rideshare_frontend/core/i18n/app_language.dart';
import 'package:rideshare_frontend/core/ui.dart';
import 'package:rideshare_frontend/core/widgets/language_switch.dart';

void main() {
  final words = (jsonDecode(
    File('assets/i18n/ur.json').readAsStringSync(),
  ) as Map<String, dynamic>).cast<String, String>();
  final t = Translator(words);

  test('exact texts, names, numbers and joined texts', () {
    expect(t.translate('Log in'), 'لاگ ان');
    expect(t.translate('Rs. 1,500'), '1,500 روپے');
    expect(t.translate('Hamza is here'), '\u2068Hamza\u2069 آ گئے');
    expect(t.translate('3 seats left'), '3 سیٹیں باقی');
    // A value inside a sentence is translated as well.
    expect(
      t.translate('Did you receive Rs. 240?'),
      'کیا آپ کو 240 روپے مل گئے؟',
    );
    expect(t.translate('Today, 8:00 AM'), 'آج، 8:00 AM');
    expect(
      t.translate('Hamza cancelled their booking. Reason: I am ill'),
      '\u2068Hamza\u2069 نے بکنگ منسوخ کر دی۔ وجہ: \u2068I am ill\u2069',
    );
  });

  test('answers with several sentences', () {
    expect(
      t.translate(
        'Tomorrow: 2 rides from Johar Town to Liberty. '
        'The cheapest one is first.',
      ),
      'کل: \u2068Johar Town\u2069 سے \u2068Liberty\u2069 تک 2 رائیڈز ہیں۔ '
      'سب سے سستی پہلے ہے۔',
    );
    expect(
      t.translate(
        '"Uni": no ride tomorrow.\nYou can start this ride today at 5 PM: X → Y.',
      ),
      isNot(contains('today')),
    );
  });

  test('unknown words, names and Urdu stay as they are', () {
    expect(t.translate('Kalma Chowk, Lahore'), 'Kalma Chowk, Lahore');
    expect(t.translate('Thokar → Liberty'), 'Thokar → Liberty');
    expect(t.translate('سلام'), 'سلام');
    expect(t.missing, contains('Kalma Chowk, Lahore'));
  });

  test('every placeholder is used', () {
    final slot = RegExp(r'\{\d\}');
    for (final e in words.entries) {
      expect(e.value.trim(), isNotEmpty, reason: e.key);
      final english = {for (final x in slot.allMatches(e.key)) x[0]};
      final urdu = {for (final x in slot.allMatches(e.value)) x[0]};
      expect(english.containsAll(urdu), isTrue, reason: e.key);
    }
  });

  testWidgets('switching changes texts, labels and the direction', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: AppLanguage.locale,
        builder: (_, locale, _) => MaterialApp(
          locale: locale,
          supportedLocales: const [AppLanguage.english, AppLanguage.urdu],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Builder(
            // Not const: rebuilt with the language.
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  const LanguageSwitch(),
                  Text('Log in ${Directionality.of(context).name}'),
                  // ignore: prefer_const_constructors
                  Text('Log in'),
                  const Text.asIs('Send'),
                  TextField(
                    // ignore: prefer_const_constructors
                    decoration: InputDecoration(labelText: 'Password'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Log in ltr'), findsOneWidget);
    await tester.runAsync(() => AppLanguage.choose(AppLanguage.urdu));
    await tester.pumpAndSettle();
    expect(find.text('Log in rtl'), findsOneWidget);
    expect(find.text('لاگ ان'), findsOneWidget);
    expect(find.text('پاس ورڈ'), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);
    final text = tester.widget<m.Text>(find.text('لاگ ان'));
    expect(text.style!.letterSpacing, 0);

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Log in'), findsOneWidget);
    expect(await const FlutterSecureStorage().read(key: 'language'), 'en');
  });
}
