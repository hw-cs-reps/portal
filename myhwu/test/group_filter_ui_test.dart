import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/core/theme.dart';
import 'package:myhwu/data/timetable.dart';
import 'package:myhwu/features/schedule.dart';
import 'package:myhwu/services/portal_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('group filter opens, ticks and saves', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.8;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final state = AppState(await SharedPreferences.getInstance());
    final monday = mondayOf(DateTime.now());
    String day(int i) {
      final d = DateTime(monday.year, monday.month, monday.day);
      return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }

    Map<String, dynamic> lab(String g, int dayNo, String t) => {
      'ActivityName': 'F28DA-$g',
      'ActivityTypeDescription': 'Lab',
      'Type': 'Lab',
      'CourseCode': 'F28DA',
      'CourseName': 'Data Structures',
      'Group': g,
      'ScheduledDay': dayNo,
      'StartTime': t,
      'EndTime': '23:59:00',
      'Weeks': [
        {'StartDate': day(0)},
      ],
    };
    state.setStatus(PortalService.timetable, ConnectionStatus.connected);
    await state.setTimetable(
      parseActivities([lab('Lab A', 1, '10:00:00'), lab('Lab B', 1, '10:00:00'), lab('Lab C', 2, '14:00:00')]),
      synced: DateTime.now(),
    );

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const TimetableScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Choose your groups'), findsOneWidget);

    await tester.tap(find.text('Group filters'));
    await tester.pumpAndSettle();
    expect(find.text('Lab B'), findsWidgets);

    await tester.tap(find.widgetWithText(FilterChip, 'Lab B'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(state.groupSelection, {
      'F28DA': ['Lab B'],
    });
    expect(find.text('Group filters (1)'), findsOneWidget);
    expect(find.text('Choose your groups'), findsNothing);
  });

  testWidgets('filter on a small phone with long names, big text, clear and reopen', (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 568 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final state = AppState(await SharedPreferences.getInstance());
    final m = mondayOf(DateTime.now());
    final start = '${m.year}-${m.month.toString().padLeft(2, '0')}-${m.day.toString().padLeft(2, '0')}';
    final acts = [
      for (var c = 0; c < 6; c++)
        for (var g = 0; g < 9; g++)
          {
            'ActivityName': 'C$c-$g',
            'Type': 'Laboratory',
            'CourseCode': 'F2${c}XY',
            'CourseName': 'Advanced Software Engineering and Professional Development Practice $c',
            'Group': 'Laboratory Group Number $g (Wednesday afternoon, Earl Mountbatten)',
            'ScheduledDay': g % 5,
            'StartTime': '${(9 + c).toString().padLeft(2, '0')}:00:00',
            'EndTime': '${(10 + c).toString().padLeft(2, '0')}:00:00',
            'Locations': [
              {'Location': 'EM2.50 Very Long Room Name Lab', 'Building': 'Earl Mountbatten Building'},
            ],
            'Weeks': [
              {'Name': 'Week 1', 'StartDate': start},
            ],
          },
    ];
    state.setStatus(PortalService.timetable, ConnectionStatus.connected);
    await state.setTimetable(parseActivities(acts), synced: DateTime.now());

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const TimetableScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Group filters'), 100);
    await tester.ensureVisible(find.text('Group filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Group filters'));
    await tester.pumpAndSettle();
    final chip = find
        .widgetWithText(
          FilterChip,
          'Laboratory Group Number 0 (Wednesday afternoon, Earl Mountbatten)',
          skipOffstage: false,
        )
        .first;
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(state.groupsChosen, 1);

    await tester.scrollUntilVisible(find.text('Group filters (1)'), -100);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Group filters (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(state.groupsChosen, 0);
    expect(state.groupSelection, isEmpty);
  });

  testWidgets('confirm dialogs lay out with the app theme', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Erase MyHWU from this phone?'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                    FilledButton(style: compactButton, onPressed: () => Navigator.pop(c), child: const Text('Erase')),
                  ],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Erase'));
    await tester.pumpAndSettle();
    expect(find.text('Erase'), findsNothing);
  });
}
