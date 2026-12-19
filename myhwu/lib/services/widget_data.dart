import 'dart:convert';
import 'dart:io';

import 'package:home_widget/home_widget.dart';

import '../core/platform.dart';
import '../data/timetable.dart';
import 'canvas_api.dart';

const appGroupId = 'group.io.adamalnajar.myhwuremastered';

/// One line on the home screen widget.
class WidgetEntry {
  const WidgetEntry({
    required this.kind,
    required this.title,
    required this.detail,
    required this.start,
    required this.end,
  });

  /// 'class' or 'due'.
  final String kind;
  final String title;
  final String detail;
  final DateTime start;
  final DateTime end;

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'title': title,
    'detail': detail,
    'start': start.millisecondsSinceEpoch,
    'end': end.millisecondsSinceEpoch,
  };
}

/// What the widget can show for the next while. The widget picks the first
/// entry that hasn't ended each time it refreshes, so it stays right even
/// when the app isn't opened.
List<WidgetEntry> widgetEntries(
  List<ClassSession> sessions,
  List<CanvasAssignment> work, {
  required DateTime now,
  Map<String, String> courseNames = const {},
  int max = 40,
}) {
  final classes = [
    for (final s in sessions)
      if (!s.nonTeaching && s.end.isAfter(now))
        WidgetEntry(
          kind: 'class',
          title: s.title,
          detail: [s.timeRange, if (s.where.isNotEmpty) s.where].join(' · '),
          start: s.start,
          end: s.end,
        ),
  ].take(max).toList();
  final due = [
    for (final a in work)
      if (!a.submitted && a.dueAt != null && a.dueAt!.isAfter(now))
        WidgetEntry(
          kind: 'due',
          title: a.name,
          detail: [
            courseNames[a.courseId] ?? '',
            'Due ${hm(a.dueAt!)} ${a.dueAt!.day}/${a.dueAt!.month}',
          ].where((x) => x.isNotEmpty).join(' · '),
          start: a.dueAt!,
          end: a.dueAt!,
        ),
  ]..sort((x, y) => x.start.compareTo(y.start));
  return [...classes, ...due.take(max)];
}

/// Saves the entries for the widget and asks the phone to redraw it.
Future<void> pushToWidget(List<WidgetEntry> entries) async {
  if (!Device.homeWidget) return;
  try {
    // iOS widgets read from the shared app group (set up in Xcode, see
    // ios/WIDGET_SETUP.md).
    if (Platform.isIOS) await HomeWidget.setAppGroupId(appGroupId);
    await HomeWidget.saveWidgetData<String>('entries', jsonEncode([for (final e in entries) e.toJson()]));
    await HomeWidget.updateWidget(androidName: 'MyHwuWidgetProvider', iOSName: 'MyHwuWidget');
  } catch (_) {
    // No widget support here (tests, or a platform without widgets).
  }
}
