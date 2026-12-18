import 'dart:io' show Platform;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/timetable.dart';

/// One notification to show before a class.
class PlannedReminder {
  const PlannedReminder({required this.id, required this.at, required this.title, required this.body});

  final int id;
  final DateTime at;
  final String title;
  final String body;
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
  static const _details = NotificationDetails(android: _channel, iOS: DarwinNotificationDetails());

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
    if (Platform.isIOS) {
      return await _ios?.requestPermissions(alert: true, sound: true, badge: false) ?? false;
    }
    return await _android?.requestNotificationsPermission() ?? false;
  }

  Future<ReminderAccess> access() async {
    await init();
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

  /// Replaces all class reminders with a fresh set. Returns how many were set.
  Future<int> reschedule(List<ClassSession> sessions, {required int minutesBefore, required bool enabled}) async {
    await init();
    // Class reminders are the only notifications MyHWU schedules.
    await _plugin.cancelAll();
    if (!enabled || await access() == ReminderAccess.denied) return 0;
    final exact = await canBeExact();
    final plan = planReminders(sessions, minutesBefore: minutesBefore, now: DateTime.now(), max: maxPendingReminders);
    for (final r in plan) {
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        scheduledDate: _at(r.at),
        notificationDetails: _details,
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'class',
      );
    }
    return plan.length;
  }

  Future<void> cancelAll() async {
    await init();
    await _plugin.cancelAll();
  }

  /// The same instant in the timezone package's terms.
  static tz.TZDateTime _at(DateTime local) => tz.TZDateTime.from(local, tz.local);
}
