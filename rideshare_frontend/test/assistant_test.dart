import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rideshare_frontend/core/network/api_client.dart';
import 'package:rideshare_frontend/core/network/api_exception.dart';
import 'package:rideshare_frontend/core/storage/token_storage.dart';
import 'package:rideshare_frontend/core/theme/app_theme.dart';
import 'package:rideshare_frontend/features/assistant/data/assistant_repository.dart';
import 'package:rideshare_frontend/features/assistant/presentation/assistant_screen.dart';
import 'package:rideshare_frontend/features/home/widgets/rides_for_you.dart';
import 'package:rideshare_frontend/features/rides/data/ride.dart';
import 'package:rideshare_frontend/features/rides/data/rides_repository.dart';

import 'fakes.dart';

class _Assistant extends AssistantRepository {
  _Assistant() : super(ApiClient(TokenStorage()));

  final calls = <String>[];
  bool offline = false;
  final team = <TeamMessage>[];

  @override
  Future<List<String>> suggestions() async => ['When is my next ride?'];

  @override
  Future<AssistantAnswer> ask(String text) async {
    if (offline) throw ApiException('No internet connection.');
    calls.add(text);
    return text.startsWith('When')
        ? const AssistantAnswer(
            id: 5,
            text: 'Your seat is confirmed',
            screen: 'rides',
            suggestions: [],
          )
        : const AssistantAnswer(
            id: 6,
            text: 'Did you mean one of these?',
            screen: 'team',
            suggestions: ['How do I cancel?'],
          );
  }

  @override
  Future<void> feedback(int id, {required bool helped}) async =>
      calls.add('$id:$helped');

  @override
  Future<List<TeamMessage>> teamMessages() async => [...team];

  @override
  Future<void> writeToTeam(String text) async => team.add(
    TeamMessage(
      id: team.length + 1,
      fromTeam: false,
      text: text,
      at: DateTime.now(),
    ),
  );
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<_Assistant> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final assistant = _Assistant();
    await tester.pumpWidget(
      Provider<AssistantRepository>.value(
        value: assistant,
        child: MaterialApp(theme: AppTheme.light, home: home),
      ),
    );
    await settle(tester);
    return assistant;
  }

  testWidgets('assistant: ask, say it helped, open a screen', (tester) async {
    String? opened;
    final assistant = await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => opened = await Navigator.push(
            context,
            MaterialPageRoute<String>(builder: (_) => const AssistantScreen()),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.text('When is my next ride?'));
    await settle(tester);
    expect(find.text('Your seat is confirmed'), findsOneWidget);
    await tester.tap(find.byTooltip('This helped'));
    await settle(tester);
    expect(assistant.calls, ['When is my next ride?', '5:true']);
    await tester.tap(find.text('Open My Rides'));
    await settle(tester);
    expect(opened, 'rides');
  });

  testWidgets('assistant: offline can be tried again, then our team', (
    tester,
  ) async {
    final assistant = await pump(tester, const AssistantScreen());
    assistant.offline = true;
    await tester.enterText(find.byType(TextField), 'blah');
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);
    expect(find.text('No internet connection.'), findsOneWidget);
    assistant.offline = false;
    await tester.tap(find.widgetWithText(ActionChip, 'blah'));
    await settle(tester);
    expect(find.text('How do I cancel?'), findsOneWidget);

    await tester.tap(find.text('Write to our team').last);
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Please change my name');
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);
    expect(find.textContaining('Please change my name'), findsOneWidget);
    expect(assistant.team, hasLength(1));
  });

  testWidgets('rides for you show their reasons and open', (tester) async {
    final rides = fixtureRides();
    final opened = <Ride>[];
    await pump(
      tester,
      Scaffold(
        body: RidesForYou(
          data: RidesForUser(
            personal: true,
            rides: [
              (ride: rides[0], reasons: ['On your usual way']),
              (ride: rides[1], reasons: []),
            ],
          ),
          onOpen: opened.add,
        ),
      ),
    );
    expect(find.text('Rides for you'), findsOneWidget);
    await tester.tap(find.text('On your usual way'));
    expect(opened.single.id, rides[0].id);
  });
}
