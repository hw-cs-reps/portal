import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/app_state.dart';
import 'core/platform.dart';
import 'services/mark_watch.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = await AppState.load();
  state.loadCampuses();
  state.refreshCanvas();
  // Re-plan reminders from the saved timetable first, so they're right even
  // offline, then try to pick up any changes.
  state.rescheduleReminders().then((_) => state.syncTimetable());
  state.syncSelfService();
  // Background check for new marks (a few times a day, when the phone allows).
  scheduleMarkChecks(state.markAlerts);
  // Computers have no background refresh, so while MyHWU is open it checks
  // Canvas every 30 minutes (new marks, deadlines) and the timetable hourly.
  if (Device.isDesktop) {
    var ticks = 0;
    Timer.periodic(const Duration(minutes: 30), (_) {
      state.refreshCanvas();
      state.refreshGrades(force: true);
      if ((++ticks).isEven) state.syncTimetable(maxAge: const Duration(minutes: 55));
      state.syncSelfService();
    });
  }
  runApp(MyHwuApp(state: state));
}
