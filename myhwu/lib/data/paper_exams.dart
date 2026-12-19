import '../services/canvas_api.dart';

/// A paper exam (or anything else marked outside Canvas) that the student
/// logs themselves, so it counts in their course total and "What do I need?".
///
/// It either goes into one of the course's Canvas groups (e.g. an empty
/// "Exam 70%" group Canvas already has) or counts as its own share of the
/// course ([weight]%). With no score yet, it's work still to come.
class PaperExam {
  const PaperExam({
    required this.id,
    required this.courseId,
    required this.name,
    required this.outOf,
    this.score,
    this.groupId,
    this.weight,
    this.loggedAt,
  });

  final String id;
  final String courseId;
  final String name;
  final double outOf;

  /// Null until the student has the result.
  final double? score;

  /// The Canvas group it belongs to, or null for its own share.
  final String? groupId;

  /// Its share of the course in %, when not in a Canvas group. Null or 0
  /// in a course without weights means it counts by its points, like
  /// everything else there.
  final double? weight;
  final DateTime? loggedAt;

  static const idPrefix = 'paper-';

  /// How it shows among the course's marks.
  CanvasGrade toGrade() => CanvasGrade(
    id: '$idPrefix$id',
    courseId: courseId,
    name: name,
    url: '',
    gradingType: 'points',
    score: score,
    pointsPossible: outOf,
    gradedAt: score == null ? null : loggedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'courseId': courseId,
    'name': name,
    'outOf': outOf,
    'score': ?score,
    'groupId': ?groupId,
    'weight': ?weight,
    'loggedAt': ?loggedAt?.toIso8601String(),
  };

  factory PaperExam.fromJson(Map<String, dynamic> j) => PaperExam(
    id: '${j['id']}',
    courseId: '${j['courseId']}',
    name: j['name'] as String? ?? 'Paper exam',
    outOf: (j['outOf'] as num?)?.toDouble() ?? 100,
    score: (j['score'] as num?)?.toDouble(),
    groupId: j['groupId'] as String?,
    weight: (j['weight'] as num?)?.toDouble(),
    loggedAt: DateTime.tryParse(j['loggedAt'] as String? ?? ''),
  );
}

/// Whether a mark is one the student logged (not from Canvas).
bool isPaperExam(CanvasGrade g) => g.id.startsWith(PaperExam.idPrefix);

/// Points of a group that count towards the total (as "What do I need?"
/// counts them).
double _countedPoints(CanvasGradeGroup g) => g.items.fold(0.0, (s, i) {
  final p = i.pointsPossible ?? 0;
  return i.excused || p <= 0 || i.gradingType == 'not_graded' ? s : s + p;
});

/// The course's groups with the student's paper exams added.
///
/// Exams in a Canvas group are added to it. Exams with their own share get
/// a group of their own with that weight. If the course has no weights in
/// Canvas, its groups are given weights that keep them counting by points
/// among themselves, in the share the paper exams leave.
List<CanvasGradeGroup> withPaperExams(List<CanvasGradeGroup> groups, List<PaperExam> exams) {
  if (exams.isEmpty) return groups;
  final ids = {for (final g in groups) g.id};
  final inGroup = exams.where((e) => e.groupId != null && ids.contains(e.groupId)).toList();
  final own = exams.where((e) => !inGroup.contains(e)).toList();

  var out = [
    for (final g in groups)
      g.withItems([...g.items, for (final e in inGroup.where((e) => e.groupId == g.id)) e.toGrade()]),
  ];

  final weighted = groups.any((g) => (g.weight ?? 0) > 0);
  final ownShare = own.fold(0.0, (s, e) => s + (e.weight ?? 0));
  if (!weighted && ownShare > 0) {
    // Keep Canvas's points-based total for its own groups, in what's left.
    final rest = (100 - ownShare).clamp(0.0, 100.0);
    final total = out.fold(0.0, (s, g) => s + _countedPoints(g));
    out = [
      for (final g in out)
        CanvasGradeGroup(
          id: g.id,
          name: g.name,
          items: g.items,
          hasRules: g.hasRules,
          weight: total > 0 ? _countedPoints(g) / total * rest : 0,
        ),
    ];
  }
  return [
    ...out,
    for (final e in own)
      CanvasGradeGroup(
        id: '${PaperExam.idPrefix}${e.id}',
        name: 'Paper exam',
        items: [e.toGrade()],
        // In a weighted course an exam needs a share to count at all.
        weight: weighted || ownShare > 0 ? (e.weight ?? 0) : null,
      ),
  ];
}
