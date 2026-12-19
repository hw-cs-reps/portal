import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../core/platform.dart';
import 'canvas_api.dart';
import 'reminders.dart';

/// Identifies a released mark, including its value, so a changed mark counts
/// as new too.
String markKey(CanvasGrade g) => '${g.courseId}/${g.id}=${g.score ?? ''}|${g.grade ?? ''}';

/// Marks in [groups] not in [seen].
List<CanvasGrade> freshMarks(Set<String> seen, Iterable<CanvasGradeGroup> groups) => [
  for (final g in groups)
    for (final i in g.items)
      if (i.isGraded && !seen.contains(markKey(i))) i,
];

/// One alert per course: "New mark in Data Structures" / "3 new marks in ...".
/// Marks themselves are left out when the student hides grades.
List<({int id, String title, String body})> buildMarkAlerts(
  List<CanvasGrade> fresh, {
  required Map<String, String> courseNames,
  required bool hideGrades,
}) {
  final byCourse = <String, List<CanvasGrade>>{};
  for (final g in fresh) {
    byCourse.putIfAbsent(g.courseId, () => []).add(g);
  }
  return [
    for (final e in byCourse.entries)
      (
        id: reminderId('mark|${e.key}|${e.value.map(markKey).join(',')}'),
        title: e.value.length == 1
            ? 'New mark in ${courseNames[e.key] ?? 'Canvas'}'
            : '${e.value.length} new marks in ${courseNames[e.key] ?? 'Canvas'}',
        body: e.value.map((g) => hideGrades ? g.name : '${g.name}: ${g.display}').join('\n'),
      ),
  ];
}

const _seenKey = 'seenMarks';

/// Compares [groups] with the marks seen before, saves the new set and
/// returns what's new. The first check only records what's there, so the
/// student isn't flooded with alerts for old marks.
Future<List<CanvasGrade>> takeFreshMarks(SharedPreferences prefs, Iterable<CanvasGradeGroup> groups) async {
  await prefs.reload(); // The background check may have written since.
  final stored = prefs.getStringList(_seenKey);
  final now = {
    for (final g in groups)
      for (final i in g.items)
        if (i.isGraded) markKey(i),
  };
  if (stored == null) {
    await prefs.setStringList(_seenKey, now.toList());
    return const [];
  }
  final seen = stored.toSet();
  final fresh = freshMarks(seen, groups);
  // Keep old keys too: a course that drops out of the list shouldn't make
  // its marks "new" again when it comes back.
  await prefs.setStringList(_seenKey, {...seen, ...now}.toList());
  return fresh;
}

Future<void> clearSeenMarks(SharedPreferences prefs) => prefs.remove(_seenKey);

// ---- Background check (Android WorkManager / iOS background refresh) ----

const markTask = 'io.adamalnajar.myhwuremastered.marks';

/// Runs in the background a few times a day. Phones decide exactly when:
/// Android at most every few hours here, iOS when it judges best.
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, _) async {
    if (task != markTask) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool('markAlerts') ?? true)) return true;
      final api = CanvasApi();
      final courses = await api.courses();
      final groups = [for (final c in courses) ...await api.gradeGroups(c.id)];
      final fresh = await takeFreshMarks(prefs, groups);
      if (fresh.isEmpty) return true;
      final notifier = ReminderService();
      for (final a in buildMarkAlerts(
        fresh,
        courseNames: {for (final c in courses) c.id: c.name},
        hideGrades: prefs.getBool('hideGrades') ?? false,
      )) {
        await notifier.showNow(id: a.id, title: a.title, body: a.body);
      }
    } on CanvasSessionExpired {
      // Nothing to do until the student signs in again in the app.
    } catch (_) {
      // Offline or Canvas down: try again next time.
    }
    return true;
  });
}

Future<void> scheduleMarkChecks(bool on) async {
  if (!Device.backgroundChecks) return;
  try {
    if (on) {
      await Workmanager().initialize(backgroundDispatcher);
      await Workmanager().registerPeriodicTask(
        markTask,
        markTask,
        frequency: const Duration(hours: 4),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } else {
      await Workmanager().cancelByUniqueName(markTask);
    }
  } catch (_) {
    // Background work isn't available on this platform.
  }
}
