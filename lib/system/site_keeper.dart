import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../saver/saver.dart';

/// Signing in at sites, and keeping the video saver new.
abstract interface class SiteKeeper {
  /// The sites in the list, and others where somebody signed in.
  List<Site> get sites;
  bool signedIn(Site s);
  Future<void> signOut(Site s);

  /// Tells when somebody signed in or out.
  Stream<void> get changes;

  /// True on Linux: yfme reads the sign-in from a browser the person picks, and opens no page itself.
  bool get overBrowser;
  String? get browser;
  Future<void> pickBrowser(String? id);

  /// The site's own page. [onHost] gives the site that shows; [onDone] comes once the sign-in worked and is kept.
  Widget page(
    Site s, {
    required ValueChanged<String> onHost,
    required VoidCallback onDone,
    required Key key,
  });

  /// Takes the sign-in from the page as it is now, for a site that yfme does not know. False when there is none.
  Future<bool> take(Site s);

  DateTime? get checked;
  Future<UpdateAnswer> check();
}

/// Null until the saver runs. The app overrides it: `siteKeeperProvider.overrideWithValue(SaverSites(saver))`.
final siteKeeperProvider = Provider<SiteKeeper?>((ref) => null);

class SaverSites implements SiteKeeper {
  SaverSites(this.saver);
  final Saver saver;

  SignIns get _ins => saver.signIns;

  @override
  List<Site> get sites => _ins.sites;
  @override
  bool signedIn(Site s) => _ins.signedIn(s);
  @override
  Stream<void> get changes => _ins.changes;
  @override
  bool get overBrowser => SignIns.overBrowser;
  @override
  String? get browser => _ins.browser;
  @override
  Future<void> pickBrowser(String? id) => _ins.pickBrowser(id);
  @override
  DateTime? get checked => saver.updates.checked;
  @override
  Future<UpdateAnswer> check() => saver.updates.check();

  @override
  Future<void> signOut(Site s) async {
    await _ins.signOut(s);
    await _forget(s);
  }

  @override
  Widget page(
    Site s, {
    required ValueChanged<String> onHost,
    required VoidCallback onDone,
    required Key key,
  }) => _SitePage(key: key, site: s, keeper: this, onHost: onHost, onDone: onDone);

  @override
  Future<bool> take(Site s) async {
    final cookies = await _cookies(s);
    if (cookies.isEmpty) return false;
    await _ins.keep(s, cookies);
    await _forget(s);
    return true;
  }

  /// Looks whether signing in worked, and keeps it then.
  Future<bool> look(Site s) async {
    final cookies = await _cookies(s);
    if (!_ins.worked(s, cookies)) return false;
    await _ins.keep(s, cookies);
    await _forget(s);
    return true;
  }

  Future<List<SiteCookie>> _cookies(Site s) async {
    final out = <String, SiteCookie>{};
    for (final at in _ins.addresses(s)) {
      final got = await CookieManager.instance().getCookies(url: WebUri.uri(at));
      for (final c in got) {
        out['${c.domain}|${c.path}|${c.name}'] = SiteCookie(
          name: c.name,
          value: '${c.value ?? ''}',
          domain: c.domain ?? '',
          path: c.path ?? '/',
          secure: c.isSecure ?? true,
          expires: c.expiresDate == null || c.expiresDate! <= 0
              ? null
              : DateTime.fromMillisecondsSinceEpoch(c.expiresDate!),
        );
      }
    }
    return out.values.toList();
  }

  /// The web view keeps nothing of it: one place is enough.
  Future<void> _forget(Site s) async {
    if (overBrowser) return;
    try {
      for (final at in _ins.addresses(s)) {
        await CookieManager.instance().deleteCookies(url: WebUri.uri(at));
        await CookieManager.instance().deleteCookies(url: WebUri.uri(at), domain: '.${at.host}');
      }
    } on Object catch (e) {
      Log.error('sites: the web view kept its cookies', e);
    }
  }
}

class _SitePage extends StatefulWidget {
  const _SitePage({
    super.key,
    required this.site,
    required this.keeper,
    required this.onHost,
    required this.onDone,
  });
  final Site site;
  final SaverSites keeper;
  final ValueChanged<String> onHost;
  final VoidCallback onDone;

  @override
  State<_SitePage> createState() => _SitePageState();
}

class _SitePageState extends State<_SitePage> {
  bool _busy = false;
  bool _done = false;

  Future<void> _look(WebUri? at) async {
    if (!mounted) return;
    if (at != null && at.host.isNotEmpty) widget.onHost(at.host);
    // Without a known proof the person says when they are done.
    if (_busy || _done || widget.site.proof.isEmpty) return;
    _busy = true;
    try {
      if (await widget.keeper.look(widget.site) && mounted) {
        _done = true;
        widget.onDone();
      }
    } on Object catch (e) {
      Log.error('sites: the sign-in was not kept', e);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => InAppWebView(
    initialUrlRequest: URLRequest(url: WebUri.uri(widget.site.start)),
    initialSettings: InAppWebViewSettings(
      javaScriptCanOpenWindowsAutomatically: false,
      mediaPlaybackRequiresUserGesture: true,
      saveFormData: false,
      useShouldOverrideUrlLoading: true,
      isInspectable: false,
    ),
    // Only web pages: a site may not open its own app from here.
    shouldOverrideUrlLoading: (_, action) async =>
        const {'https', 'http', 'about', 'blob', 'data'}.contains(action.request.url?.scheme)
        ? NavigationActionPolicy.ALLOW
        : NavigationActionPolicy.CANCEL,
    onLoadStop: (_, at) => _look(at),
    // Many sites sign in without loading a new page.
    onUpdateVisitedHistory: (_, at, _) => _look(at),
  );
}
