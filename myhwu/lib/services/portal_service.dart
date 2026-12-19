import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// A university website the student signs in to inside the app.
///
/// MyHWU never sees the password: the student signs in on the real Microsoft
/// and Heriot-Watt pages in an in-app browser, and the browser keeps its own
/// cookies on the phone. Each service then reads data the way its website does.
enum PortalService {
  canvas(
    title: 'Canvas',
    description: 'Courses, assignments, marks, announcements',
    loginUrl: 'https://canvas.hw.ac.uk/login',
    host: 'canvas.hw.ac.uk',
  ),
  timetable(
    title: 'Timetable',
    description: 'Your classes from Timetable Explorer',
    // The timetable page itself: it signs in if needed, then loads classes.
    loginUrl: 'https://timetableexplorer.hw.ac.uk/timetable-dashboard',
    host: 'timetableexplorer.hw.ac.uk',
  ),
  selfService(
    title: 'Student Self Service',
    description: 'Official results and personal details',
    // myhwu.hw.ac.uk/ssomanager/c/SSB only forwards here now; Self Service
    // (Ellucian Banner) runs on banner.hw.ac.uk, before and after sign-in.
    loginUrl: 'https://banner.hw.ac.uk/ssomanager/c/SSB',
    host: 'banner.hw.ac.uk',
  );

  const PortalService({required this.title, required this.description, required this.loginUrl, required this.host});

  final String title;
  final String description;
  final String loginUrl;
  final String host;

  static const microsoftLoginHost = 'login.microsoftonline.com';

  /// Whether [url], reached in the sign-in browser, means the student is in.
  ///
  /// [passedLogin] is true once the browser has been through the Microsoft
  /// sign-in page during this attempt.
  bool isSignedInUrl(Uri url, {required bool passedLogin}) {
    if (url.host != host) return false;
    switch (this) {
      case PortalService.canvas:
        // Canvas shows /login/... until the session exists.
        return !url.path.startsWith('/login');
      case PortalService.timetable:
        // Signed in only once the class list has actually arrived
        // (see TimetableCapture), not when an address is reached.
        return false;
      case PortalService.selfService:
        // These land on their own host before and after login, so only count
        // it once the Microsoft page has been passed.
        return passedLogin;
    }
  }

  /// Cookies the in-app browser holds for this service.
  Future<List<Cookie>> cookies() => CookieManager.instance().getCookies(url: WebUri('https://$host/'));

  Future<String> cookieHeader() async => (await cookies()).map((c) => '${c.name}=${c.value}').join('; ');

  /// Forget this service's login on this device. The Microsoft sign-in
  /// stays, so signing back in is quick; see [forgetAllSignIns].
  Future<void> signOut() => CookieManager.instance().deleteCookies(url: WebUri('https://$host/'));

  /// Removes everything the in-app browser keeps: every cookie (the
  /// Microsoft sign-in included), saved site data and the cache. Without
  /// this, the next person on a shared computer could sign straight back in.
  static Future<void> forgetAllSignIns() async {
    Future<void> attempt(Future<void> Function() f) async {
      try {
        await f();
      } catch (_) {
        // Not every platform supports every kind of clearing.
      }
    }

    await attempt(() => CookieManager.instance().deleteAllCookies());
    await attempt(() => WebStorageManager.instance().deleteAllData());
    await attempt(() => InAppWebViewController.clearAllCache());
  }
}

enum ConnectionStatus { signedOut, connected, expired }
