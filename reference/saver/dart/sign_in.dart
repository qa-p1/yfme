import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app/theme.dart';
import '../core/cookies.dart';
import '../core/extractor.dart';
import '../core/prefs.dart';
import '../core/resolver.dart';
import 'icons.dart';
import 'kit.dart';

/// Ask the user to sign in to the site behind `url`. Returns true once yfdm
/// has a sign-in to try with.
Future<bool> signInFor(
  BuildContext context,
  String url, {
  required SignIns signIns,
  required Prefs prefs,
}) async {
  if (SignIns.inAppBrowser) {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _SignInPage(url: url, signIns: signIns),
      ),
    );
    if (ok == true) Extractor.instance.cookieFile = signIns.cookieFile;
    return ok == true;
  }
  final browser = await showDialog<String>(
    context: context,
    builder: (_) => _BrowserPicker(host: hostLabel(url)),
  );
  if (browser == null) return false;
  prefs.setBrowser(browser);
  signIns.browser = browser;
  Extractor.instance.browser = browser;
  return true;
}

class _SignInPage extends StatefulWidget {
  const _SignInPage({required this.url, required this.signIns});
  final String url;
  final SignIns signIns;

  @override
  State<_SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<_SignInPage> {
  late final WebViewController _web;
  double _progress = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) => setState(() => _progress = p / 100),
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  Future<void> _done() async {
    setState(() => _saving = true);
    final n = await widget.signIns.captureFrom(widget.url).catchError((_) => 0);
    if (!mounted) return;
    Navigator.of(context).pop(n > 0);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return Scaffold(
      backgroundColor: p.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  RoundIconButton(
                    icon: PhosphorIconsRegular.x,
                    tooltip: 'Close',
                    onTap: () => Navigator.of(context).pop(false),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Sign in, then tap Done',
                          style: Type.bodyStrong.copyWith(color: p.ink),
                        ),
                        Text(
                          hostLabel(widget.url),
                          style: Type.caption.copyWith(color: p.inkSoft),
                        ),
                      ],
                    ),
                  ),
                  Press(
                    onTap: _saving ? null : _done,
                    radius: 14,
                    color: p.accent,
                    semanticLabel: 'Done',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 11,
                      ),
                      child: Text(
                        _saving ? 'Saving' : 'Done',
                        style: Type.bodyStrong.copyWith(color: p.onAccent),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            AnimatedOpacity(
              opacity: _progress < 1 ? 1 : 0,
              duration: const Duration(milliseconds: 300),
              child: LinearProgressIndicator(
                value: _progress,
                minHeight: 2,
                color: p.accent,
                backgroundColor: Colors.transparent,
              ),
            ),
            Expanded(child: WebViewWidget(controller: _web)),
          ],
        ),
      ),
    );
  }
}

class _BrowserPicker extends StatelessWidget {
  const _BrowserPicker({required this.host});
  final String host;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final browsers = [
      ('firefox', 'Firefox'),
      ('chrome', 'Chrome'),
      ('edge', 'Edge'),
      ('brave', 'Brave'),
      if (Platform.isMacOS) ('safari', 'Safari'),
      ('opera', 'Opera'),
      ('vivaldi', 'Vivaldi'),
      if (Platform.isLinux) ('chromium', 'Chromium'),
    ];
    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Which browser are you signed in with?',
                style: Type.title.copyWith(color: p.ink),
              ),
              const SizedBox(height: 6),
              Text(
                'yfdm uses that browser\'s sign-in for $host and similar sites. Close the browser first if it\'s Chrome or Edge.',
                style: Type.caption.copyWith(color: p.inkSoft),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (id, name) in browsers)
                    Press(
                      onTap: () => Navigator.of(context).pop(id),
                      radius: 14,
                      color: p.raised,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Text(
                          name,
                          style: Type.bodyStrong.copyWith(color: p.ink),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
