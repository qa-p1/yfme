import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../saver/saver.dart';
import '../system/site_keeper.dart';

/// The site's own page, with its address always to be seen. Closes itself once the person is signed in.
class SiteSignInPage extends StatefulWidget {
  const SiteSignInPage({super.key, required this.site, required this.keeper});
  final Site site;
  final SiteKeeper keeper;

  @override
  State<SiteSignInPage> createState() => _SiteSignInPageState();
}

class _SiteSignInPageState extends State<SiteSignInPage> {
  final _view = GlobalKey();
  late String _host = widget.site.start.host;
  bool _busy = false;

  /// Above the button and not in a toast, which would lie on it.
  String? _problem;

  Future<void> _done() async {
    setState(() => (_busy = true, _problem = null));
    try {
      final got = await widget.keeper.take(widget.site);
      if (!mounted) return;
      if (got) return Navigator.of(context).pop(true);
      setState(() => _problem = 'The site did not sign you in yet');
    } on Object catch (e) {
      if (mounted) setState(() => _problem = failureOf(e).text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, YfSpace.s),
              child: Row(
                spacing: YfSpace.s,
                children: [
                  Icon(Ph.lockKey, size: 18, color: p.accent),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sign in to ${widget.site.name}',
                          style: YfType.title.copyWith(color: p.ink),
                        ),
                        Text(_host, style: YfType.caption.copyWith(color: p.inkSoft)),
                      ],
                    ),
                  ),
                  YfIconButton(
                    icon: Ph.x,
                    label: 'Close',
                    onTap: () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
            ),
            Expanded(
              child: widget.keeper.page(
                widget.site,
                key: _view,
                onHost: (h) {
                  if (h != _host) setState(() => _host = h);
                },
                onDone: () => Navigator.of(context).pop(true),
              ),
            ),
            if (widget.site.proof.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, YfSpace.m, 20, YfSpace.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: YfSpace.s,
                  children: [
                    if (_problem != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(_problem!, style: YfType.body.copyWith(color: p.warn)),
                      ),
                    YfPrimaryButton(
                      label: 'I am signed in',
                      icon: Ph.check,
                      busy: _busy,
                      onTap: _done,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
