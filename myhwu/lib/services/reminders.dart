import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/platform.dart';
import '../data/timetable.dart';
import 'canvas_api.dart';

enum ReminderKind { classStart, deadline }

/// One notification to show at a set time.
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    this.kind = ReminderKind.classStart,
  });

  final int id;
  final DateTime at;
  final String title;
  final String body;
  final ReminderKind kind;
}

/// How early deadline reminders can come, in minutes: 1 week, 1 day,
/// 3 hours, 1 hour.
const deadlineChoices = [10080, 1440, 180, 60];
const defaultDeadlineLeads = [1440, 60];

String deadlineLeadLabel(int minutes) => switch (minutes) {
  10080 => '1 week',
  1440 => '1 day',
  _ => _lead(minutes),
};

/// Reminders before Canvas due dates. Skips work already handed in, work
/// with no due date, and reminders whose time has passed.
List<PlannedReminder> planDeadlineReminders(
  List<CanvasAssignment> work, {
  required List<int> leadMinutes,
  required DateTime now,
  Map<String, String> courseNames = const {},
}) {
  final out = <PlannedReminder>[];
  for (final a in work) {
    final due = a.dueAt;
    if (a.submitted || due == null || !due.isAfter(now)) continue;
    for (final m in leadMinutes) {
      final at = due.subtract(Duration(minutes: m));
      if (!at.isAfter(now)) continue;
      out.add(
        PlannedReminder(
          id: reminderId('deadline|${a.courseId}|${a.id}|$m'),
          at: at,
          kind: ReminderKind.deadline,
          title: 'Due in ${deadlineLeadLabel(m)}: ${a.name}',
          body: [
            if ((courseNames[a.courseId] ?? '').isNotEmpty) courseNames[a.courseId]!,
            'Due ${hm(due)} ${due.day}/${due.month}',
          ].join(' · '),
        ),
      );
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

/// Class and deadline reminders together: the soonest [max], in time order,
/// so both kinds share the phone's limit fairly.
List<PlannedReminder> mergePlans(List<PlannedReminder> a, List<PlannedReminder> b, {required int max}) {
  final all = [...a, ...b]..sort((x, y) => x.at.compareTo(y.at));
  final seen = <int>{};
  return [
    for (final r in all)
      if (seen.add(r.id)) r,
  ].take(max).toList();
}

/// Lead times offered in Settings, in minutes.
const reminderChoices = [5, 10, 15, 30, 60];

/// iOS keeps only 64 pending notifications per app, so stay under it.
/// Android allows more; the app tops the list up every time it opens.
int get maxPendingReminders => Platform.isIOS ? 60 : 150;

/// Works out which reminders to schedule. Pure, so it's tested directly.
///
/// Skips non-teaching entries and any class whose reminder time has passed,
/// and returns the soonest [max] reminders in time order.
List<PlannedReminder> planReminders(
  List<ClassSession> sessions, {
  required int minutesBefore,
  required DateTime now,
  required int max,
}) {
  final lead = Duration(minutes: minutesBefore);
  final planned = <PlannedReminder>[];
  for (final s in sessions) {
    if (s.nonTeaching) continue;
    final at = s.start.subtract(lead);
    if (!at.isAfter(now)) continue;
    planned.add(
      PlannedReminder(
        id: reminderId(s.id),
        at: at,
        title: '${s.title} in ${_lead(minutesBefore)}',
        body: [if (s.type.isNotEmpty) s.type, s.timeRange, if (s.where.isNotEmpty) s.where].join(' · '),
      ),
    );
  }
  planned.sort((a, b) => a.at.compareTo(b.at));
  return planned.take(max).toList();
}

String _lead(int minutes) {
  if (minutes % 60 == 0) {
    final h = minutes ~/ 60;
    return h == 1 ? '1 hour' : '$h hours';
  }
  return '$minutes min';
}

/// A notification ID that stays the same for the same class across runs and
/// app versions (Dart's own hashCode is not guaranteed to). 31-bit FNV-1a.
int reminderId(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

enum ReminderAccess { allowed, denied, unknown }

/// Schedules class reminders as local notifications on the phone.
/// Nothing leaves the phone and no server is involved.
class ReminderService {
  ReminderService([FlutterLocalNotificationsPlugin? plugin]) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _ready = false;

  static const _channel = AndroidNotificationDetails(
    'class_reminders',
    'Class reminders',
    channelDescription: 'A reminder shortly before each class starts',
    importance: Importance.high,
    priority: Priority.high,
    category: AndroidNotificationCategory.reminder,
  );
  static const _details = NotificationDetails(
    android: _channel,
    iOS: DarwinNotificationDetails(),
    linux: LinuxNotificationDetails(),
    windows: WindowsNotificationDetails(),
  );
  static const _deadlineDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'deadline_reminders',
      'Deadline reminders',
      channelDescription: 'Reminders before Canvas assignments are due',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
    ),
    iOS: DarwinNotificationDetails(),
    linux: LinuxNotificationDetails(),
    windows: WindowsNotificationDetails(),
  );
  static const _marksDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'new_marks',
      'New marks',
      channelDescription: 'When a lecturer releases a mark in Canvas',
      importance: Importance.defaultImportance,
      // Hide the mark itself on a locked screen.
      visibility: NotificationVisibility.private,
    ),
    iOS: DarwinNotificationDetails(),
    linux: LinuxNotificationDetails(),
    windows: WindowsNotificationDetails(),
  );

  /// Linux can't schedule notifications, so there MyHWU keeps the timers
  /// itself while it's running.
  final Map<int, Timer> _heldHere = {};

  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      // Times are scheduled as absolute instants (see _at), so the exact
      // zone name only matters for display; UTC is a safe fallback.
      tz.setLocalLocation(tz.UTC);
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        // Ask for permission when the student turns reminders on, not at launch.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        linux: LinuxInitializationSettings(defaultActionName: 'Open MyHWU'),
        windows: WindowsInitializationSettings(
          appName: 'MyHWU',
          appUserModelId: 'io.adamalnajar.myhwuremastered',
          guid: '85fcb73a-17e7-426d-8861-06dfbe68f61d',
        ),
      ),
    );
    _ready = true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();

  /// Asks to show notifications. Returns whether they're allowed.
  Future<bool> requestPermission() async {
    await init();
    // Computers don't ask; notifications are managed in system settings.
    if (Device.isDesktop) return true;
    if (Platform.isIOS) {
      return await _ios?.requestPermissions(alert: true, sound: true, badge: false) ?? false;
    }
    return await _android?.requestNotificationsPermission() ?? false;
  }

  Future<ReminderAccess> access() async {
    await init();
    if (Device.isDesktop) return ReminderAccess.allowed;
    if (Platform.isAndroid) {
      final on = await _android?.areNotificationsEnabled();
      return on == null ? ReminderAccess.unknown : (on ? ReminderAccess.allowed : ReminderAccess.denied);
    }
    final opts = await _ios?.checkPermissions();
    if (opts == null) return ReminderAccess.unknown;
    return opts.isEnabled ? ReminderAccess.allowed : ReminderAccess.denied;
  }

  /// Android 12+: exact alarms make reminders arrive on the minute instead of
  /// possibly a few minutes late. iOS is always on time.
  Future<bool> canBeExact() async {
    await init();
    if (!Platform.isAndroid) return true;
    return await _android?.canScheduleExactNotifications() ?? false;
  }

  Future<void> requestExact() async {
    await init();
    if (Platform.isAndroid) await _android?.requestExactAlarmsPermission();
  }

  /// Replaces every scheduled reminder with [plan]. Returns how many were set.
  ///
  /// Only reminders still waiting are cancelled, so one already showing on
  /// the phone (or a new-mark alert) isn't wiped away.
  Future<int> reschedule(List<PlannedReminder> plan) async {
    await init();
    for (final t in _heldHere.values) {
      t.cancel();
    }
    _heldHere.clear();
    if (!Device.scheduledNotifications) return _holdHere(plan);
    for (final p in await _plugin.pendingNotificationRequests()) {
      await _plugin.cancel(id: p.id);
    }
    if (plan.isEmpty || await access() == ReminderAccess.denied) return 0;
    final exact = await canBeExact();
    for (final r in plan) {
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        scheduledDate: _at(r.at),
        notificationDetails: r.kind == ReminderKind.deadline ? _deadlineDetails : _details,
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        payload: r.kind.name,
      );
    }
    return plan.length;
  }

  int _holdHere(List<PlannedReminder> plan) {
    final now = DateTime.now();
    for (final r in plan) {
      final wait = r.at.difference(now);
      if (wait.isNegative) continue;
      _heldHere[r.id] = Timer(wait, () {
        _heldHere.remove(r.id);
        _plugin.show(
          id: r.id,
          title: r.title,
          body: r.body,
          notificationDetails: r.kind == ReminderKind.deadline ? _deadlineDetails : _details,
          payload: r.kind.name,
        );
      });
    }
    return _heldHere.length;
  }

  /// Shows a notification now, e.g. "New mark in Data Structures".
  Future<void> showNow({required int id, required String title, required String body}) async {
    await init();
    if (await access() == ReminderAccess.denied) return;
    await _plugin.show(id: id, title: title, body: body, notificationDetails: _marksDetails, payload: 'mark');
  }

  Future<void> cancelAll() async {
    await init();
    for (final t in _heldHere.values) {
      t.cancel();
    }
    _heldHere.clear();
    await _plugin.cancelAll();
  }

  /// The same instant in the timezone package's terms.
  static tz.TZDateTime _at(DateTime local) => tz.TZDateTime.from(local, tz.local);
}
