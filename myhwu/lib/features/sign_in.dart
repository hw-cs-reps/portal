import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../services/portal_service.dart';

/// The official sign-in page, shown as-is in an in-app browser.
///
/// The app does not inject scripts or read the page. It only watches the
/// address: once the browser reaches the service, the student is signed in,
/// and the browser's cookies stay on the phone for later reads.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.service, this.browseOnly = false});

  final PortalService service;

  /// Just show the official site (signed in), without closing on success.
  final bool browseOnly;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  String _host = '';
  bool _passedLogin = false;
  bool _done = false;
  double _progress = 0;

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
    {
      _done = true;
      final state = AppScope.read(context);
      state.setStatus(widget.service, ConnectionStatus.connected);
      if (widget.service == PortalService.canvas) state.refreshCanvas();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Signed in to ${widget.service.title}')));
      context.pop();
    }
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
          if (!widget.browseOnly && _host == widget.service.host)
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
              initialUrlRequest: URLRequest(url: WebUri(widget.service.loginUrl)),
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
