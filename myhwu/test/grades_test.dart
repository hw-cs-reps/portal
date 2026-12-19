import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myhwu/services/canvas_api.dart';

/// Shaped like Canvas's /courses/:id/assignment_groups with assignments and
/// the student's own submission included.
final groups = [
  {
    'id': 10,
    'name': 'Exams',
    'group_weight': 60.0,
    'rules': {},
    'assignments': [
      {
        'id': 1,
        'name': 'Class test 1',
        'grading_type': 'points',
        'points_possible': 40,
        'due_at': '2026-10-20T09:00:00Z',
        'html_url': 'https://canvas.hw.ac.uk/courses/7/assignments/1',
        'submission': {'score': 31.5, 'grade': '31.5', 'graded_at': '2026-10-27T12:00:00Z', 'workflow_state': 'graded'},
      },
      {
        'id': 2,
        'name': 'Final exam',
        'grading_type': 'percent',
        'points_possible': 100,
        'due_at': '2026-12-10T09:00:00Z',
        'submission': {'score': null, 'grade': null, 'workflow_state': 'unsubmitted'},
      },
    ],
  },
  {
    'id': 11,
    'name': 'Coursework',
    'group_weight': 40.0,
    'rules': {'never_drop': []},
    'assignments': [
      {
        'id': 3,
        'name': 'Lab report',
        'grading_type': 'letter_grade',
        'points_possible': 20,
        'submission': {
          'score': 17,
          'grade': 'A',
          'graded_at': '2026-11-01T12:00:00Z',
          'workflow_state': 'graded',
          'late': true,
        },
      },
      {
        'id': 4,
        'name': 'Essay',
        'grading_type': 'points',
        'points_possible': 50,
        'submission': {'score': null, 'workflow_state': 'submitted'},
      },
      {
        'id': 5,
        'name': 'Attendance',
        'grading_type': 'pass_fail',
        'submission': {'grade': 'complete', 'workflow_state': 'graded'},
      },
      {
        'id': 6,
        'name': 'Reading',
        'grading_type': 'not_graded',
        'submission': {'workflow_state': 'unsubmitted'},
      },
      {
        'id': 7,
        'name': 'Quiz',
        'grading_type': 'points',
        'points_possible': 10,
        'submission': {'excused': true, 'workflow_state': 'graded'},
      },
    ],
  },
];

void main() {
  late Uri asked;
  final api = CanvasApi(
    client: MockClient((req) async {
      asked = req.url;
      return http.Response('while(1);${jsonEncode(groups)}', 200);
    }),
    cookies: () async => 'canvas_session=abc',
  );

  test('asks for assignments with the student\'s submissions', () async {
    await api.gradeGroups('7');
    expect(asked.path, '/api/v1/courses/7/assignment_groups');
    expect(asked.queryParametersAll['include[]'], ['assignments', 'submission']);
  });

  test('reads groups, weights and marks; drops ungraded items', () async {
    final g = await api.gradeGroups('7');
    expect(g.map((x) => (x.name, x.weight)), [('Exams', 60.0), ('Coursework', 40.0)]);
    expect(g[1].items.map((i) => i.name), isNot(contains('Reading')));

    final test1 = g[0].items.first;
    expect(test1.isGraded, isTrue);
    expect(test1.display, '31.5 / 40');
    expect(test1.percent, closeTo(78.75, 0.001));
    expect(test1.courseId, '7');
    expect(test1.gradedAt!.isUtc, isFalse);
  });

  test('shows each grading type the way Canvas does', () async {
    final items = {
      for (final g in await api.gradeGroups('7'))
        for (final i in g.items) i.name: i,
    };
    expect(items['Final exam']!.display, '–');
    expect(items['Final exam']!.isGraded, isFalse);
    expect(items['Lab report']!.display, 'A');
    expect(items['Lab report']!.late, isTrue);
    expect(items['Essay']!.display, 'Awaiting mark');
    expect(items['Essay']!.isAwaiting, isTrue);
    expect(items['Attendance']!.display, 'Pass');
    expect(items['Quiz']!.display, 'Excused');
    expect(items['Quiz']!.isGraded, isFalse);
  });

  test('group totals add up released marks only', () async {
    final g = await api.gradeGroups('7');
    // Exams: 31.5 / 40; the unmarked final is left out.
    expect(g[0].percent, closeTo(78.75, 0.001));
    // Coursework: Lab 17 / 20; awaiting, pass/fail and excused are left out.
    expect(g[1].percent, closeTo(85, 0.001));
    expect(g[1].hasRules, isFalse);
  });

  test('drop rules hide the group total rather than show a wrong one', () async {
    final dropping = CanvasApi(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode([
            {
              'id': 1,
              'name': 'Quizzes',
              'rules': {'drop_lowest': 1},
              'assignments': [
                {
                  'id': 9,
                  'name': 'Q1',
                  'grading_type': 'points',
                  'points_possible': 10,
                  'submission': {'score': 2, 'workflow_state': 'graded'},
                },
              ],
            },
          ]),
          200,
        ),
      ),
      cookies: () async => 'x=1',
    );
    final g = await dropping.gradeGroups('1');
    expect(g.single.hasRules, isTrue);
    expect(g.single.percent, isNull);
  });

  test('announcements ask for a full year, not Canvas\'s default 14 days', () async {
    late Uri u;
    final a = CanvasApi(
      client: MockClient((req) async {
        u = req.url;
        return http.Response(
          jsonEncode([
            {'id': 1, 'title': 'Old', 'posted_at': '2026-02-01T10:00:00Z', 'context_code': 'course_7'},
            {'id': 2, 'title': 'New', 'posted_at': '2026-12-17T10:00:00Z', 'context_code': 'course_7'},
            {'id': 1, 'title': 'Old', 'posted_at': '2026-02-01T10:00:00Z', 'context_code': 'course_7'},
          ]),
          200,
        );
      }),
      cookies: () async => 'x=1',
    );
    final list = await a.announcements([
      const CanvasCourse(id: '7', name: 'Data Structures', code: 'F28DA'),
    ], now: DateTime(2026, 12, 18));
    expect(u.queryParameters['start_date'], '2025-11-13');
    expect(u.queryParameters['end_date'], '2026-12-19');
    expect(list.map((x) => x.title), ['New', 'Old']);
    expect(list.first.courseId, '7');
    expect(list.first.source, 'Data Structures');
  });
}
