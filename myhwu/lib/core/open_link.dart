import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens a web address in the phone's browser (or the app that handles it).
Future<void> openUrl(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) {
    _snack(context, 'Couldn\'t open $url');
  }
}

/// Tries an app's own link (msteams://) first, then the website.
Future<void> openAppOrWeb(BuildContext context, {required String app, required String web}) async {
  final opened = await launchUrl(
    Uri.parse(app),
    mode: LaunchMode.externalNonBrowserApplication,
  ).catchError((_) => false);
  if (!opened && context.mounted) await openUrl(context, web);
}

Future<void> emailTo(BuildContext context, String address) async {
  final ok = await launchUrl(Uri(scheme: 'mailto', path: address)).catchError((_) => false);
  if (!ok && context.mounted) await copyText(context, address, label: 'No email app found. Address copied');
}

Future<void> copyText(BuildContext context, String text, {String label = 'Copied'}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) _snack(context, label);
}

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
