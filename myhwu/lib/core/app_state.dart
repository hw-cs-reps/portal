import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/content_repository.dart';
import '../data/models.dart';
import '../data/grade_calc.dart';
import '../data/paper_exams.dart';
import '../data/timetable.dart';
import '../services/ai.dart';
import 'platform.dart';
import '../services/calendar_sync.dart';
import '../services/canvas_api.dart';
import '../services/mark_watch.dart';
import '../services/materials.dart';
import '../services/portal_service.dart';
import '../services/reminders.dart';
import '../services/self_service.dart';
import '../services/timetable_sync.dart';
import '../services/widget_data.dart';

/// Everything the app remembers, kept on this phone only.
class AppState extends ChangeNotifier {
  AppState(
    this._prefs, {
    ContentRepository? content,
    CanvasApi? canvas,
    this.reminders,
    this.timetableSync,
    this.calendar,
    this.selfServiceFetch,
  }) : content = content ?? ContentRepository(),
       canvasApi = canvas ?? CanvasApi() {
    _read();
  }

  static Future<AppState> load() async => AppState(
    await SharedPreferences.getInstance(),
    reminders: ReminderService(),
    timetableSync: TimetableSync.syncInBackground,
    selfServiceFetch: SelfServiceSync.fetch,
    // Computers have no device calendar to sync; they export an .ics file.
    calendar: Device.deviceCalendar ? CalendarSync() : null,
  );

  final SharedPreferences _prefs;
  final ContentRepository content;
  final CanvasApi canvasApi;

  /// Course files saved on this phone.
  final MaterialStore materials = MaterialStore();

  /// Null in tests, where there is no phone to notify.
  final ReminderService? reminders;

  /// Copies the timetable into the phone's calendar. Null in tests.
  final CalendarSync? calendar;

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
  bool calendarSync = false;
  bool markAlerts = true;
  List<int> deadlineLeads = defaultDeadlineLeads;
  bool hideGrades = false;

  // Study helper (Settings → Study helper). The AI is the student's own:
  // "account" mode hands the materials to their app or website; "key" mode
  // chats in MyHWU with their own API key, kept in [aiKeys].
  AiProvider aiProvider = AiProvider.claude;
  bool aiUseKey = false;
  Map<String, String> aiModels = {};
  final AiKeys aiKeys = AiKeys();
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
    calendarSync = _prefs.getBool('calendarSync') ?? false;
    markAlerts = _prefs.getBool('markAlerts') ?? true;
    deadlineLeads = [
      for (final v in _prefs.getStringList('deadlineLeads') ?? [for (final m in defaultDeadlineLeads) '$m'])
        ?int.tryParse(v),
    ];
    sessions = _readSessions();
    groupSelection = _readGroups();
    _visible = null;
    final synced = _prefs.getString('timetableSynced');
    timetableSynced = synced == null ? null : DateTime.tryParse(synced);
    hideGrades = _prefs.getBool('hideGrades') ?? false;
    aiProvider = AiProvider.values.firstWhere(
      (p) => p.name == _prefs.getString('aiProvider'),
      orElse: () => AiProvider.claude,
    );
    aiUseKey = (_prefs.getBool('aiUseKey') ?? false) && aiProvider.apiKeys;
    aiModels = {for (final p in AiProvider.values) p.name: ?_prefs.getString('aiModel.${p.name}')};
    themeMode = ThemeMode.values[_prefs.getInt('themeMode') ?? 0];
    pinnedLinks = _prefs.getStringList('pinnedLinks') ?? [];
    macsUsername = _prefs.getString('macsUsername') ?? '';
    markFixes = _readMarkFixes();
    paperExams = _readPaperExams();
    selfService = _readSelfService();
    // Earlier versions could save a title ("Mr") as the first name.
    if (isTitle(name)) name = firstNameFrom(selfService?.profile ?? const {}) ?? '';
    _corrected = null;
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
      ..setBool('calendarSync', calendarSync)
      ..setBool('markAlerts', markAlerts)
      ..setStringList('deadlineLeads', [for (final m in deadlineLeads) '$m'])
      ..setBool('hideGrades', hideGrades)
      ..setString('aiProvider', aiProvider.name)
      ..setBool('aiUseKey', aiUseKey)
      ..setInt('themeMode', themeMode.index)
      ..setStringList('pinnedLinks', pinnedLinks)
      ..setString('macsUsername', macsUsername);
    notifyListeners();
  }

  /// For small per-screen memories, like recent searches.
  SharedPreferences get prefs => _prefs;

  void setAiModel(AiProvider p, String model) {
    aiModels = {...aiModels, p.name: model};
    _prefs.setString('aiModel.${p.name}', model);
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
    await forgetData(s);
  }

  /// Removes what MyHWU kept from a service, after signing out of it.
  Future<void> forgetData(PortalService s) async {
    if (s == PortalService.canvas) {
      courses = [];
      upcoming = [];
      canvasAnnouncements = [];
      gradeGroups = {};
      gradesUpdated = null;
      _gradesTried = null;
      await clearSeenMarks(_prefs);
    }
    if (s == PortalService.timetable) await setTimetable(const [], synced: null);
    if (s == PortalService.selfService) {
      // Official results are personal: they go with the sign-in.
      selfService = null;
      await _prefs.remove('selfService');
    }
    setStatus(s, ConnectionStatus.signedOut);
  }

  Future<void> eraseEverything() async {
    if (reminders != null) await PortalService.forgetAllSignIns();
    await reminders?.cancelAll();
    if (reminders != null) {
      await scheduleMarkChecks(false);
      await aiKeys.deleteAll();
      await materials.clear();
    }
    if (calendarSync) await calendar?.remove(_prefs.getString('calendarId'));
    await _prefs.clear();
    courses = [];
    upcoming = [];
    canvasAnnouncements = [];
    gradeGroups = {};
    gradesUpdated = null;
    _gradesTried = null;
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

  /// Chosen groups per course code, as in Timetable Explorer's Group Filters.
  Map<String, List<String>> groupSelection = {};

  Map<String, List<String>> _readGroups() {
    final raw = _prefs.getString('groupSelection');
    if (raw == null) return {};
    try {
      return {
        for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': [for (final g in e.value as List) '$g'],
      };
    } catch (_) {
      return {};
    }
  }

  List<ClassSession>? _visible;

  /// The student's own timetable: [sessions] with other groups filtered out.
  /// Everything shown and every reminder uses this.
  List<ClassSession> get mySessions => _visible ??= applyGroupSelection(sessions, groupSelection);

  List<CourseGroups> get courseGroups => groupsByCourse(sessions);

  /// Number of groups chosen, for the "Group filters (n)" button.
  int get groupsChosen {
    final offered = {for (final c in courseGroups) c.courseCode: c.groups};
    var n = 0;
    groupSelection.forEach((code, groups) {
      n += groups.where((g) => offered[code]?.contains(g) ?? false).length;
    });
    return n;
  }

  Future<void> setGroups(Map<String, List<String>> chosen) async {
    groupSelection = {
      for (final e in chosen.entries)
        if (e.value.isNotEmpty) e.key: e.value.toList()..sort(),
    };
    _visible = null;
    await _prefs.setString('groupSelection', jsonEncode(groupSelection));
    notifyListeners();
    await rescheduleReminders();
    await syncCalendar();
  }

  /// The class happening now, or the next one.
  ClassSession? nextClass([DateTime? now]) {
    final t = now ?? DateTime.now();
    for (final s in mySessions) {
      if (!s.nonTeaching && s.end.isAfter(t)) return s;
    }
    return null;
  }

  List<ClassSession> sessionsOn(DateTime day) => [
    for (final s in mySessions)
      if (s.start.year == day.year && s.start.month == day.month && s.start.day == day.day) s,
  ];

  /// Saves a freshly synced timetable and resets its reminders.
  Future<void> setTimetable(List<ClassSession> list, {DateTime? synced}) async {
    sessions = list;
    _visible = null;
    timetableSynced = synced;
    await _prefs.setString('timetable', jsonEncode([for (final s in list) s.toJson()]));
    if (synced == null) {
      await _prefs.remove('timetableSynced');
    } else {
      await _prefs.setString('timetableSynced', synced.toIso8601String());
    }
    notifyListeners();
    await rescheduleReminders();
    await syncCalendar();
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
  Future<void> setReminders({bool? enabled, int? minutes, bool? deadlines, List<int>? deadlineLeads}) async {
    update((s) {
      if (enabled != null) s.classReminders = enabled;
      if (minutes != null) s.reminderMinutes = minutes;
      if (deadlines != null) s.deadlineReminders = deadlines;
      if (deadlineLeads != null) s.deadlineLeads = (deadlineLeads.toSet().toList()..sort((a, b) => b - a));
    });
    await rescheduleReminders();
  }

  /// Every reminder the phone should hold right now.
  List<PlannedReminder> reminderPlan(DateTime now) => mergePlans(
    classReminders
        ? planReminders(mySessions, minutesBefore: reminderMinutes, now: now, max: maxPendingReminders)
        : const [],
    deadlineReminders
        ? planDeadlineReminders(
            upcoming,
            leadMinutes: deadlineLeads,
            now: now,
            courseNames: {for (final c in courses) c.id: c.name},
          )
        : const [],
    max: maxPendingReminders,
  );

  Future<void> _calendarRun = Future.value();
  String? calendarError;

  /// Turns copying to the phone calendar on or off. Returns an error to show,
  /// or null when it worked.
  Future<String?> setCalendarSync(bool on) async {
    final c = calendar;
    if (c == null) return 'Not available here.';
    if (!on) {
      update((s) => s.calendarSync = false);
      await (_calendarRun = _calendarRun.then((_) => c.remove(_prefs.getString('calendarId'))));
      await _prefs.remove('calendarId');
      return null;
    }
    update((s) => s.calendarSync = true);
    await syncCalendar();
    return calendarError;
  }

  /// Copies [mySessions] into the MyHWU calendar, one run at a time.
  Future<void> syncCalendar() => _calendarRun = _calendarRun.then((_) async {
    final c = calendar;
    if (c == null || !calendarSync) return;
    try {
      final id = await c.sync(mySessions, calendarId: _prefs.getString('calendarId'));
      await _prefs.setString('calendarId', id);
      calendarError = null;
    } on CalendarDenied {
      calendarError = 'Calendar access is off for MyHWU. Turn it on in your device\'s settings.';
      update((s) => s.calendarSync = false);
    } catch (e) {
      calendarError = 'Couldn\'t update your calendar. $e';
    }
    notifyListeners();
  });

  Future<void> _rescheduling = Future.value();

  /// Replaces the phone's reminders from [mySessions]. Calls run one at a time,
  /// so two overlapping reschedules can't leave a half-built set.
  Future<void> rescheduleReminders() => _rescheduling = _rescheduling.then((_) => _reschedule());

  Future<void> _reschedule() async {
    final r = reminders;
    if (r == null) return;
    try {
      remindersScheduled = await r.reschedule(reminderPlan(DateTime.now()));
      await pushToWidget(
        widgetEntries(mySessions, upcoming, now: DateTime.now(), courseNames: {for (final c in courses) c.id: c.name}),
      );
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
      // Due dates may have changed.
      rescheduleReminders();
    } on CanvasSessionExpired {
      setStatus(PortalService.canvas, ConnectionStatus.expired);
    } catch (e) {
      canvasError = 'Couldn\'t reach Canvas. Check your connection and try again.';
    } finally {
      canvasLoading = false;
      notifyListeners();
    }
  }

  // ---- Marks for each assignment, exam and quiz ----
  /// As Canvas sent them, keyed by course id. Loaded when the Grades or
  /// course screen opens. New-mark alerts work from these.
  Map<String, List<CanvasGradeGroup>> canvasGradeGroups = {};

  /// Marks the student corrected because Canvas shows them wrong:
  /// "courseId/assignmentId" -> score in points. Kept on the device only.
  Map<String, double> markFixes = {};
  Map<String, List<CanvasGradeGroup>>? _corrected;

  static String markFixKey(CanvasGrade g) => '${g.courseId}/${g.id}';

  /// Marks with the student's corrections in place. Everything the student
  /// sees (totals, "What do I need?", search) uses these.
  /// Paper exams are added in too.
  Map<String, List<CanvasGradeGroup>> get gradeGroups => _corrected ??= {
    for (final id in {...canvasGradeGroups.keys, for (final e in paperExams) e.courseId})
      id: withPaperExams([
        for (final g in canvasGradeGroups[id] ?? const <CanvasGradeGroup>[])
          g.withItems([
            for (final i in g.items)
              if (markFixes[markFixKey(i)] case final fix? when i.correctable) i.correctedTo(fix) else i,
          ]),
      ], paperExamsFor(id)),
  };

  /// Exam results the student logs because they're marked on paper, not in
  /// Canvas. Kept on the device only.
  List<PaperExam> paperExams = [];

  List<PaperExam> paperExamsFor(String courseId) => [
    for (final e in paperExams)
      if (e.courseId == courseId) e,
  ];

  List<PaperExam> _readPaperExams() {
    final raw = _prefs.getString('paperExams');
    if (raw == null) return [];
    try {
      return [for (final e in jsonDecode(raw) as List) PaperExam.fromJson(e as Map<String, dynamic>)];
    } catch (_) {
      return [];
    }
  }

  /// Adds a paper exam, or replaces the one with the same id.
  void savePaperExam(PaperExam exam) {
    final i = paperExams.indexWhere((e) => e.id == exam.id);
    i < 0 ? paperExams.add(exam) : paperExams[i] = exam;
    _savePaperExams();
  }

  void removePaperExam(String id) {
    paperExams.removeWhere((e) => e.id == id);
    _savePaperExams();
  }

  void _savePaperExams() {
    _prefs.setString('paperExams', jsonEncode([for (final e in paperExams) e.toJson()]));
    _corrected = null;
    notifyListeners();
  }

  set gradeGroups(Map<String, List<CanvasGradeGroup>> v) {
    canvasGradeGroups = v;
    _corrected = null;
  }

  Map<String, double> _readMarkFixes() {
    final raw = _prefs.getString('markFixes');
    if (raw == null) return {};
    try {
      return {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': (e.value as num).toDouble()};
    } catch (_) {
      return {};
    }
  }

  /// Corrects a mark Canvas shows wrong, or with null goes back to Canvas's.
  void setMarkFix(CanvasGrade g, double? score) {
    final key = markFixKey(g);
    if (score == null) {
      markFixes.remove(key);
    } else {
      markFixes[key] = score;
    }
    _prefs.setString('markFixes', jsonEncode(markFixes));
    _corrected = null;
    notifyListeners();
  }

  @visibleForTesting
  void debugDropSettledFixes() => _dropSettledFixes();

  /// Drops corrections Canvas has caught up with (it now shows that mark).
  void _dropSettledFixes() {
    var changed = false;
    for (final groups in canvasGradeGroups.values) {
      for (final g in groups) {
        for (final i in g.items) {
          final fix = markFixes[markFixKey(i)];
          if (fix != null && i.score != null && (i.score! - fix).abs() < 0.001) {
            markFixes.remove(markFixKey(i));
            changed = true;
          }
        }
      }
    }
    if (changed) _prefs.setString('markFixes', jsonEncode(markFixes));
  }

  /// Whether a course has marks the student corrected or logged, so its
  /// total differs from Canvas's.
  bool hasCorrections(String courseId) =>
      markFixes.keys.any((k) => k.startsWith('$courseId/')) || paperExams.any((e) => e.courseId == courseId);

  /// The course total to show: Canvas's, or worked out again from the marks
  /// (the way Canvas does) when the student corrected some.
  double? courseScore(CanvasCourse c) {
    if (!hasCorrections(c.id)) return c.score;
    final groups = gradeGroups[c.id];
    return groups == null ? c.score : (outlook(groups).current ?? c.score);
  }

  bool gradesLoading = false;
  String? gradesError;
  DateTime? gradesUpdated;
  DateTime? _gradesTried;

  /// Every marked item across courses, most recently marked first.
  List<CanvasGrade> get recentMarks {
    final all = [
      for (final groups in gradeGroups.values)
        for (final g in groups)
          for (final i in g.items)
            if (i.isGraded) i,
    ];
    all.sort((a, b) => (b.gradedAt ?? b.dueAt ?? DateTime(0)).compareTo(a.gradedAt ?? a.dueAt ?? DateTime(0)));
    return all;
  }

  /// Notifies about marks released since the last check (in the app or in
  /// the background), when the student wants that.
  Future<void> _alertNewMarks() async {
    final fresh = await takeFreshMarks(_prefs, [for (final g in canvasGradeGroups.values) ...g]);
    if (!markAlerts || fresh.isEmpty || reminders == null) return;
    for (final a in buildMarkAlerts(
      fresh,
      courseNames: {for (final c in courses) c.id: c.name},
      hideGrades: hideGrades,
    )) {
      await reminders!.showNow(id: a.id, title: a.title, body: a.body);
    }
  }

  Future<void> setMarkAlerts(bool on) async {
    update((s) => s.markAlerts = on);
    if (on) await reminders?.requestPermission();
    if (reminders != null) await scheduleMarkChecks(on);
  }

  /// Skipped when loaded in the last [maxAge], unless [force].
  Future<void> refreshGrades({bool force = false, Duration maxAge = const Duration(minutes: 10)}) async {
    if (status(PortalService.canvas) != ConnectionStatus.connected || gradesLoading) return;
    // Counts failed attempts too, so a screen asking again can't loop on errors.
    final last = _gradesTried;
    if (!force && last != null && DateTime.now().difference(last) < maxAge) return;
    _gradesTried = DateTime.now();
    if (courses.isEmpty) await refreshCanvas();
    if (courses.isEmpty) return;
    gradesLoading = true;
    gradesError = null;
    notifyListeners();
    try {
      final list = courses.toList();
      final results = await Future.wait([for (final c in list) canvasApi.gradeGroups(c.id)]);
      gradeGroups = {for (var i = 0; i < list.length; i++) list[i].id: results[i]};
      _dropSettledFixes();
      gradesUpdated = DateTime.now();
      await _alertNewMarks();
    } on CanvasSessionExpired {
      setStatus(PortalService.canvas, ConnectionStatus.expired);
    } catch (_) {
      gradesError = 'Couldn\'t load marks from Canvas. Pull down to try again.';
    } finally {
      gradesLoading = false;
      notifyListeners();
    }
  }

  // ---- Student Self Service: details and official results ----
  /// Reads Self Service in the background; null in tests.
  final Future<SelfServiceData> Function()? selfServiceFetch;
  SelfServiceData? selfService;
  bool selfServiceLoading = false;
  String? selfServiceError;

  SelfServiceData? _readSelfService() {
    final raw = _prefs.getString('selfService');
    if (raw == null) return null;
    try {
      final d = SelfServiceData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      // Saved by an earlier version, maybe with a title in the name.
      if (d.profile['name'] case final n?) d.profile['name'] = withoutTitle(n);
      return d;
    } catch (_) {
      return null;
    }
  }

  /// Whether the name, programme and campus came from Self Service.
  bool get profileFromSelfService => _prefs.getBool('profileFromSelfService') ?? false;

  /// Reads the student's details and official results from Self Service
  /// (at most once a day unless [force]) and fills in their profile.
  Future<void> syncSelfService({bool force = false, Duration maxAge = const Duration(hours: 24)}) async {
    final fetch = selfServiceFetch;
    if (fetch == null || selfServiceLoading) return;
    if (status(PortalService.selfService) != ConnectionStatus.connected) return;
    final last = selfService?.fetched;
    if (!force && last != null && DateTime.now().difference(last) < maxAge) return;
    selfServiceLoading = true;
    selfServiceError = null;
    notifyListeners();
    try {
      applySelfService(await fetch());
    } on SyncNeedsSignIn {
      setStatus(PortalService.selfService, ConnectionStatus.expired);
    } catch (e) {
      selfServiceError = 'Couldn\'t read Self Service: $e';
    } finally {
      selfServiceLoading = false;
      notifyListeners();
    }
  }

  /// Keeps what Self Service showed and fills in the profile from it, so
  /// students never type their details. Public so tests can feed it.
  void applySelfService(SelfServiceData data) {
    // A read that found nothing doesn't wipe earlier results.
    final keep = selfService;
    selfService = data.results.isEmpty && keep != null && keep.hasResults
        ? SelfServiceData(profile: data.profile, results: keep.results, fetched: data.fetched, pages: data.pages)
        : data;
    _prefs.setString('selfService', jsonEncode(selfService!.toJson()));
    final p = data.profile;
    if (p.isEmpty) return;
    final campus = matchCampus(p['campus'] ?? '');
    update((s) {
      if (firstNameFrom(p) case final n?) s.name = n;
      if (p['programme'] case final pr? when pr.isNotEmpty) s.programme = pr;
      if (campus != null) s.campusId = campus;
    });
    _prefs.setBool('profileFromSelfService', true);
  }

  /// The first name to greet the student by, never a title like "Mr".
  static String? firstNameFrom(Map<String, String> p) {
    for (final v in [p['firstName'], p['name']]) {
      final n = withoutTitle(v ?? '').split(' ').first;
      if (n.isNotEmpty) return n;
    }
    return null;
  }

  /// The name for the greeting: none while Self Service is still being
  /// read, so a half-read name never shows.
  String get greetingName => selfServiceLoading || isTitle(name) ? '' : name;

  /// Our campus id for how Self Service names a campus.
  static String? matchCampus(String text) {
    final t = text.toLowerCase();
    if (t.isEmpty) return null;
    const words = {
      'dubai': 'dubai',
      'malaysia': 'malaysia',
      'putrajaya': 'malaysia',
      'orkney': 'orkney',
      'stromness': 'orkney',
      'borders': 'borders',
      'galashiels': 'borders',
      'edinburgh': 'edinburgh',
      'riccarton': 'edinburgh',
      'online': 'online',
      'distance': 'online',
    };
    for (final e in words.entries) {
      if (t.contains(e.key)) return e.value;
    }
    return null;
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
