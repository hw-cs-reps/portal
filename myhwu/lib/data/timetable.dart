/// One class on one day, e.g. "Data Structures lecture, Tue 13 Jan, 13:00".
///
/// Built from Timetable Explorer's own data
/// (`https://timetableexplorer-api.hw.ac.uk/activity/activities` and
/// `/activity/ad-hoc`). Field names below are the ones its website reads:
/// ScheduledDay (0 = Monday ... 6 = Sunday), StartTime/EndTime ("HH:MM:SS"),
/// Weeks (each with the Monday it starts, StartDate), Locations, Instructors.
class ClassSession {
  const ClassSession({
    required this.id,
    required this.courseCode,
    required this.courseName,
    required this.type,
    required this.start,
    required this.end,
    this.room = '',
    this.building = '',
    this.staff = '',
    this.weekLabel = '',
    this.nonTeaching = false,
    this.group = '',
    this.adHoc = false,
  });

  /// Stable across syncs, so a reminder for the same class keeps its ID.
  final String id;
  final String courseCode;
  final String courseName;

  /// "Lecture", "Tutorial", "Lab"...
  final String type;

  /// Phone-local times. Timetable Explorer gives campus-local times with no
  /// time zone, so these assume the phone is in the campus's time zone.
  final DateTime start;
  final DateTime end;
  final String room;
  final String building;
  final String staff;
  final String weekLabel;

  /// Holidays, closures and other entries that aren't a class.
  final bool nonTeaching;

  /// The class group, e.g. "Group A" or "Lab 2", when a course runs the same
  /// class for several groups. Empty when everyone attends.
  final String group;

  /// A one-off event from Timetable Explorer's ad-hoc list.
  final bool adHoc;

  String get title => courseName.isNotEmpty ? courseName : (courseCode.isNotEmpty ? courseCode : type);

  String get where => [room, building].where((s) => s.isNotEmpty).join(' · ');

  String get timeRange => '${hm(start)}–${hm(end)}';

  Map<String, dynamic> toJson() => {
    'id': id,
    'courseCode': courseCode,
    'courseName': courseName,
    'type': type,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'room': room,
    'building': building,
    'staff': staff,
    'weekLabel': weekLabel,
    'nonTeaching': nonTeaching,
    'group': group,
    'adHoc': adHoc,
  };

  factory ClassSession.fromJson(Map<String, dynamic> j) => ClassSession(
    id: j['id'] as String,
    courseCode: j['courseCode'] as String? ?? '',
    courseName: j['courseName'] as String? ?? '',
    type: j['type'] as String? ?? '',
    start: DateTime.parse(j['start'] as String),
    end: DateTime.parse(j['end'] as String),
    room: j['room'] as String? ?? '',
    building: j['building'] as String? ?? '',
    staff: j['staff'] as String? ?? '',
    weekLabel: j['weekLabel'] as String? ?? '',
    nonTeaching: j['nonTeaching'] as bool? ?? false,
    group: j['group'] as String? ?? '',
    adHoc: j['adHoc'] as bool? ?? false,
  );
}

/// The groups a course offers, for the group filter.
class CourseGroups {
  const CourseGroups(this.courseCode, this.courseName, this.groups);

  final String courseCode;
  final String courseName;
  final List<String> groups;
}

/// The group choices, built the way Timetable Explorer builds its "Group
/// Filters": from classes that have a group, leaving out ad-hoc entries,
/// collected per course, groups sorted, courses sorted by name.
List<CourseGroups> groupsByCourse(List<ClassSession> sessions) {
  final byCode = <String, (String, Set<String>)>{};
  for (final s in sessions) {
    if (s.group.isEmpty || s.adHoc) continue;
    byCode.putIfAbsent(s.courseCode, () => (s.courseName, <String>{})).$2.add(s.group);
  }
  final out = [for (final e in byCode.entries) CourseGroups(e.key, e.value.$1, e.value.$2.toList()..sort())];
  out.sort((a, b) => a.courseName.compareTo(b.courseName));
  return out;
}

/// Applies the student's group choices exactly as Timetable Explorer does:
/// a class with a group is kept only if its course has groups chosen and its
/// group is one of them; a course with nothing chosen shows every group;
/// classes without a group always show.
List<ClassSession> applyGroupSelection(List<ClassSession> sessions, Map<String, List<String>> chosen) => [
  for (final s in sessions)
    if (s.group.isEmpty || (chosen[s.courseCode]?.isEmpty ?? true) || chosen[s.courseCode]!.contains(s.group)) s,
];

String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Turns Timetable Explorer's activities into dated sessions, one per week the
/// class runs, sorted by start time and without duplicates.
List<ClassSession> parseActivities(List<dynamic> activities) {
  final out = <String, ClassSession>{};
  for (final raw in activities) {
    if (raw is! Map) continue;
    final a = raw.cast<String, dynamic>();
    final startTime = _clock(a['StartTime']);
    final endTime = _clock(a['EndTime']);
    if (startTime == null || endTime == null) continue;

    final type = _str(a['ActivityTypeDescription']).isNotEmpty ? _str(a['ActivityTypeDescription']) : _str(a['Type']);
    final common = (
      code: _str(a['CourseCode']),
      name: _str(a['CourseName']),
      type: type,
      room: _join(a['Locations'], 'Location'),
      building: _join(a['Locations'], 'Building'),
      staff: _staff(a['Instructors']),
      nonTeaching: '${a['Type'] ?? ''} $type'.toLowerCase().contains('non-teaching'),
      activity: _str(a['ActivityName']),
      group: _str(a['Group']),
      adHoc: _str(a['Type']).toLowerCase().contains('ad-hoc'),
    );

    // Each week gives the Monday it starts; the class is ScheduledDay days later.
    final dates = <(DateTime, String)>[];
    final day = a['ScheduledDay'];
    final weeks = a['Weeks'];
    if (weeks is List && weeks.isNotEmpty && day is num && day >= 0 && day <= 6) {
      for (final w in weeks) {
        if (w is! Map) continue;
        final monday = _date(w['StartDate']);
        if (monday == null) continue;
        dates.add((DateTime(monday.year, monday.month, monday.day + day.toInt()), _str(w['Name'])));
      }
    } else {
      // One-off entries without a week list: use their own date.
      final d = _date(a['StartDate']);
      if (d != null) dates.add((d, ''));
    }

    for (final (date, weekLabel) in dates) {
      final start = DateTime(date.year, date.month, date.day, startTime.$1, startTime.$2);
      var end = DateTime(date.year, date.month, date.day, endTime.$1, endTime.$2);
      if (!end.isAfter(start)) end = start.add(const Duration(hours: 1));
      final key = [common.code, common.activity, common.type, common.group, start.toIso8601String()].join('|');
      out[key] = ClassSession(
        id: key,
        courseCode: common.code,
        courseName: common.name,
        type: common.type,
        start: start,
        end: end,
        room: common.room,
        building: common.building,
        staff: common.staff,
        weekLabel: weekLabel,
        nonTeaching: common.nonTeaching,
        group: common.group,
        adHoc: common.adHoc,
      );
    }
  }
  return out.values.toList()..sort((a, b) => a.start.compareTo(b.start));
}

String _str(dynamic v) => v is String ? v.trim() : (v == null ? '' : '$v');

/// "09:15:00" or "09:15" -> (9, 15).
(int, int)? _clock(dynamic v) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(_str(v));
  if (m == null) return null;
  final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
  if (h > 23 || min > 59) return null;
  return (h, min);
}

/// A calendar date, read the way the website's own JavaScript reads it:
/// a date-time without a zone is local; one with a zone is converted to local.
DateTime? _date(dynamic v) {
  final d = DateTime.tryParse(_str(v));
  if (d == null) return null;
  final local = d.isUtc ? d.toLocal() : d;
  return DateTime(local.year, local.month, local.day);
}

/// Unique, non-empty values of [field] across a list of location maps.
String _join(dynamic list, String field) {
  if (list is! List) return '';
  final seen = <String>{};
  for (final l in list) {
    final v = l is Map ? _str(l[field]) : '';
    if (v.isNotEmpty) seen.add(v);
  }
  return seen.join(', ');
}

/// "Smith, Jane" -> "Jane Smith", as the website shows it.
String _staff(dynamic list) {
  if (list is! List) return '';
  return [
    for (final i in list)
      if (i is Map && _str(i['Name']).isNotEmpty) _str(i['Name']).split(', ').reversed.join(' '),
  ].join(', ');
}

/// A free stretch between two classes on the same day.
class FreeGap {
  const FreeGap(this.start, this.end);

  final DateTime start;
  final DateTime end;

  Duration get length => end.difference(start);
}

/// Free time between [classes] (one day's, in any order) of at least [min].
/// Overlapping classes are merged; time before the first and after the last
/// class isn't counted.
List<FreeGap> freeGaps(List<ClassSession> classes, {Duration min = const Duration(minutes: 30)}) {
  final real = classes.where((c) => !c.nonTeaching).toList()..sort((a, b) => a.start.compareTo(b.start));
  final gaps = <FreeGap>[];
  DateTime? busyUntil;
  for (final c in real) {
    if (busyUntil != null && c.start.difference(busyUntil) >= min) gaps.add(FreeGap(busyUntil, c.start));
    if (busyUntil == null || c.end.isAfter(busyUntil)) busyUntil = c.end;
  }
  return gaps;
}

String durationLabel(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  if (h == 0) return '$m min';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}
