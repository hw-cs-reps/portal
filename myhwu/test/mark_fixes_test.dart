import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/core/theme.dart';
import 'package:myhwu/data/grade_calc.dart';
import 'package:myhwu/features/canvas.dart';
import 'package:myhwu/services/canvas_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

const course = CanvasCourse(id: '7', name: 'Data Structures', code: 'F28DA', score: 50);

CanvasGrade mark(String id, double? score, double points, {String type = 'points', String? grade}) => CanvasGrade(
  id: id,
  courseId: '7',
  name: 'Test $id',
  url: 'https://canvas.hw.ac.uk/courses/7/assignments/$id',
  gradingType: type,
  score: score,
  pointsPossible: points,
  grade: grade ?? (score == null ? null : '$score'),
);

/// Canvas shows test 1 as 10/40 (a glitch: it should be 30/40).
List<CanvasGradeGroup> canvasMarks({double test1 = 10}) => [
  CanvasGradeGroup(id: 'g', name: 'Tests', items: [mark('1', test1, 40), mark('2', 30, 40)]),
];

Future<AppState> makeState([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final s = AppState(await SharedPreferences.getInstance());
  s.courses = const [course];
  s.gradeGroups = {'7': canvasMarks()};
  return s;
}

void main() {
  test('a correction replaces Canvas\'s mark everywhere, and is kept', () async {
    final s = await makeState();
    final wrong = s.gradeGroups['7']!.single.items.first;
    s.setMarkFix(wrong, 30);

    final fixed = s.gradeGroups['7']!.single.items.first;
    expect(fixed.score, 30);
    expect(fixed.corrected, isTrue);
    expect(fixed.canvasDisplay, '10 / 40');
    expect(fixed.display, '30 / 40');
    // Totals use the corrected mark: (30 + 30) / 80.
    expect(s.courseScore(course), 75);
    expect(outlook(s.gradeGroups['7']!).current, 75);
    // Canvas's own marks are untouched (new-mark alerts use these).
    expect(s.canvasGradeGroups['7']!.single.items.first.score, 10);

    // Saved on the device: a fresh start still has it.
    final again = AppState(await SharedPreferences.getInstance());
    again.gradeGroups = {'7': canvasMarks()};
    expect(again.gradeGroups['7']!.single.items.first.score, 30);
  });

  test('going back to Canvas\'s mark', () async {
    final s = await makeState();
    s.setMarkFix(s.gradeGroups['7']!.single.items.first, 30);
    s.setMarkFix(s.gradeGroups['7']!.single.items.first, null);
    expect(s.gradeGroups['7']!.single.items.first.score, 10);
    expect(s.courseScore(course), 50); // Canvas's own total again
    expect(s.hasCorrections('7'), isFalse);
  });

  test('a letter or percent mark becomes points once corrected', () {
    final g = mark('3', 12, 20, type: 'letter_grade', grade: 'C').correctedTo(17);
    expect(g.display, '17 / 20');
    expect(g.canvasDisplay, 'C');
  });

  test('pass/fail and excused marks can\'t be corrected', () {
    expect(
      const CanvasGrade(
        id: 'p',
        courseId: '7',
        name: 'P',
        url: '',
        gradingType: 'pass_fail',
        grade: 'complete',
      ).correctable,
      isFalse,
    );
    expect(mark('e', null, 10).correctable, isTrue);
    expect(
      const CanvasGrade(
        id: 'e',
        courseId: '7',
        name: 'E',
        url: '',
        gradingType: 'points',
        pointsPossible: 10,
        excused: true,
      ).correctable,
      isFalse,
    );
  });

  testWidgets('tap a mark, correct it in percent, see it marked as corrected', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = await makeState();
    await tester.pumpWidget(
      AppScope(
        state: s,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: ListView(children: [CourseGrades(groups: s.gradeGroups['7']!)]),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Test 1'));
    await tester.pumpAndSettle();
    expect(find.text('Canvas shows: 10 / 40'), findsOneWidget);
    await tester.tap(find.text('Correct this mark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Percent'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '75');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(s.markFixes['7/1'], 30); // 75% of 40
    await tester.pumpWidget(
      AppScope(
        state: s,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: ListView(children: [CourseGrades(groups: s.gradeGroups['7']!)]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Corrected by you · Canvas shows 10 / 40'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('silly numbers are refused', (tester) async {
    final s = await makeState();
    await tester.pumpWidget(
      AppScope(
        state: s,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: ListView(children: [CourseGrades(groups: s.gradeGroups['7']!)]),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Test 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Correct this mark'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '400');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('more than this is out of'), findsOneWidget);
    expect(s.markFixes, isEmpty);
  });

  test('once Canvas shows the corrected mark, the correction goes by itself', () async {
    final s = await makeState();
    s.setMarkFix(s.gradeGroups['7']!.single.items.first, 30);
    // Simulates a Canvas refresh where the glitch is fixed.
    s.gradeGroups = {'7': canvasMarks(test1: 30)};
    s.debugDropSettledFixes();
    expect(s.markFixes, isEmpty);
  });
}
