import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/core/theme.dart';
import 'package:myhwu/data/timetable.dart';
import 'package:myhwu/features/materials.dart';
import 'package:myhwu/features/profile.dart';
import 'package:myhwu/features/schedule.dart';
import 'package:myhwu/features/study.dart';
import 'package:myhwu/services/ai.dart';
import 'package:myhwu/services/canvas_api.dart';
import 'package:myhwu/services/study.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A small phone with large text: where layout mistakes show up first.
void smallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(320 * 3, 568 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Widget app(AppState state, Widget home) => AppScope(
  state: state,
  child: MaterialApp(
    theme: buildTheme(Brightness.light),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
      child: child!,
    ),
    home: home,
  ),
);

final canvas = CanvasApi(
  cookies: () async => 'x',
  client: MockClient((r) async {
    if (r.url.path.endsWith('/modules')) {
      return http.Response(
        jsonEncode([
          {
            'id': 1,
            'name': 'Week 1: Introduction to a course with a very long module name',
            'items': [
              {'id': 10, 'title': 'Lecture 1 slides with a long title.pptx', 'type': 'File', 'content_id': 99},
              {'id': 11, 'title': 'Reading list', 'type': 'Page', 'page_url': 'reading'},
              {'id': 12, 'title': 'Lab sheets', 'type': 'SubHeader'},
            ],
          },
        ]),
        200,
      );
    }
    if (r.url.path.endsWith('/files')) {
      return http.Response('{"errors":[{"message":"user not authorized to perform that action"}]}', 401);
    }
    return http.Response('[]', 200);
  }),
);

Future<AppState> makeState([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final s = AppState(await SharedPreferences.getInstance(), canvas: canvas);
  s.courses = const [CanvasCourse(id: 'c1', name: 'Data Structures and Algorithms', code: 'F28DA')];
  return s;
}

class FakeAi extends AiClient {
  FakeAi() : super('k');

  final List<int> turnsSeen = [];

  @override
  Future<List<String>> models() async => ['fake-model'];

  @override
  Future<String> reply({
    required String model,
    required String system,
    required List<ChatTurn> turns,
    required List<StudyDoc> docs,
  }) async {
    turnsSeen.add(turns.length);
    return turns.length == 1 ? 'Topics: trees, graphs. Where shall we start?' : 'Good answer!';
  }
}

void main() {
  testWidgets('study helper: pick an AI, add an exam, choose materials', (tester) async {
    smallPhone(tester);
    final state = await makeState();
    await tester.pumpWidget(app(state, const StudyHelperScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // All four AIs are there; HW Copilot can't use a key.
    // The AI choice now comes after the exam and materials.
    await tester.scrollUntilVisible(find.text('Claude').hitTestable(), 100);
    for (final p in ['Claude', 'ChatGPT', 'Gemini', 'HW Copilot']) {
      await tester.ensureVisible(find.text(p));
      await tester.pumpAndSettle();
      expect(find.text(p).hitTestable(), findsOneWidget);
    }
    await tester.tap(find.text('HW Copilot'));
    await tester.pumpAndSettle();
    expect(state.aiProvider, AiProvider.copilot);
    await tester.scrollUntilVisible(find.text('My API key').hitTestable(), 100);
    await tester.tap(find.text('My API key'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(state.aiUseKey, isFalse);

    await tester.scrollUntilVisible(find.text('ChatGPT').hitTestable(), -100);
    await tester.tap(find.text('ChatGPT'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('My API key').hitTestable(), 100);
    await tester.tap(find.text('My API key'));
    await tester.pumpAndSettle();
    expect(state.aiUseKey, isTrue);
    expect(find.text('Add your OpenAI API key'), findsOneWidget);

    // Add an exam (above the AI choice now, so scroll back up).
    await tester.scrollUntilVisible(find.text('Another exam').hitTestable(), -100);
    await tester.tap(find.text('Another exam'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'F28DA final');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('F28DA final'), findsOneWidget);

    // Pick materials.
    await tester.scrollUntilVisible(find.text('Choose materials').hitTestable(), 100);
    await tester.tap(find.text('Choose materials'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Lab sheets'), findsNothing); // headings aren't materials
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(find.text('2 chosen'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Reading list').hitTestable(), 100);

    await tester.scrollUntilVisible(find.text('Study with ChatGPT').hitTestable(), 100);
    final start = tester.widget<FilledButton>(
      find.ancestor(of: find.text('Study with ChatGPT'), matching: find.byWidgetPredicate((w) => w is FilledButton)),
    );
    expect(start.onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('in-app chat sends the materials prompt first, then follow-ups', (tester) async {
    smallPhone(tester);
    final state = await makeState();
    final ai = FakeAi();
    await tester.pumpWidget(
      app(
        state,
        StudyChatScreen(
          provider: AiProvider.gemini,
          apiKey: 'k',
          target: const StudyTarget(title: 'F28DA final'),
          docs: [StudyDoc.text('w1.pptx', 'Trees')],
          firstMessage: 'Help me study',
          client: ai,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Topics: trees, graphs. Where shall we start?'), findsOneWidget);
    expect(find.text('Help me study'), findsNothing); // the opening prompt isn't shown as a bubble
    expect(find.textContaining('fake-model'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Trees please');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Trees please'), findsOneWidget);
    expect(find.text('Good answer!'), findsOneWidget);
    expect(ai.turnsSeen, [1, 3]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings show the new switches on a small phone', (tester) async {
    smallPhone(tester);
    final state = await makeState();
    await tester.pumpWidget(app(state, const ProfileScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Add timetable to my calendar').hitTestable(), 100);
    await tester.scrollUntilVisible(find.text('New mark alerts').hitTestable(), 100);
    // The study helper lives in More now, not in settings.
    expect(find.text('Study helper'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('modules and files screen, with a hidden Files area', (tester) async {
    smallPhone(tester);
    final state = await makeState();
    await tester.pumpWidget(app(state, const MaterialsScreen(courseId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('Lecture 1 slides with a long title.pptx'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Lab sheets').hitTestable(), 100);
    await tester.scrollUntilVisible(find.text('Files').hitTestable(), -100);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Files area hidden'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a class shows its details with directions', (tester) async {
    smallPhone(tester);
    final state = await makeState();
    final start = DateTime.now().add(const Duration(days: 1));
    await tester.pumpWidget(
      app(
        state,
        Scaffold(
          body: ClassTile(
            ClassSession(
              id: 'a',
              courseCode: 'F28DA',
              courseName: 'Data Structures',
              type: 'Lecture',
              start: start,
              end: start.add(const Duration(hours: 1)),
              room: 'EM 1.82',
              building: 'Earl Mountbatten',
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(ClassTile));
    await tester.pumpAndSettle();
    expect(find.text('Directions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
