import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/core/theme.dart';
import 'package:myhwu/data/grade_calc.dart';
import 'package:myhwu/features/canvas.dart';
import 'package:myhwu/services/canvas_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

CanvasGrade item(String id, double? score, double points) => CanvasGrade(
  id: id,
  courseId: '7',
  name: 'Item $id',
  url: '',
  gradingType: 'points',
  score: score,
  pointsPossible: points,
);

/// 30/50 marked, 50 points still to come: final = 0.3 + 0.5 × average.
final groups = [
  CanvasGradeGroup(id: 'g', name: 'All', items: [item('1', 30, 50), item('2', null, 50)]),
];

void main() {
  test('any target gives the same answer as the preset ones', () {
    final o = outlook(groups);
    expect(o.needFor(50), closeTo(o.needed[50]!, 1e-9));
    expect(o.needFor(65), closeTo(70, 1e-9)); // (0.65 − 0.3) / 0.5
    expect(o.needFor(72.5), closeTo(85, 1e-9));
    expect(o.needFor(20)!, lessThanOrEqualTo(0)); // already secured
    expect(o.needFor(90)!, greaterThan(100)); // out of reach
  });

  test('no answer when nothing is left to mark', () {
    final done = outlook([
      CanvasGradeGroup(id: 'g', name: 'All', items: [item('1', 30, 50)]),
    ]);
    expect(done.needFor(60), isNull);
  });

  Future<Widget> card() async {
    final s = AppState(await SharedPreferences.getInstance());
    return AppScope(
      state: s,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: ListView(
            children: [OutlookCard(groups: groups, courseId: '7')],
          ),
        ),
      ),
    );
  }

  testWidgets('type a target; it\'s kept for the course; chips fill it in', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(await card());
    expect(find.text('Type the final mark you\'re aiming for.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '65');
    await tester.pump();
    expect(find.text('You need 70% on average on what\'s left.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '20');
    await tester.pump();
    expect(find.text('You\'ve already secured 20%.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '90');
    await tester.pump();
    expect(find.text('90% is out of reach on what\'s left.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '150');
    await tester.pump();
    expect(find.text('1 to 100'), findsOneWidget);

    await tester.tap(find.textContaining('60%:'));
    await tester.pump();
    expect(find.text('You need 60% on average on what\'s left.'), findsOneWidget);

    // Opening the course again later remembers the target.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(await card());
    expect(find.widgetWithText(TextField, '60'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits a small phone with big text', (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 568 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final w = await card();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: w,
      ),
    );
    await tester.enterText(find.byType(TextField), '72.5');
    await tester.pump();
    expect(find.text('You need 85% on average on what\'s left.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
