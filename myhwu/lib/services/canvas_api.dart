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
}

/// Thrown when the Canvas login on this phone has run out.
class CanvasSessionExpired implements Exception {}

/// Reads Canvas with the student's own in-app browser session, using the same
/// REST API the Canvas website itself calls. Read-only: it only sends GETs.
class CanvasApi {
  CanvasApi({http.Client? client}) : _client = client ?? http.Client();

  static const base = 'https://canvas.hw.ac.uk/api/v1';
  final http.Client _client;

  Future<dynamic> _get(String path, [Map<String, Object>? query]) async {
    final cookie = await PortalService.canvas.cookieHeader();
    if (cookie.isEmpty) throw CanvasSessionExpired();
    final uri = Uri.parse('$base$path').replace(queryParameters: {'per_page': '50', ...?query});
    final res = await _client
        .get(uri, headers: {'Cookie': cookie, 'Accept': 'application/json+canvas-string-ids'})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401 || res.statusCode == 403) throw CanvasSessionExpired();
    if (res.statusCode != 200) throw Exception('Canvas returned ${res.statusCode}');
    // Canvas prefixes JSON with while(1); to stop it being read as a script.
    final body = utf8.decode(res.bodyBytes).replaceFirst(RegExp(r'^while\(1\);'), '');
    return jsonDecode(body);
  }

  Future<List<CanvasCourse>> courses() async {
    final data = await _get('/courses', {'enrollment_state': 'active', 'include[]': 'total_scores'}) as List;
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

  /// [bucket] is Canvas's own filter: upcoming, past, overdue, unsubmitted...
  Future<List<CanvasAssignment>> assignments(String courseId, {String bucket = 'upcoming'}) async {
    final data = await _get('/courses/$courseId/assignments', {
      'bucket': bucket,
      'order_by': 'due_at',
      'include[]': 'submission',
    }) as List;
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

  Future<List<Announcement>> announcements(List<CanvasCourse> courses) async {
    if (courses.isEmpty) return [];
    final names = {for (final c in courses) 'course_${c.id}': c.name};
    final data = await _get('/announcements', {'context_codes[]': names.keys.toList()}) as List;
    return [
      for (final a in data)
        if (a is Map)
          Announcement(
            id: 'canvas-${a['id']}',
            title: a['title'] as String? ?? 'Announcement',
            body: _plain(a['message'] as String? ?? ''),
            date: DateTime.tryParse(a['posted_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
            source: names[a['context_code']] ?? 'Canvas',
            url: a['html_url'] as String?,
          ),
    ];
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
