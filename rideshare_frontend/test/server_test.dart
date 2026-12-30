import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rideshare_frontend/core/config/api_config.dart';
import 'package:rideshare_frontend/features/auth/presentation/server_button.dart';

import 'fakes.dart';

void main() {
  test('server addresses are completed and checked', () {
    expect(ApiConfig.parseServer(' 192.168.1.5 '), 'http://192.168.1.5:8000');
    expect(
      ApiConfig.parseServer('192.168.1.5:9000'),
      'http://192.168.1.5:9000',
    );
    expect(ApiConfig.parseServer('https://a.pk/x/'), 'https://a.pk');
    for (final bad in ['', 'my laptop', 'ftp://a.pk', '???']) {
      expect(ApiConfig.parseServer(bad), isNull, reason: bad);
    }
  });

  testWidgets('a typed address is used at once', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ServerButton())),
    );
    await tester.tap(find.byType(ServerButton));
    await settle(tester);
    await tester.enterText(find.byType(TextField), '192.168.1.77');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(ApiConfig.apiUrl, 'http://192.168.1.77:8000/api/v1');
    expect(find.text('Server: http://192.168.1.77:8000'), findsOneWidget);
  });
}
