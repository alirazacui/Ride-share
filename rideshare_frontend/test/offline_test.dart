import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:rideshare_frontend/core/widgets/load_problem.dart';

void main() {
  testWidgets('the offline bar looks for the server and leaves by itself', (
    tester,
  ) async {
    final offline = ValueNotifier(false);
    var tries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: OfflineBar(
          offline: offline,
          onRetry: () async {
            if (++tries == 2) offline.value = false;
          },
          child: const Scaffold(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 20));
    expect(tries, 0);

    offline.value = true;
    await tester.pumpAndSettle();
    expect(find.textContaining('No connection'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('No connection'), findsNothing);
    await tester.pump(const Duration(seconds: 20));
    expect(tries, 2);
  });
}
