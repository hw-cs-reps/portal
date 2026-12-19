import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/core/theme.dart';
import 'package:myhwu/data/grade_calc.dart';
import 'package:myhwu/data/paper_exams.dart';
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

/// Coursework 30% (30/40 so far), and an empty "Exam" group worth 70%.
final weighted = [
  CanvasGradeGroup(id: 'cw', name: 'Coursework', weight: 30, items: [item('1', 30, 40)]),
  const CanvasGradeGroup(id: 'ex', name: 'Exam', weight: 70, items: []),
];

/// No weights: 30/50 marked and 50 points still to come.
final unweighted = [
  CanvasGradeGroup(id: 'all', name: 'Assignments', items: [item('1', 30, 50), item('2', null, 50)]),
];

PaperExam exam({double? score, double outOf = 100, String? groupId, double? weight}) => PaperExam(
  id: 'e1',
  courseId: '7',
  name: 'Final exam',
  outOf: outOf,
  score: score,
  groupId: groupId,
  weight: weight,
);

void main() {
  test('an exam in Canvas\'s own exam group counts with that group\'s weight', () {
    final o = outlook(withPaperExams(weighted, [exam(score: 60, groupId: 'ex')]));
    expect(o.current, closeTo(30 * 0.75 + 70 * 0.6, 1e-9)); // 64.5
  });

  test('an exam not sat yet is work still to come in "What do I need?"', () {
    final o = outlook(withPaperExams(weighted, [exam(groupId: 'ex')]));
    expect(o.current, closeTo(75, 1e-9)); // only coursework is marked
    // 0.3 × 0.75 + 0.7 × x = 0.6  →  x = 53.6%
    expect(o.needFor(60), closeTo((0.6 - 0.225) / 0.7 * 100, 1e-9));
  });

  test('its own share: Canvas\'s marks keep counting by points in the rest', () {
    final groups = withPaperExams(unweighted, [exam(score: 80, weight: 50)]);
    final o = outlook(groups);
    // Canvas part 30/50 = 60% (only marked work), exam 80%, half each.
    expect(o.current, closeTo(70, 1e-9));
    expect(groups.first.weight, closeTo(50, 1e-9));
  });

  test('no share given in a course without weights: it counts by its points', () {
    final o = outlook(withPaperExams(unweighted, [exam(score: 40, outOf: 50)]));
    expect(o.current, closeTo(70, 1e-9)); // (30 + 40) / (50 + 50)
  });

  test('saved on the device, used in the course total, and removable', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState(await SharedPreferences.getInstance());
    s.gradeGroups = {'7': weighted};
    s.savePaperExam(exam(score: 60, groupId: 'ex'));
    expect(s.hasCorrections('7'), isTrue);
    expect(outlook(s.gradeGroups['7']!).current, closeTo(64.5, 1e-9));

    final again = AppState(await SharedPreferences.getInstance());
    again.gradeGroups = {'7': weighted};
    expect(again.paperExams.single.score, 60);
    expect(again.gradeGroups['7']!.last.items.single.name, 'Final exam');

    again.removePaperExam('e1');
    expect(again.hasCorrections('7'), isFalse);
    expect(again.gradeGroups['7']!.last.items, isEmpty);
  });

  testWidgets('add a paper exam on the course page, then edit it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState(await SharedPreferences.getInstance());
    s.gradeGroups = {'7': weighted};
    await tester.pumpWidget(
      AppScope(
        state: s,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const CourseScreen(courseId: '7'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final add = find.text('Add a paper exam result', skipOffstage: false);
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    // Canvas's empty "Exam" group is picked for it.
    expect(find.text('Exam (70%)'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'My score'), '120');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('The score needs to be between 0 and 100.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'My score'), '60');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(s.paperExams.single.groupId, 'ex');
    expect(find.text('Paper exam · logged by you', skipOffstage: false), findsOneWidget);

    final tile = find.text('Final exam', skipOffstage: false);
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(s.paperExams, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a weighted course needs a share for an exam of its own', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState(await SharedPreferences.getInstance());
    s.gradeGroups = {
      '7': [weighted.first],
    };
    await tester.pumpWidget(
      AppScope(
        state: s,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const CourseScreen(courseId: '7'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final add = find.text('Add a paper exam result', skipOffstage: false);
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    // No exam group in Canvas, so it starts as its own share.
    expect(find.text('Its own share of the course'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.textContaining('say how much of it the exam is worth'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Worth'), '70');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(s.paperExams.single.weight, 70);
    expect(tester.takeException(), isNull);
  });
}
