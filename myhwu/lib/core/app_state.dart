import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/content_repository.dart';
import '../data/models.dart';
import '../services/canvas_api.dart';
import '../services/portal_service.dart';

/// Everything the app remembers, kept on this phone only.
class AppState extends ChangeNotifier {
  AppState(this._prefs, {ContentRepository? content, CanvasApi? canvas})
    : content = content ?? ContentRepository(),
      canvasApi = canvas ?? CanvasApi() {
    _read();
  }

  static Future<AppState> load() async => AppState(await SharedPreferences.getInstance());

  final SharedPreferences _prefs;
  final ContentRepository content;
  final CanvasApi canvasApi;

  // ---- Profile and settings ----
  bool onboarded = false;
  String name = '';
  String programme = '';
  String campusId = 'edinburgh';
  bool deadlineReminders = true;
  bool classReminders = true;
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
    setStatus(s, ConnectionStatus.signedOut);
  }

  Future<void> eraseEverything() async {
    for (final s in PortalService.values) {
      await s.signOut();
    }
    await _prefs.clear();
    courses = [];
    upcoming = [];
    canvasAnnouncements = [];
    _read();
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
