import 'dart:io';

import 'package:flutter/foundation.dart';

/// What this device can do, in one place, so screens don't each guess.
///
/// MyHWU runs on Android and iOS phones and on Windows and Linux computers.
/// Some features rely on phone-only parts of the system (home screen
/// widgets, background refresh, the phone calendar); on a computer they're
/// either hidden or done another way.
class Device {
  const Device._();

  /// Tests set this to try the desktop or phone version. Widget tests run on
  /// a computer, so by default they get the phone version.
  @visibleForTesting
  static bool? debugDesktop;

  @visibleForTesting
  static bool? debugLinux;

  static bool get _inTest => !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  /// A Windows, Linux or Mac computer.
  static bool get isDesktop =>
      debugDesktop ?? (!kIsWeb && !_inTest && (Platform.isWindows || Platform.isLinux || Platform.isMacOS));

  static bool get isMobile => !isDesktop;

  static bool get _linux => debugLinux ?? (isDesktop && !kIsWeb && Platform.isLinux);

  /// Home screen widget (Android, and iOS after the Xcode setup).
  static bool get homeWidget => isMobile;

  /// Checks for new marks while the app is closed. Computers check while
  /// MyHWU is open instead.
  static bool get backgroundChecks => isMobile;

  /// A "MyHWU timetable" calendar kept in sync on the device. Computers
  /// export an .ics file instead.
  static bool get deviceCalendar => isMobile;

  /// The system can deliver a reminder at a set time even if MyHWU is closed.
  /// Linux can't, so reminders there show only while MyHWU is running.
  static bool get scheduledNotifications => !_linux;

  /// The share sheet can take files (Linux only shares text).
  static bool get shareFiles => !_linux;

  /// Files open with open_filex on phones and the system's default app on
  /// computers.
  static bool get openFilesDirectly => isDesktop;
}
