import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = await AppState.load();
  state.loadCampuses();
  state.refreshCanvas();
  runApp(MyHwuApp(state: state));
}
