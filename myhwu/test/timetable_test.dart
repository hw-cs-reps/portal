import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/data/timetable.dart';
import 'package:myhwu/services/portal_service.dart';
import 'package:myhwu/services/reminders.dart';
import 'package:myhwu/services/timetable_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Shaped like Timetable Explorer's activity/activities response, using the
/// field names its own website reads.
final sample = [
  {
    'ActivityName': 'F28DA-LEC-01',
    'ActivityTypeDescription': 'Lecture',
    'Type': 'Lecture',
    'CourseCode': 'F28DA',
    'CourseName': 'Data Structures',
    'ScheduledDay': 1, // Tuesday
    'ScheduledDayText': 'Tue',
    'StartTime': '13:15:00',
    'EndTime': '15:15:00',
    'Locations': [
      {'Location': 'EM2.50', 'Building': 'Earl Mountbatten'},
      {'Location': 'EM2.50', 'Building': 'Earl Mountbatten'},
    ],
    'Instructors': [
      {'Name': 'Smith, Jane'},
    ],
    'Weeks': [
      {'Name': 'Week 1', 'StartDate': '2027-01-11T00:00:00'},
      {'Name': 'Week 2', 'StartDate': '2027-01-18T00:00:00'},
    ],
  },
  {
    'ActivityName': 'B39AX-TUT-03',
    'ActivityTypeDescription': 'Tutorial',
    'CourseCode': 'B39AX',
    'CourseName': 'Mathematics for Engineers',
    'ScheduledDay': 0, // Monday
    'StartTime': '09:00:00',
    'EndTime': '10:00:00',
    'Locations': [],
    'Weeks': [
      {'Name': 'Week 1', 'StartDate': '2027-01-11'},
    ],
  },
];

void main() {
  group('parseActivities', () {
    test('one session per week, on the right day and time', () {
      final s = parseActivities(sample);
      expect(s, hasLength(3));
      // Sorted by start.
      expect(s[0].courseCode, 'B39AX');
      expect(s[0].start, DateTime(2027, 1, 11, 9, 0));
      expect(s[1].start, DateTime(2027, 1, 12, 13, 15)); // Monday 11th + 1 day
      expect(s[1].end, DateTime(2027, 1, 12, 15, 15));
      expect(s[2].start, DateTime(2027, 1, 19, 13, 15));
      expect(s[1].weekLabel, 'Week 1');
    });

    test('rooms are de-duplicated and staff names read first-last', () {
      final lec = parseActivities(sample).firstWhere((s) => s.courseCode == 'F28DA');
      expect(lec.room, 'EM2.50');
      expect(lec.building, 'Earl Mountbatten');
      expect(lec.where, 'EM2.50 · Earl Mountbatten');
      expect(lec.staff, 'Jane Smith');
      expect(lec.type, 'Lecture');
      expect(lec.timeRange, '13:15–15:15');
    });

    test('crossing the clock change keeps the wall-clock time', () {
      // UK clocks go forward on Sun 28 Mar 2027; the Monday after must still be 09:00.
      final s = parseActivities([
        {
          'CourseCode': 'X',
          'ScheduledDay': 0,
          'StartTime': '09:00:00',
          'EndTime': '10:00:00',
          'Weeks': [
            {'StartDate': '2027-03-22T00:00:00'},
            {'StartDate': '2027-03-29T00:00:00'},
          ],
        },
      ]);
      expect(s.map((e) => (e.start.day, e.start.hour, e.start.minute)), [(22, 9, 0), (29, 9, 0)]);
    });

    test('a week starting late in a month rolls into the next month', () {
      final s = parseActivities([
        {
          'CourseCode': 'X',
          'ScheduledDay': 4, // Friday
          'StartTime': '11:00',
          'EndTime': '12:00',
          'Weeks': [
            {'StartDate': '2027-03-29'},
          ],
        },
      ]);
      expect(s.single.start, DateTime(2027, 4, 2, 11));
    });

    test('one-off entries without weeks use their own date', () {
      final s = parseActivities([
        {'CourseCode': 'Y', 'StartDate': '2027-02-03T00:00:00', 'StartTime': '14:00:00', 'EndTime': '15:00:00'},
      ]);
      expect(s.single.start, DateTime(2027, 2, 3, 14));
    });

    test('non-teaching entries are flagged', () {
      final s = parseActivities([
        {
          'Type': 'Non-teaching',
          'ActivityTypeDescription': 'Holiday',
          'ScheduledDay': 2,
          'StartTime': '09:00:00',
          'EndTime': '17:00:00',
          'Weeks': [
            {'StartDate': '2027-01-11'},
          ],
        },
      ]);
      expect(s.single.nonTeaching, isTrue);
    });

    test('bad rows are skipped, not fatal', () {
      final s = parseActivities([
        'junk',
        {'CourseCode': 'A', 'StartTime': 'soon', 'EndTime': '10:00', 'ScheduledDay': 0, 'Weeks': []},
        {'CourseCode': 'B', 'StartTime': '25:00', 'EndTime': '10:00', 'StartDate': '2027-01-01'},
        {
          'CourseCode': 'C',
          'StartTime': '09:00',
          'EndTime': '10:00',
          'ScheduledDay': 9,
          'Weeks': [
            {'StartDate': '2027-01-11'},
          ],
        },
        ...sample,
      ]);
      expect(s, hasLength(3));
    });

    test('the same class sent twice appears once', () {
      expect(parseActivities([...sample, ...sample]), hasLength(3));
    });

    test('sessions survive saving and loading', () {
      final s = parseActivities(sample);
      final back = [
        for (final j in jsonDecode(jsonEncode([for (final x in s) x.toJson()])) as List) ClassSession.fromJson(j),
      ];
      expect(back.map((e) => e.id), s.map((e) => e.id));
      expect(back[1].start, s[1].start);
      expect(back[1].where, s[1].where);
    });
  });

  group('planReminders', () {
    final sessions = parseActivities(sample);

    test('fires the chosen minutes before each class', () {
      final plan = planReminders(sessions, minutesBefore: 10, now: DateTime(2027, 1, 1), max: 60);
      expect(plan.map((r) => r.at), [
        DateTime(2027, 1, 11, 8, 50),
        DateTime(2027, 1, 12, 13, 5),
        DateTime(2027, 1, 19, 13, 5),
      ]);
      expect(plan[1].title, 'Data Structures in 10 min');
      expect(plan[1].body, 'Lecture · 13:15–15:15 · EM2.50 · Earl Mountbatten');
    });

    test('hour lead times read as hours', () {
      final plan = planReminders(sessions, minutesBefore: 60, now: DateTime(2027, 1, 1), max: 60);
      expect(plan.first.title, 'Mathematics for Engineers in 1 hour');
      expect(plan.first.at, DateTime(2027, 1, 11, 8, 0));
    });

    test('skips reminders whose time has passed, even if the class has not started', () {
      // 13:08: the 13:05 reminder for the 13:15 class has passed.
      final plan = planReminders(sessions, minutesBefore: 10, now: DateTime(2027, 1, 12, 13, 8), max: 60);
      expect(plan.map((r) => r.at), [DateTime(2027, 1, 19, 13, 5)]);
      // Exactly at the reminder time: also passed.
      expect(planReminders(sessions, minutesBefore: 10, now: DateTime(2027, 1, 19, 13, 5), max: 60), isEmpty);
    });

    test('never reminds for non-teaching entries', () {
      final holiday = parseActivities([
        {
          'Type': 'Non-teaching',
          'ScheduledDay': 0,
          'StartTime': '09:00',
          'EndTime': '17:00',
          'Weeks': [
            {'StartDate': '2027-01-11'},
          ],
        },
      ]);
      expect(planReminders(holiday, minutesBefore: 10, now: DateTime(2027, 1, 1), max: 60), isEmpty);
    });

    test('keeps only the soonest ones when capped', () {
      final plan = planReminders(sessions, minutesBefore: 10, now: DateTime(2027, 1, 1), max: 2);
      expect(plan.map((r) => r.at.day), [11, 12]);
    });

    test('ids are stable and unique per class', () {
      final a = planReminders(sessions, minutesBefore: 10, now: DateTime(2027, 1, 1), max: 60);
      final b = planReminders(parseActivities(sample), minutesBefore: 15, now: DateTime(2027, 1, 1), max: 60);
      expect(a.map((r) => r.id), b.map((r) => r.id));
      expect(a.map((r) => r.id).toSet(), hasLength(a.length));
      expect(a.every((r) => r.id >= 0 && r.id <= 0x7fffffff), isTrue);
      expect(reminderId('abc'), reminderId('abc'));
      expect(reminderId('abc'), isNot(reminderId('abd')));
    });
  });

  group('TimetableCapture', () {
    test('finishes once both lists arrive', () async {
      final c = TimetableCapture();
      c.receive('ad-hoc', 200, '[]');
      c.receive('activities', 200, jsonEncode(sample));
      expect(await c.result, hasLength(3));
    });

    test('merges one-offs with regular classes', () async {
      final c = TimetableCapture();
      c.receive('activities', 200, jsonEncode(sample));
      c.receive(
        'ad-hoc',
        200,
        jsonEncode([
          {'CourseCode': 'Z', 'StartDate': '2027-02-03', 'StartTime': '10:00', 'EndTime': '11:00'},
        ]),
      );
      expect((await c.result).map((s) => s.courseCode), contains('Z'));
    });

    test('a failed one-off list does not block regular classes', () async {
      final c = TimetableCapture();
      c.receive('ad-hoc', 500, 'oops');
      c.receive('activities', 200, jsonEncode(sample));
      expect(await c.result, hasLength(3));
    });

    test('401 means sign in again', () {
      final c = TimetableCapture();
      c.receive('activities', 401, '');
      expect(c.result, throwsA(isA<SyncNeedsSignIn>()));
    });

    test('an unreadable class list is reported, not saved as empty', () {
      final c = TimetableCapture();
      c.receive('activities', 200, '<html>maintenance</html>');
      expect(c.result, throwsA(isA<SyncFailed>()));
    });

    test('ignores lists it does not know', () async {
      final c = TimetableCapture();
      c.receive('blocked-out-periods', 200, '[{"x":1}]');
      c.receive('activities', 200, jsonEncode(sample));
      c.receive('ad-hoc', 200, '[]');
      expect(await c.result, hasLength(3));
    });
  });

  group('AppState timetable', () {
    test('saves, reloads, finds the next class and marks expiry', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var calls = 0;
      final state = AppState(
        prefs,
        timetableSync: () async {
          calls++;
          if (calls == 2) throw SyncNeedsSignIn();
          return parseActivities(sample);
        },
      );

      // Not signed in: no sync attempt.
      await state.syncTimetable(force: true);
      expect(calls, 0);

      state.setStatus(PortalService.timetable, ConnectionStatus.connected);
      await state.syncTimetable(force: true);
      expect(calls, 1);
      expect(state.sessions, hasLength(3));
      expect(state.timetableSynced, isNotNull);

      // Recent sync: skipped unless forced.
      await state.syncTimetable();
      expect(calls, 1);

      // Expired: saved timetable is kept.
      await state.syncTimetable(force: true);
      expect(state.status(PortalService.timetable), ConnectionStatus.expired);
      expect(state.sessions, hasLength(3));

      final reloaded = AppState(prefs);
      expect(reloaded.sessions, hasLength(3));
      expect(reloaded.nextClass(DateTime(2027, 1, 12, 14))!.start, DateTime(2027, 1, 12, 13, 15)); // in progress
      expect(reloaded.nextClass(DateTime(2027, 1, 12, 16))!.start, DateTime(2027, 1, 19, 13, 15));
      expect(reloaded.nextClass(DateTime(2027, 2, 1)), isNull);
      expect(reloaded.sessionsOn(DateTime(2027, 1, 12)), hasLength(1));
    });

    test('reminder settings persist', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = AppState(prefs);
      expect(state.reminderMinutes, 10);
      await state.setReminders(minutes: 30, enabled: false);
      final reloaded = AppState(prefs);
      expect(reloaded.reminderMinutes, 30);
      expect(reloaded.classReminders, isFalse);
    });
  });
}
