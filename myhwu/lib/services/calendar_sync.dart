import 'package:eventide/eventide.dart';
import 'package:material_ui/material_ui.dart' show Color;

import '../data/timetable.dart';

/// Thrown when the student said no to calendar access.
class CalendarDenied implements Exception {}

/// Copies the timetable into a "MyHWU timetable" calendar on the phone, so it
/// shows in Google Calendar, Samsung Calendar or Apple Calendar.
///
/// MyHWU owns that one calendar and nothing else: each sync replaces it whole,
/// so moved or cancelled classes never linger. The student's own calendars
/// are never read or changed.
class CalendarSync {
  CalendarSync([Eventide? eventide]) : _et = eventide ?? Eventide();

  final Eventide _et;
  static const title = 'MyHWU timetable';
  static const _colour = Color(0xFF163B6D);

  /// How far ahead to copy. Re-syncs happen with every timetable sync.
  static const ahead = Duration(days: 180);

  /// The sessions that go into the calendar: from a week ago, up to [ahead].
  static List<ClassSession> window(List<ClassSession> sessions, DateTime now) => [
    for (final s in sessions)
      if (s.end.isAfter(now.subtract(const Duration(days: 7))) && s.start.isBefore(now.add(ahead))) s,
  ];

  /// Replaces the calendar's contents with [sessions]. Returns the
  /// calendar's id, which the caller keeps for the next sync.
  Future<String> sync(List<ClassSession> sessions, {String? calendarId, DateTime? now}) async {
    try {
      await _remove(calendarId);
      // Also clear any copy left behind by an earlier install.
      for (final c in await _et.retrieveCalendars()) {
        if (c.title == title) await _remove(c.id);
      }
      final cal = await _et.createCalendar(title: title, color: _colour);
      for (final s in window(sessions, now ?? DateTime.now())) {
        await _et.createEvent(
          calendarId: cal.id,
          title: [s.title, if (s.type.isNotEmpty) s.type].join(' · '),
          startDate: s.start,
          endDate: s.end,
          location: s.where.isEmpty ? null : s.where,
          description: [
            if (s.courseCode.isNotEmpty) s.courseCode,
            if (s.group.isNotEmpty) s.group,
            if (s.staff.isNotEmpty) s.staff,
            'From MyHWU. Changes here are replaced at the next sync.',
          ].join('\n'),
        );
      }
      return cal.id;
    } on ETPermissionException {
      throw CalendarDenied();
    }
  }

  /// Takes the calendar off the phone.
  Future<void> remove(String? calendarId) async {
    try {
      await _remove(calendarId);
      for (final c in await _et.retrieveCalendars()) {
        if (c.title == title) await _remove(c.id);
      }
    } on ETPermissionException {
      // Nothing we can remove without access.
    }
  }

  Future<void> _remove(String? id) async {
    if (id == null) return;
    try {
      await _et.deleteCalendar(calendarId: id);
    } on ETNotFoundException {
      // Already gone (deleted by the student, or a reinstall).
    }
  }
}
