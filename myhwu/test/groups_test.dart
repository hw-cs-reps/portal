import 'package:flutter_test/flutter_test.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/data/timetable.dart';
import 'package:myhwu/services/reminders.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> act(String code, String group, int day, String time, {String type = 'Lab'}) => {
  'ActivityName': '$code-$group',
  'ActivityTypeDescription': type,
  'Type': type,
  'CourseCode': code,
  'CourseName': code == 'F28DA' ? 'Data Structures' : 'Algorithms',
  'Group': group,
  'ScheduledDay': day,
  'StartTime': time,
  'EndTime': '${int.parse(time.substring(0, 2)) + 1}:00:00',
  'Weeks': [
    {'StartDate': '2027-01-11'},
  ],
};

final data = [
  act('F28DA', '', 0, '09:00:00', type: 'Lecture'), // everyone
  act('F28DA', 'Lab A', 1, '10:00:00'),
  act('F28DA', 'Lab B', 1, '10:00:00'), // clashes with Lab A
  act('F28DA', 'Lab C', 2, '14:00:00'),
  act('F29AL', 'Tut 2', 3, '11:00:00', type: 'Tutorial'),
  act('F29AL', 'Tut 1', 3, '12:00:00', type: 'Tutorial'),
  {...act('F28DA', 'Extra', 4, '15:00:00'), 'Type': 'Ad-hoc'},
];

void main() {
  final sessions = parseActivities(data);

  test('keeps each class\'s group; same-slot groups are separate classes', () {
    expect(sessions, hasLength(7));
    expect(sessions.where((s) => s.start == DateTime(2027, 1, 12, 10)).map((s) => s.group), {'Lab A', 'Lab B'});
    expect(sessions.firstWhere((s) => s.group == 'Extra').adHoc, isTrue);
  });

  test('group choices are built like the website: per course, sorted, no ad-hoc', () {
    final g = groupsByCourse(sessions);
    expect(g.map((c) => c.courseName), ['Algorithms', 'Data Structures']);
    expect(g[0].groups, ['Tut 1', 'Tut 2']);
    expect(g[1].groups, ['Lab A', 'Lab B', 'Lab C']);
  });

  test('filters exactly like the website', () {
    // Nothing chosen: everything shows.
    expect(applyGroupSelection(sessions, {}), hasLength(7));
    // Lab A chosen for F28DA: other labs go; the lecture (no group) stays;
    // F29AL has nothing chosen so both tutorials stay.
    final mine = applyGroupSelection(sessions, {
      'F28DA': ['Lab A'],
    });
    expect(mine.map((s) => '${s.courseCode} ${s.group}'), ['F28DA ', 'F28DA Lab A', 'F29AL Tut 2', 'F29AL Tut 1']);
    // An empty choice counts as nothing chosen.
    expect(applyGroupSelection(sessions, {'F28DA': []}), hasLength(7));
  });

  test('timetable, next class and reminders all follow the chosen groups', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final state = AppState(prefs);
    await state.setTimetable(sessions, synced: DateTime(2027, 1, 1));
    expect(state.sessionsOn(DateTime(2027, 1, 12)), hasLength(2));
    expect(state.groupsChosen, 0);

    await state.setGroups({
      'F28DA': ['Lab B'],
      'F29AL': ['Tut 1'],
    });
    expect(state.groupsChosen, 2);
    expect(state.sessionsOn(DateTime(2027, 1, 12)).single.group, 'Lab B');
    expect(state.nextClass(DateTime(2027, 1, 14, 10, 30))!.group, 'Tut 1');

    final plan = planReminders(state.mySessions, minutesBefore: 10, now: DateTime(2027, 1, 1), max: 60);
    expect(plan.map((r) => r.at), [
      DateTime(2027, 1, 11, 8, 50),
      DateTime(2027, 1, 12, 9, 50), // Lab B only, not Lab A
      DateTime(2027, 1, 14, 11, 50), // Tut 1 only
    ]);

    // Choices survive a restart and a fresh sync.
    final reloaded = AppState(prefs);
    expect(reloaded.groupSelection, {
      'F28DA': ['Lab B'],
      'F29AL': ['Tut 1'],
    });
    await reloaded.setTimetable(parseActivities(data), synced: DateTime(2027, 1, 2));
    expect(reloaded.sessionsOn(DateTime(2027, 1, 12)).single.group, 'Lab B');
  });
}
