import 'dart:convert';

import '../data/timetable.dart';

/// The timetable as an iCalendar (.ics) file that Outlook, Google Calendar,
/// Apple Calendar and Thunderbird can import.
///
/// Each class keeps the same UID every time, so importing a newer copy
/// updates classes instead of adding them twice (in calendars that honour
/// UIDs, which the main ones do).
String buildIcs(List<ClassSession> sessions, {DateTime? now}) {
  final stamp = _utc(now ?? DateTime.now());
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//MyHWU//Timetable//EN',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'X-WR-CALNAME:MyHWU timetable',
    for (final s in sessions)
      if (!s.nonTeaching) ...[
        'BEGIN:VEVENT',
        'UID:${_safeUid(s.id)}@myhwu',
        'DTSTAMP:$stamp',
        'DTSTART:${_utc(s.start)}',
        'DTEND:${_utc(s.end)}',
        'SUMMARY:${_text([s.title, if (s.type.isNotEmpty) s.type].join(' · '))}',
        if (s.where.isNotEmpty) 'LOCATION:${_text(s.where)}',
        'DESCRIPTION:${_text([if (s.courseCode.isNotEmpty) s.courseCode, if (s.group.isNotEmpty) s.group, if (s.staff.isNotEmpty) s.staff, 'From MyHWU'].join('\n'))}',
        'END:VEVENT',
      ],
    'END:VCALENDAR',
  ];
  return '${lines.map(_fold).join('\r\n')}\r\n';
}

String _two(int n) => n.toString().padLeft(2, '0');

String _utc(DateTime d) {
  final u = d.toUtc();
  return '${u.year}${_two(u.month)}${_two(u.day)}T${_two(u.hour)}${_two(u.minute)}${_two(u.second)}Z';
}

String _safeUid(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');

/// Escapes text values (RFC 5545, 3.3.11).
String _text(String s) =>
    s.replaceAll('\\', '\\\\').replaceAll(';', '\\;').replaceAll(',', '\\,').replaceAll(RegExp(r'\r?\n'), '\\n');

/// Lines longer than 75 bytes continue on the next line after a space,
/// without splitting a character.
String _fold(String line) {
  if (utf8.encode(line).length <= 75) return line;
  final out = StringBuffer();
  var used = 0;
  for (final rune in line.runes) {
    final ch = String.fromCharCode(rune);
    final n = utf8.encode(ch).length;
    if (used + n > 75) {
      out.write('\r\n ');
      used = 1;
    }
    out.write(ch);
    used += n;
  }
  return out.toString();
}
