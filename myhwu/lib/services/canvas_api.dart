import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/models.dart';
import 'portal_service.dart';

class CanvasCourse {
  const CanvasCourse({required this.id, required this.name, required this.code, this.score});

  final String id;
  final String name;
  final String code;

  /// Current score in %, from the student's enrolment, when Canvas shows it.
  final double? score;

  /// Two-letter badge for the course, like the wireframes' "CS".
  String get initials {
    final words = name.split(RegExp(r'[\s()]+')).where((w) => w.isNotEmpty && w[0].toUpperCase() == w[0]).toList();
    if (words.length >= 2) return (words[0][0] + words[1][0]).toUpperCase();
    return name.substring(0, name.length >= 2 ? 2 : name.length).toUpperCase();
  }
}

class CanvasAssignment {
  const CanvasAssignment({
    required this.id,
    required this.name,
    required this.courseId,
    required this.url,
    this.dueAt,
    this.submitted = false,
    this.score,
    this.pointsPossible,
  });

  final String id;
  final String name;
  final String courseId;
  final String url;
  final DateTime? dueAt;
  final bool submitted;
  final double? score;
  final double? pointsPossible;

  /// Past its due date and not handed in.
  bool isOverdue([DateTime? now]) => !submitted && dueAt != null && dueAt!.isBefore(now ?? DateTime.now());
}

/// Thrown when the Canvas login on this phone has run out.
class CanvasSessionExpired implements Exception {}

/// Thrown when the course doesn't let students see something (e.g. its Files
/// area is hidden). Not a sign-in problem.
class CanvasNoAccess implements Exception {
  const CanvasNoAccess(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Reads Canvas with the student's own in-app browser session, using the same
/// REST API the Canvas website itself calls. Read-only: it only sends GETs.
class CanvasApi {
  CanvasApi({http.Client? client, Future<String> Function()? cookies})
    : _client = client ?? http.Client(),
      _cookies = cookies ?? PortalService.canvas.cookieHeader;

  static const base = 'https://canvas.hw.ac.uk/api/v1';
  final http.Client _client;
  final Future<String> Function() _cookies;

  /// Gets every page of a Canvas list. Canvas pages its results and puts the
  /// next page's address in the Link header.
  /// A list from any read-only Canvas endpoint, every page of it.
  Future<List<dynamic>> getList(String path, [Map<String, Object>? query]) => _get(path, query);

  /// One object from a read-only Canvas endpoint.
  Future<Map<String, dynamic>> getObject(String path) async {
    final cookie = await _cookies();
    if (cookie.isEmpty) throw CanvasSessionExpired();
    final res = await _client
        .get(Uri.parse('$base$path'), headers: {'Cookie': cookie, 'Accept': 'application/json+canvas-string-ids'})
        .timeout(const Duration(seconds: 15));
    _check(res.statusCode, res.body);
    final body = utf8.decode(res.bodyBytes).replaceFirst(RegExp(r'^while\(1\);'), '');
    return (jsonDecode(body) as Map).cast<String, dynamic>();
  }

  /// Canvas answers 401 both for an expired login and for "students can't see
  /// this"; only the second says "unauthorized" in its body.
  static void _check(int status, String body) {
    if (status == 401 && body.contains('user not authorized')) {
      throw const CanvasNoAccess('This course doesn\'t show that to students.');
    }
    if (status == 401 || status == 403) throw CanvasSessionExpired();
    if (status == 404) throw const CanvasNoAccess('Not found in Canvas.');
    if (status != 200) throw Exception('Canvas returned $status');
  }

  Future<List<dynamic>> _get(String path, [Map<String, Object>? query]) async {
    final cookie = await _cookies();
    if (cookie.isEmpty) throw CanvasSessionExpired();
    Uri? uri = Uri.parse('$base$path').replace(queryParameters: {'per_page': '100', ...?query});
    final items = <dynamic>[];
    for (var page = 0; uri != null && page < maxPages; page++) {
      final res = await _client
          .get(uri, headers: {'Cookie': cookie, 'Accept': 'application/json+canvas-string-ids'})
          .timeout(const Duration(seconds: 15));
      _check(res.statusCode, res.body);
      // Canvas prefixes JSON with while(1); to stop it being read as a script.
      final body = utf8.decode(res.bodyBytes).replaceFirst(RegExp(r'^while\(1\);'), '');
      items.addAll(jsonDecode(body) as List);
      uri = nextPage(res.headers['link']);
    }
    return items;
  }

  /// Stops a runaway loop if Canvas ever keeps sending "next".
  static const maxPages = 20;

  /// The rel="next" address from a Link header, if there is one.
  static Uri? nextPage(String? link) {
    if (link == null) return null;
    for (final part in link.split(',')) {
      final m = RegExp(r'<([^>]+)>;\s*rel="next"').firstMatch(part.trim());
      if (m == null) continue;
      // Only ever follow Canvas's own pages: the request carries the
      // student's Canvas cookie.
      final next = Uri.tryParse(m.group(1)!);
      final home = Uri.parse(base);
      return next != null && next.scheme == 'https' && next.host == home.host ? next : null;
    }
    return null;
  }

  Future<List<CanvasCourse>> courses() async {
    final data = await _get('/courses', {'enrollment_state': 'active', 'include[]': 'total_scores'});
    return [
      for (final c in data)
        if (c is Map && c['name'] != null)
          CanvasCourse(
            id: '${c['id']}',
            name: c['name'] as String,
            code: (c['course_code'] as String?) ?? '',
            score: _score(c['enrollments']),
          ),
    ];
  }

  static double? _score(dynamic enrollments) {
    if (enrollments is! List) return null;
    for (final e in enrollments) {
      final s = e is Map ? e['computed_current_score'] : null;
      if (s is num) return s.toDouble();
    }
    return null;
  }

  /// [bucket] is Canvas's own filter. Note that Canvas's "upcoming" only
  /// means the next 7 days; "future" is everything not yet due (and undated).
  Future<List<CanvasAssignment>> assignments(String courseId, {String bucket = 'future'}) async {
    final data = await _get('/courses/$courseId/assignments', {
      'bucket': bucket,
      'order_by': 'due_at',
      'include[]': 'submission',
    });
    return [
      for (final a in data)
        if (a is Map)
          CanvasAssignment(
            id: '${a['id']}',
            name: a['name'] as String? ?? 'Assignment',
            courseId: courseId,
            url: a['html_url'] as String? ?? 'https://canvas.hw.ac.uk/courses/$courseId',
            dueAt: DateTime.tryParse(a['due_at'] as String? ?? '')?.toLocal(),
            submitted: (a['submission'] is Map) && a['submission']['workflow_state'] != 'unsubmitted',
            score: (a['submission'] is Map) ? (a['submission']['score'] as num?)?.toDouble() : null,
            pointsPossible: (a['points_possible'] as num?)?.toDouble(),
          ),
    ];
  }

  /// Announcements from [courses] posted in the last [since].
  ///
  /// Canvas only returns the last 14 days unless given a date range, and
  /// ends the range 28 days after its start, so both ends are set here.
  Future<List<Announcement>> announcements(
    List<CanvasCourse> courses, {
    Duration since = const Duration(days: 400),
    DateTime? now,
  }) async {
    if (courses.isEmpty) return [];
    final today = now ?? DateTime.now();
    String day(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final names = {for (final c in courses) 'course_${c.id}': c.name};
    final data = await _get('/announcements', {
      'context_codes[]': names.keys.toList(),
      'start_date': day(today.subtract(since)),
      // A day ahead, so nothing posted today is cut off by time zones.
      'end_date': day(today.add(const Duration(days: 1))),
    });
    final list = [
      for (final a in data)
        if (a is Map)
          Announcement(
            id: 'canvas-${a['id']}',
            title: a['title'] as String? ?? 'Announcement',
            body: _plain(a['message'] as String? ?? ''),
            date: DateTime.tryParse(a['posted_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
            source: names[a['context_code']] ?? 'Canvas',
            url: a['html_url'] as String?,
            courseId: (a['context_code'] as String?)?.replaceFirst('course_', ''),
          ),
    ];
    // Newest first; the same post can't appear twice across pages.
    final seen = <String>{};
    list.retainWhere((a) => seen.add(a.id));
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  static String _plain(String html) => html
      .replaceAll(RegExp(r'<br\s*/?>|</p>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

/// One graded (or gradable) item: an exam, quiz, essay, lab...
class CanvasGrade {
  const CanvasGrade({
    required this.id,
    required this.courseId,
    required this.name,
    required this.url,
    required this.gradingType,
    this.dueAt,
    this.score,
    this.pointsPossible,
    this.grade,
    this.gradedAt,
    this.submitted = false,
    this.excused = false,
    this.missing = false,
    this.late = false,
    this.corrected = false,
    this.canvasDisplay,
  });

  final String id;
  final String courseId;
  final String name;
  final String url;

  /// The student corrected this mark in MyHWU because Canvas shows it wrong.
  final bool corrected;

  /// What Canvas itself shows, when [corrected].
  final String? canvasDisplay;

  /// Only marks out of points can be corrected (pass/fail can't).
  bool get correctable => (pointsPossible ?? 0) > 0 && !excused;

  /// This mark with the student's correction in place of Canvas's.
  CanvasGrade correctedTo(double newScore) => CanvasGrade(
    id: id,
    courseId: courseId,
    name: name,
    url: url,
    gradingType: 'points',
    dueAt: dueAt,
    score: newScore,
    pointsPossible: pointsPossible,
    gradedAt: gradedAt,
    submitted: submitted,
    excused: false,
    missing: false,
    late: late,
    corrected: true,
    canvasDisplay: display,
  );

  /// Canvas's grading type: points, percent, letter_grade, gpa_scale,
  /// pass_fail or not_graded.
  final String gradingType;
  final DateTime? dueAt;

  /// Only set once the lecturer has released the mark to students.
  final double? score;
  final double? pointsPossible;

  /// Canvas's own grade text: "85%", "B+", "complete", "12"...
  final String? grade;
  final DateTime? gradedAt;
  final bool submitted;
  final bool excused;
  final bool missing;
  final bool late;

  bool get isGraded => !excused && (score != null || (grade != null && grade!.isNotEmpty));

  /// Waiting for a mark: handed in, but nothing released yet.
  bool get isAwaiting => !isGraded && !excused && submitted;

  double? get percent {
    final s = score, p = pointsPossible;
    if (s == null || p == null || p <= 0) return null;
    return s / p * 100;
  }

  /// The mark the way Canvas would show it to the student.
  String get display {
    if (excused) return 'Excused';
    if (!isGraded) return isAwaiting ? 'Awaiting mark' : (missing ? 'Missing' : '–');
    switch (gradingType) {
      case 'pass_fail':
        return switch (grade) {
          'complete' => 'Pass',
          'incomplete' => 'Fail',
          _ => grade ?? '–',
        };
      case 'letter_grade':
      case 'gpa_scale':
      case 'percent':
        return grade ?? _points();
      default:
        return _points();
    }
  }

  String _points() {
    final s = score;
    if (s == null) return grade ?? '–';
    final p = pointsPossible;
    if (p == null || p <= 0) return _num(s);
    return '${_num(s)} / ${_num(p)}';
  }

  static String _num(double v) => formatNumber(v);

  /// "12" or "12.5".
  static String formatNumber(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

/// A Canvas assignment group, e.g. "Exams" (60%) or "Coursework" (40%).
class CanvasGradeGroup {
  /// The same group with some items swapped, e.g. corrected marks.
  CanvasGradeGroup withItems(List<CanvasGrade> newItems) =>
      CanvasGradeGroup(id: id, name: name, items: newItems, weight: weight, hasRules: hasRules);

  const CanvasGradeGroup({
    required this.id,
    required this.name,
    required this.items,
    this.weight,
    this.hasRules = false,
  });

  final String id;
  final String name;

  /// Drop-lowest/highest rules, which Canvas applies to the group total.
  final bool hasRules;

  /// Share of the course total, when the course uses weighted groups.
  final double? weight;
  final List<CanvasGrade> items;

  /// The group's percentage from released marks, the way Canvas totals it
  /// (score over points possible, excused and unmarked items left out).
  /// Null when nothing is marked, or when drop rules would change it.
  double? get percent {
    if (hasRules) return null;
    var score = 0.0, possible = 0.0;
    for (final i in items) {
      if (!i.isGraded || i.score == null) continue;
      score += i.score!;
      possible += i.pointsPossible ?? 0;
    }
    return possible > 0 ? score / possible * 100 : null;
  }
}

extension CanvasGrades on CanvasApi {
  /// Every assignment in the course with the student's own submission and
  /// mark, in Canvas's groups. One request per course.
  Future<List<CanvasGradeGroup>> gradeGroups(String courseId) async {
    final data = await _get('/courses/$courseId/assignment_groups', {
      'include[]': ['assignments', 'submission'],
    });
    return [
      for (final g in data)
        if (g is Map)
          CanvasGradeGroup(
            id: '${g['id']}',
            name: g['name'] as String? ?? 'Assignments',
            weight: (g['group_weight'] as num?)?.toDouble(),
            hasRules: _drops(g['rules'], 'drop_lowest') || _drops(g['rules'], 'drop_highest'),
            items: [
              for (final a in (g['assignments'] as List? ?? const []))
                if (a is Map && a['grading_type'] != 'not_graded') _grade(courseId, a),
            ]..sort((x, y) => (x.dueAt ?? DateTime(9999)).compareTo(y.dueAt ?? DateTime(9999))),
          ),
    ];
  }

  static bool _drops(Object? rules, String key) => rules is Map && rules[key] is num && (rules[key] as num) > 0;

  static CanvasGrade _grade(String courseId, Map a) {
    final sub = a['submission'] is Map ? a['submission'] as Map : const {};
    final state = sub['workflow_state'] as String?;
    return CanvasGrade(
      id: '${a['id']}',
      courseId: courseId,
      name: a['name'] as String? ?? 'Assignment',
      url: a['html_url'] as String? ?? 'https://canvas.hw.ac.uk/courses/$courseId/grades',
      gradingType: a['grading_type'] as String? ?? 'points',
      dueAt: DateTime.tryParse(a['due_at'] as String? ?? '')?.toLocal(),
      pointsPossible: (a['points_possible'] as num?)?.toDouble(),
      score: (sub['score'] as num?)?.toDouble(),
      grade: sub['grade'] as String?,
      gradedAt: DateTime.tryParse(sub['graded_at'] as String? ?? '')?.toLocal(),
      submitted: state != null && state != 'unsubmitted',
      excused: sub['excused'] == true,
      missing: sub['missing'] == true,
      late: sub['late'] == true,
    );
  }
}
