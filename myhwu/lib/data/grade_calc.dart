import '../services/canvas_api.dart';

/// "What do I need?" for one course, from the marks released in Canvas.
class GradeOutlook {
  const GradeOutlook({
    required this.current,
    required this.remainingPoints,
    required this.needed,
    this.reason,
    this._base = 0,
    this._slope = 0,
  });

  // Final % = base + slope × (average fraction scored on what's left).
  final double _base;
  final double _slope;

  /// The average % needed on everything not marked yet to finish on
  /// [target]%, for any target the student types. Null when nothing is left
  /// to mark or the course can't be predicted.
  double? needFor(double target) => reason != null || _slope <= 0 ? null : (target / 100 - _base) / _slope * 100;

  /// Course percentage from released marks only (unmarked work left out).
  final double? current;

  /// Points still to be marked. 0 means everything is marked.
  final double remainingPoints;

  /// Target % -> average % needed on everything not marked yet.
  /// Above 100 means out of reach; 0 or less means already secured.
  final Map<int, double> needed;

  /// Set when the outlook can't be worked out, and why.
  final String? reason;
}

const gradeTargets = [40, 50, 60, 70];

/// Works out the outlook the way Canvas totals a course:
/// - with group weights, each group counts its share; groups with no points
///   at all are left out and the other weights scale up (as Canvas does);
/// - without weights, every point counts the same.
/// Excused items, ungraded types and items with no points are left out.
/// Groups with drop-lowest/highest rules can't be predicted, so those courses
/// get a [GradeOutlook.reason] instead of numbers.
GradeOutlook outlook(List<CanvasGradeGroup> groups, {List<int> targets = gradeTargets}) {
  if (groups.any((g) => g.hasRules && g.items.isNotEmpty)) {
    return const GradeOutlook(
      current: null,
      remainingPoints: 0,
      needed: {},
      reason: 'This course drops some marks (e.g. lowest quiz), so MyHWU can\'t predict it.',
    );
  }
  final weighted = groups.any((g) => (g.weight ?? 0) > 0);

  // Per group: score earned, points marked, points still to come.
  final parts = <({double w, double earned, double marked, double remaining})>[];
  for (final g in groups) {
    var earned = 0.0, marked = 0.0, remaining = 0.0;
    for (final i in g.items) {
      final p = i.pointsPossible ?? 0;
      if (i.excused || p <= 0 || i.gradingType == 'not_graded') continue;
      if (i.isGraded && i.score != null) {
        earned += i.score!;
        marked += p;
      } else if (!i.isGraded) {
        remaining += p;
      }
    }
    if (marked + remaining <= 0) continue;
    parts.add((w: weighted ? (g.weight ?? 0) : 1, earned: earned, marked: marked, remaining: remaining));
  }

  double? current;
  final remainingPoints = parts.fold(0.0, (s, p) => s + p.remaining);
  if (weighted) {
    final markedParts = parts.where((p) => p.marked > 0 && p.w > 0);
    final wSum = markedParts.fold(0.0, (s, p) => s + p.w);
    if (wSum > 0) current = markedParts.fold(0.0, (s, p) => s + p.w * p.earned / p.marked) / wSum * 100;
  } else {
    final marked = parts.fold(0.0, (s, p) => s + p.marked);
    if (marked > 0) current = parts.fold(0.0, (s, p) => s + p.earned) / marked * 100;
  }

  // Final % = A + B·x, where x is the average fraction scored on what's left.
  double a = 0, b = 0;
  if (weighted) {
    final all = parts.where((p) => p.w > 0);
    final wSum = all.fold(0.0, (s, p) => s + p.w);
    for (final p in all) {
      final total = p.marked + p.remaining;
      a += p.w / wSum * p.earned / total;
      b += p.w / wSum * p.remaining / total;
    }
  } else {
    final total = parts.fold(0.0, (s, p) => s + p.marked + p.remaining);
    if (total > 0) {
      a = parts.fold(0.0, (s, p) => s + p.earned) / total;
      b = remainingPoints / total;
    }
  }

  if (parts.isEmpty) {
    return const GradeOutlook(
      current: null,
      remainingPoints: 0,
      needed: {},
      reason: 'No marked work with points in Canvas yet.',
    );
  }
  return GradeOutlook(
    current: current,
    remainingPoints: remainingPoints,
    needed: b <= 0 ? const {} : {for (final t in targets) t: (t / 100 - a) / b * 100},
    base: a,
    slope: b,
  );
}
