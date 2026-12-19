import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_state.dart';
import '../core/platform.dart';
import '../services/calendar_sync.dart';
import '../services/ics.dart';

/// Where MyHWU puts files meant for the student on a computer: their
/// Downloads folder, or the app's own folder if there isn't one.
Future<Directory> userFolder([String? sub]) async {
  final base = await getDownloadsDirectory() ?? await getApplicationSupportDirectory();
  final d = Directory(sub == null ? base.path : '${base.path}${Platform.pathSeparator}$sub');
  if (!d.existsSync()) d.createSync(recursive: true);
  return d;
}

/// Opens a file with the computer's default app for it.
Future<bool> openWithSystem(String path) => launchUrl(Uri.file(path)).catchError((_) => false);

/// Shows a folder in Explorer or the Linux file manager.
Future<bool> showFolder(String path) => launchUrl(Uri.directory(path)).catchError((_) => false);

/// Saves the timetable as an .ics file: on a computer into Downloads (then
/// opens it, which offers to import it); on a phone through the share sheet.
Future<void> exportTimetable(BuildContext context) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final box = context.findRenderObject() as RenderBox?;
  final sessions = CalendarSync.window(state.mySessions, DateTime.now());
  if (sessions.isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('Sync your timetable first.')));
    return;
  }
  final ics = buildIcs(sessions);
  if (Device.isDesktop) {
    final dir = await userFolder();
    final file = File('${dir.path}${Platform.pathSeparator}MyHWU timetable.ics');
    await file.writeAsString(ics, flush: true);
    final opened = await openWithSystem(file.path);
    messenger.showSnackBar(
      SnackBar(
        content: Text(opened ? 'Saved to ${dir.path} and opened it' : 'Saved to ${file.path}'),
        action: SnackBarAction(label: 'Show folder', onPressed: () => showFolder(dir.path)),
      ),
    );
    return;
  }
  final tmp = await getTemporaryDirectory();
  final file = File('${tmp.path}/MyHWU timetable.ics');
  await file.writeAsString(ics, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'text/calendar')],
      subject: 'MyHWU timetable',
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ),
  );
}
