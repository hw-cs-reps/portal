import 'dart:collection';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../data/timetable.dart';
import '../services/portal_service.dart';
import '../services/timetable_sync.dart';

/// The official sign-in page, shown as-is in an in-app browser.
///
/// The app never reads or fills in the sign-in page. For Canvas and Self
/// Service it only watches the address. For the timetable it also keeps the
/// class list Timetable Explorer's own page receives (see TimetableSync);
/// that script runs only on timetableexplorer.hw.ac.uk.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.service, this.browseOnly = false, this.startUrl});

  String get firstUrl {
    final u = Uri.tryParse(startUrl ?? '');
    return u != null && u.scheme == 'https' && u.host == service.host ? u.toString() : service.loginUrl;
  }

  final PortalService service;

  /// Just show the official site (signed in), without closing on success.
  final bool browseOnly;

  /// A page on the service to open instead of its home page (browse only).
  /// Ignored unless it's on the service's own site.
  final String? startUrl;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  String _host = '';
  bool _passedLogin = false;
  bool _done = false;
  double _progress = 0;
  TimetableCapture? _capture;

  bool get _isTimetable => widget.service == PortalService.timetable;

  @override
  void initState() {
    super.initState();
    if (_isTimetable) {
      _capture = TimetableCapture();
      _capture!.result.then(_onTimetable, onError: _onTimetableError);
    }
  }

  Future<void> _onTimetable(List<ClassSession> list) async {
    if (!mounted) return;
    final state = AppScope.read(context);
    await state.setTimetable(list, synced: DateTime.now());
    state.setStatus(PortalService.timetable, ConnectionStatus.connected);
    if (!mounted || widget.browseOnly) return;
    _done = true;
    final classes = list.where((s) => !s.nonTeaching).length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          classes == 0 ? 'Signed in, but your timetable has no classes yet' : 'Timetable synced: $classes classes',
        ),
      ),
    );
    context.pop();
  }

  void _onTimetableError(Object e) {
    if (!mounted || e is SyncNeedsSignIn) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
  }

  void _onUrl(WebUri? url) {
    if (url == null || _done) return;
    setState(() => _host = url.host);
    if (url.host == PortalService.microsoftLoginHost) _passedLogin = true;
    if (widget.service.isSignedInUrl(url, passedLogin: _passedLogin)) {
      if (widget.browseOnly) {
        AppScope.read(context).setStatus(widget.service, ConnectionStatus.connected);
        return;
      }
      _markSignedIn();
    }
  }

  void _markSignedIn() {
    _done = true;
    final state = AppScope.read(context);
    state.setStatus(widget.service, ConnectionStatus.connected);
    if (widget.service == PortalService.canvas) state.refreshCanvas();
    if (widget.service == PortalService.selfService) state.syncSelfService(force: true);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Signed in to ${widget.service.title}')));
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => context.pop()),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.browseOnly ? widget.service.title : 'Sign in to ${widget.service.title}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            Row(
              children: [
                const Icon(Icons.lock, size: 13),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(_host, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ],
        ),
        actions: [
          // For sites that don't redirect when you're already signed in.
          // Also on any other Heriot-Watt page once Microsoft's sign-in is
          // done, in case a site moves to a new address after login.
          if (!widget.browseOnly &&
              !_isTimetable &&
              (_host == widget.service.host || (_passedLogin && _host.endsWith('.hw.ac.uk'))))
            TextButton(onPressed: _markSignedIn, child: const Text('I\'m signed in')),
        ],
        bottom: _progress < 1
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(value: _progress),
              )
            : null,
      ),
      body: Column(
        children: [
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(widget.firstUrl)),
              initialUserScripts: _isTimetable ? UnmodifiableListView([TimetableSync.captureScript]) : null,
              onWebViewCreated: (c) => _capture?.attach(c),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                thirdPartyCookiesEnabled: true,
                sharedCookiesEnabled: true,
              ),
              onLoadStart: (c, url) => _onUrl(url),
              onLoadStop: (c, url) => _onUrl(url),
              onUpdateVisitedHistory: (c, url, _) => _onUrl(url),
              onProgressChanged: (c, p) => setState(() => _progress = p / 100),
            ),
          ),
          if (!widget.browseOnly)
            Material(
              color: scheme.primaryContainer,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      Icon(Icons.verified_user_outlined, color: scheme.onPrimaryContainer),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'This is the real sign-in page. MyHWU never sees your password.',
                          style: TextStyle(color: scheme.onPrimaryContainer, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
