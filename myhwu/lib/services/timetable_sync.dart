import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../data/timetable.dart';

/// Gets the student's classes from Timetable Explorer.
///
/// Timetable Explorer is a web app that signs in with Microsoft and then asks
/// its own data service for the student's classes. MyHWU opens its timetable
/// page in the in-app browser and keeps a copy of the class list the page
/// receives. The script below runs only on timetableexplorer.hw.ac.uk (never
/// on the Microsoft sign-in page), touches no tokens or passwords, and only
/// reads the two responses that hold the student's classes.
class TimetableSync {
  static const host = 'timetableexplorer.hw.ac.uk';
  static const origin = 'https://$host';
  static const dashboardUrl = '$origin/timetable-dashboard';
  static const handlerName = 'myhwuTimetable';

  /// The two lists the timetable page loads: regular classes and one-offs.
  static const lists = ['activities', 'ad-hoc'];

  static final captureScript = UserScript(
    groupName: 'myhwu-timetable',
    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
    allowedOriginRules: {origin},
    source:
        '''
(function () {
  if (location.hostname !== '$host' || window.__myhwuTimetable) return;
  window.__myhwuTimetable = true;
  var API = 'https://timetableexplorer-api.hw.ac.uk/activity/';
  var WANT = {'activities': true, 'ad-hoc': true};
  var open = XMLHttpRequest.prototype.open;
  var send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (method, url) {
    this.__myhwuUrl = String(url);
    return open.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function () {
    var xhr = this, url = xhr.__myhwuUrl || '';
    if (url.indexOf(API) === 0) {
      var name = url.slice(API.length).split('?')[0];
      if (WANT[name]) {
        xhr.addEventListener('loadend', function () {
          try {
            var body = (xhr.responseType === '' || xhr.responseType === 'text')
              ? xhr.responseText : JSON.stringify(xhr.response);
            window.flutter_inappwebview.callHandler('$handlerName', name, xhr.status, body);
          } catch (e) {}
        });
      }
    }
    return send.apply(this, arguments);
  };
})();
''',
  );

  /// Runs the timetable page out of sight. Works while the student's Microsoft
  /// session on this phone is still valid; otherwise [SyncNeedsSignIn].
  static Future<List<ClassSession>> syncInBackground({Duration timeout = const Duration(seconds: 45)}) async {
    final capture = TimetableCapture();
    String lastHost = '';
    final view = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(dashboardUrl)),
      initialUserScripts: UnmodifiableListView([captureScript]),
      initialSettings: InAppWebViewSettings(javaScriptEnabled: true, thirdPartyCookiesEnabled: true),
      onWebViewCreated: capture.attach,
      onLoadStop: (c, url) => lastHost = url?.host ?? lastHost,
    );
    try {
      await view.run();
      return await capture.result.timeout(timeout);
    } on TimeoutException {
      // Stuck on the Microsoft page means it wants the student to sign in.
      if (lastHost != host) throw SyncNeedsSignIn();
      throw SyncFailed('Timetable Explorer didn\'t send your timetable in time.');
    } finally {
      await view.dispose();
    }
  }
}

class SyncNeedsSignIn implements Exception {}

class SyncFailed implements Exception {
  SyncFailed(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Collects the class lists from a browser showing the timetable page.
class TimetableCapture {
  final _lists = <String, List<dynamic>>{};
  final _done = Completer<List<ClassSession>>();
  Timer? _adHocGrace;

  Future<List<ClassSession>> get result => _done.future;

  void attach(InAppWebViewController controller) {
    controller.addJavaScriptHandler(handlerName: TimetableSync.handlerName, callback: _onData);
  }

  dynamic _onData(JavaScriptHandlerFunctionData data) {
    // Only accept messages from Timetable Explorer's own page.
    final from = data.requestUrl.host.isNotEmpty ? data.requestUrl.host : data.origin.host;
    // (The script itself only runs on that site; an empty host means the
    // platform did not report one, which is not a reason to drop the data.)
    if (from.isNotEmpty && from != TimetableSync.host) return null;
    if (data.args.length < 3) return null;
    receive('${data.args[0]}', data.args[1] is num ? (data.args[1] as num).toInt() : 0, '${data.args[2]}');
    return null;
  }

  /// Handles one response. Public so tests can feed it.
  void receive(String list, int status, String body) {
    if (_done.isCompleted || !TimetableSync.lists.contains(list)) return;
    if (status == 401 || status == 403) {
      _done.completeError(SyncNeedsSignIn());
      return;
    }
    if (status != 200) {
      // One-offs are optional; regular classes are not.
      if (list == 'activities') _done.completeError(SyncFailed('Timetable Explorer returned $status.'));
      if (list == 'ad-hoc') _lists[list] = const [];
      _maybeFinish();
      return;
    }
    try {
      final decoded = jsonDecode(body);
      if (decoded is! List) throw const FormatException('not a list');
      _lists[list] = decoded;
    } on FormatException {
      if (list == 'activities') {
        _done.completeError(SyncFailed('Timetable Explorer sent something MyHWU couldn\'t read.'));
        return;
      }
      _lists[list] = const [];
    }
    _maybeFinish();
  }

  void _maybeFinish() {
    if (_done.isCompleted || !_lists.containsKey('activities')) return;
    if (_lists.containsKey('ad-hoc')) {
      _finish();
    } else {
      // The page asks for both at once; give one-offs a moment to arrive.
      _adHocGrace ??= Timer(const Duration(seconds: 4), _finish);
    }
  }

  void _finish() {
    if (_done.isCompleted) return;
    _adHocGrace?.cancel();
    _done.complete(parseActivities([...?_lists['activities'], ...?_lists['ad-hoc']]));
  }
}
