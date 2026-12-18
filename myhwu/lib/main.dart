import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = await AppState.load();
  state.loadCampuses();
  state.refreshCanvas();
  // Re-plan reminders from the saved timetable first, so they're right even
  // offline, then try to pick up any changes.
  state.rescheduleReminders().then((_) => state.syncTimetable());
  runApp(MyHwuApp(state: state));
}
