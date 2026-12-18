import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/content_repository.dart';
import '../data/models.dart';
import '../data/timetable.dart';
import '../services/canvas_api.dart';
import '../services/portal_service.dart';
import '../services/reminders.dart';
import '../services/timetable_sync.dart';

/// Everything the app remembers, kept on this phone only.
class AppState extends ChangeNotifier {
  AppState(this._prefs, {ContentRepository? content, CanvasApi? canvas, this.reminders, this.timetableSync})
    : content = content ?? ContentRepository(),
      canvasApi = canvas ?? CanvasApi() {
    _read();
  }

  static Future<AppState> load() async => AppState(
    await SharedPreferences.getInstance(),
    reminders: ReminderService(),
    timetableSync: TimetableSync.syncInBackground,
  );

  final SharedPreferences _prefs;
  final ContentRepository content;
  final CanvasApi canvasApi;

  /// Null in tests, where there is no phone to notify.
  final ReminderService? reminders;

  /// Fetches the timetable without showing anything. Null in tests.
  final Future<List<ClassSession>> Function()? timetableSync;

  // ---- Profile and settings ----
  bool onboarded = false;
  String name = '';
  String programme = '';
  String campusId = 'edinburgh';
  bool deadlineReminders = true;
  bool classReminders = true;
  int reminderMinutes = 10;
  bool hideGrades = false;
  ThemeMode themeMode = ThemeMode.system;
  List<String> pinnedLinks = [];
  String macsUsername = '';
  final Map<PortalService, ConnectionStatus> _status = {};

  void _read() {
    onboarded = _prefs.getBool('onboarded') ?? false;
    name = _prefs.getString('name') ?? '';
    programme = _prefs.getString('programme') ?? '';
    campusId = _prefs.getString('campus') ?? 'edinburgh';
    deadlineReminders = _prefs.getBool('deadlineReminders') ?? true;
    classReminders = _prefs.getBool('classReminders') ?? true;
    reminderMinutes = _prefs.getInt('reminderMinutes') ?? 10;
    sessions = _readSessions();
    final synced = _prefs.getString('timetableSynced');
    timetableSynced = synced == null ? null : DateTime.tryParse(synced);
    hideGrades = _prefs.getBool('hideGrades') ?? false;
    themeMode = ThemeMode.values[_prefs.getInt('themeMode') ?? 0];
    pinnedLinks = _prefs.getStringList('pinnedLinks') ?? [];
    macsUsername = _prefs.getString('macsUsername') ?? '';
    for (final s in PortalService.values) {
      _status[s] = ConnectionStatus.values[_prefs.getInt('status.${s.name}') ?? 0];
    }
  }

  void update(void Function(AppState s) change) {
    change(this);
    _prefs
      ..setBool('onboarded', onboarded)
      ..setString('name', name)
      ..setString('programme', programme)
      ..setString('campus', campusId)
      ..setBool('deadlineReminders', deadlineReminders)
      ..setBool('classReminders', classReminders)
      ..setInt('reminderMinutes', reminderMinutes)
      ..setBool('hideGrades', hideGrades)
      ..setInt('themeMode', themeMode.index)
      ..setStringList('pinnedLinks', pinnedLinks)
      ..setString('macsUsername', macsUsername);
    notifyListeners();
  }

  void togglePin(String url) => update((s) {
    s.pinnedLinks = s.pinnedLinks.contains(url) ? (s.pinnedLinks.toList()..remove(url)) : [...s.pinnedLinks, url];
  });

  // ---- Service sign-ins ----
  ConnectionStatus status(PortalService s) => _status[s] ?? ConnectionStatus.signedOut;

  void setStatus(PortalService s, ConnectionStatus value) {
    if (_status[s] == value) return;
    _status[s] = value;
    _prefs.setInt('status.${s.name}', value.index);
    notifyListeners();
  }

  Future<void> signOut(PortalService s) async {
    await s.signOut();
    if (s == PortalService.canvas) {
      courses = [];
      upcoming = [];
      canvasAnnouncements = [];
    }
    if (s == PortalService.timetable) await setTimetable(const [], synced: null);
    setStatus(s, ConnectionStatus.signedOut);
  }

  Future<void> eraseEverything() async {
    for (final s in PortalService.values) {
      await s.signOut();
    }
    await reminders?.cancelAll();
    await _prefs.clear();
    courses = [];
    upcoming = [];
    canvasAnnouncements = [];
    _read();
    notifyListeners();
  }

  // ---- Timetable and class reminders ----
  List<ClassSession> sessions = [];
  DateTime? timetableSynced;
  bool timetableSyncing = false;
  String? timetableError;

  /// How many reminders are waiting on the phone, after the last reschedule.
  int remindersScheduled = 0;

  List<ClassSession> _readSessions() {
    final raw = _prefs.getString('timetable');
    if (raw == null) return [];
    try {
      return [for (final j in jsonDecode(raw) as List) ClassSession.fromJson(j as Map<String, dynamic>)];
    } catch (_) {
      return [];
    }
  }

  /// The class happening now, or the next one.
  ClassSession? nextClass([DateTime? now]) {
    final t = now ?? DateTime.now();
    for (final s in sessions) {
      if (!s.nonTeaching && s.end.isAfter(t)) return s;
    }
    return null;
  }

  List<ClassSession> sessionsOn(DateTime day) => [
    for (final s in sessions)
      if (s.start.year == day.year && s.start.month == day.month && s.start.day == day.day) s,
  ];

  /// Saves a freshly synced timetable and resets its reminders.
  Future<void> setTimetable(List<ClassSession> list, {DateTime? synced}) async {
    sessions = list;
    timetableSynced = synced;
    await _prefs.setString('timetable', jsonEncode([for (final s in list) s.toJson()]));
    if (synced == null) {
      await _prefs.remove('timetableSynced');
    } else {
      await _prefs.setString('timetableSynced', synced.toIso8601String());
    }
    notifyListeners();
    await rescheduleReminders();
  }

  /// Syncs in the background. Skipped when synced in the last [maxAge],
  /// unless [force]. Needs the student to have signed in once.
  Future<void> syncTimetable({bool force = false, Duration maxAge = const Duration(hours: 12)}) async {
    final sync = timetableSync;
    if (sync == null || timetableSyncing || status(PortalService.timetable) == ConnectionStatus.signedOut) return;
    final last = timetableSynced;
    if (!force && last != null && DateTime.now().difference(last) < maxAge) return;
    timetableSyncing = true;
    timetableError = null;
    notifyListeners();
    try {
      final list = await sync();
      await setTimetable(list, synced: DateTime.now());
      setStatus(PortalService.timetable, ConnectionStatus.connected);
    } on SyncNeedsSignIn {
      setStatus(PortalService.timetable, ConnectionStatus.expired);
    } catch (e) {
      timetableError = e is SyncFailed
          ? e.message
          : 'Couldn\'t reach Timetable Explorer. Your saved timetable is still used.';
    } finally {
      timetableSyncing = false;
      notifyListeners();
    }
  }

  /// Turns reminders on or off, or changes how early they come.
  Future<void> setReminders({bool? enabled, int? minutes}) async {
    update((s) {
      if (enabled != null) s.classReminders = enabled;
      if (minutes != null) s.reminderMinutes = minutes;
    });
    await rescheduleReminders();
  }

  Future<void> _rescheduling = Future.value();

  /// Replaces the phone's reminders from [sessions]. Calls run one at a time,
  /// so two overlapping reschedules can't leave a half-built set.
  Future<void> rescheduleReminders() => _rescheduling = _rescheduling.then((_) => _reschedule());

  Future<void> _reschedule() async {
    final r = reminders;
    if (r == null) return;
    try {
      remindersScheduled = await r.reschedule(sessions, minutesBefore: reminderMinutes, enabled: classReminders);
    } catch (_) {
      remindersScheduled = 0;
    }
    notifyListeners();
  }


  // ---- Canvas data, refreshed on demand ----
  List<CanvasCourse> courses = [];
  List<CanvasAssignment> upcoming = [];
  List<Announcement> canvasAnnouncements = [];
  bool canvasLoading = false;
  String? canvasError;
  DateTime? canvasUpdated;

  CanvasCourse? courseById(String id) {
    for (final c in courses) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<void> refreshCanvas() async {
    if (status(PortalService.canvas) == ConnectionStatus.signedOut || canvasLoading) return;
    canvasLoading = true;
    canvasError = null;
    notifyListeners();
    try {
      final list = await canvasApi.courses();
      final work = <CanvasAssignment>[];
      for (final c in list) {
        // Everything not yet due, plus overdue work that hasn't been handed in.
        work.addAll(await canvasApi.assignments(c.id, bucket: 'future'));
        work.addAll(await canvasApi.assignments(c.id, bucket: 'overdue'));
      }
      final seen = <String>{};
      work.retainWhere((a) => seen.add('${a.courseId}/${a.id}'));
      work.sort((a, b) => (a.dueAt ?? DateTime(9999)).compareTo(b.dueAt ?? DateTime(9999)));
      courses = list;
      upcoming = work;
      canvasAnnouncements = await canvasApi.announcements(list);
      canvasUpdated = DateTime.now();
      setStatus(PortalService.canvas, ConnectionStatus.connected);
    } on CanvasSessionExpired {
      setStatus(PortalService.canvas, ConnectionStatus.expired);
    } catch (e) {
      canvasError = 'Couldn\'t reach Canvas. Check your connection and try again.';
    } finally {
      canvasLoading = false;
      notifyListeners();
    }
  }

  // ---- Campus and teaching week ----
  List<Campus> campuses = [];

  Future<void> loadCampuses() async {
    campuses = await content.campuses();
    notifyListeners();
  }

  Campus? get campus {
    for (final c in campuses) {
      if (c.id == campusId) return c;
    }
    return null;
  }

  String get campusName => campus?.name ?? campusId[0].toUpperCase() + campusId.substring(1);

  /// "Week 4 · Semester 1", or null when the campus has no term dates yet.
  String? teachingWeek([DateTime? now]) {
    final today = now ?? DateTime.now();
    for (final s in campus?.semesters ?? const <Semester>[]) {
      final days = today.difference(s.start).inDays;
      final week = days ~/ 7 + 1;
      if (days >= 0 && week <= s.weeks) return 'Week $week · ${s.name}';
    }
    return null;
  }
}

/// Makes [AppState] available to every screen.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Read without rebuilding when the state changes (for button handlers).
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
