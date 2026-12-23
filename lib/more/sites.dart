import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/live.dart';
import '../saver/saver.dart';
import '../system/site_keeper.dart';
import '../ui/amounts.dart';
import '../ui/button_row.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import 'site_page.dart';

/// Where the person is signed in, so that more can be saved, and how new the video saver is.
class SitesPage extends ConsumerStatefulWidget {
  const SitesPage({super.key});

  @override
  ConsumerState<SitesPage> createState() => _SitesPageState();
}

class _SitesPageState extends ConsumerState<SitesPage> {
  late final SiteKeeper? _keeper = ref.read(siteKeeperProvider);
  StreamSubscription<void>? _changes;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _changes = _keeper?.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _changes?.cancel().ignore();
    super.dispose();
  }

  Future<void> _signIn(Site s) async {
    final done = await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        fullscreenDialog: true,
        builder: (_) => SiteSignInPage(site: s, keeper: _keeper!),
      ),
    );
    if (done == true && mounted) {
      showYfToast(context, 'Signed in to ${s.name}. What failed can be tried again.');
    }
  }

  Future<void> _signOut(Site s) async {
    try {
      await _keeper!.signOut(s);
      if (mounted) showYfToast(context, 'Signed out of ${s.name} here');
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  Future<void> _another() async {
    final host = await showYfSheet<String>(context, builder: (_) => const _HostSheet());
    if (host != null && mounted) await _signIn(Site.other(host));
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final a = await _keeper!.check();
    if (!mounted) return;
    setState(() => _checking = false);
    showYfToast(context, switch (a) {
      UpdateAnswer.newest => 'It is the newest one',
      UpdateAnswer.updated => 'It is new now',
      UpdateAnswer.later => 'The new one starts the next time yfme does',
      UpdateAnswer.offline => 'There is no internet now',
      UpdateAnswer.refused => 'The new one does not work here. The one before goes on.',
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final k = _keeper;
    final here = ref.now((s) => thisIs(s.me));
    Widget say(IconData icon, String title, String text) => YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Row(
            spacing: YfSpace.s,
            children: [
              Icon(icon, size: 20, color: p.accent),
              Expanded(
                child: Text(title, style: YfType.strong.copyWith(color: p.ink)),
              ),
            ],
          ),
          Text(text, style: YfType.body.copyWith(color: p.inkSoft)),
        ],
      ),
    );
    return YfPage(
      title: 'Sites',
      children: [
        Text(
          'Some reels only open when you’re signed in.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        if (k == null)
          const YfCard(
            child: YfRow(
              icon: Ph.warning,
              title: 'The video saver does not run',
              detail: 'Close yfme and open it again. Links are kept meanwhile.',
            ),
          )
        else ...[
          if (k.overBrowser) _Browser(keeper: k),
          YfCard.rows([
            for (final s in k.sites) _row(k, s),
            if (!k.overBrowser)
              YfRow(
                icon: Ph.plus,
                title: 'Another site',
                detail: 'For links that say you have to sign in',
                onTap: _another,
              ),
          ], gap: YfSpace.cards),
        ],
        if (k?.overBrowser ?? false)
          say(
            Ph.lockKey,
            'You sign in with your browser.',
            'yfme never sees your password. It reads only the sign-ins of these sites, and they stay on this '
                '$here.',
          )
        else
          say(
            Ph.lockKey,
            'You sign in on the site itself.',
            'yfme never sees your password. The sign-in stays on this $here and isn’t sent to your other '
                'devices.',
          ),
        say(
          Ph.info,
          'When a video can’t be saved',
          'You keep the link, the picture and your note, and can try again any time.',
        ),
        if (k != null)
          YfCard(
            child: ButtonRow(
              icon: Ph.arrowsClockwise,
              title: 'Video saver',
              detail: _checking
                  ? 'Looking for a newer one'
                  : k.checked == null
                  ? 'Not checked yet'
                  : 'Updated ${sayAgo(k.checked!)}',
              button: YfQuietButton(
                label: 'Check',
                expand: false,
                onTap: _checking ? null : _check,
              ),
            ),
          ),
      ],
    );
  }

  Widget _row(SiteKeeper k, Site s) {
    final icon = switch (s.id) {
      'instagram' ||
      'tiktok' ||
      'x' ||
      'facebook' ||
      'youtube' ||
      'reddit' ||
      'vimeo' => iconOfHost(s.domains.first),
      _ => Ph.globe,
    };
    if (k.overBrowser) {
      final b = SignIns.browsers[k.browser];
      return YfRow(
        icon: icon,
        title: s.name,
        detail: b != null
            ? 'As you are signed in with $b'
            : s.needed
            ? 'Pick a browser first'
            : 'Works without it',
      );
    }
    final on = k.signedIn(s);
    if (on || s.needed) {
      return ButtonRow(
        icon: icon,
        title: s.name,
        detail: on ? 'Signed in' : 'Not signed in',
        button: on
            ? YfQuietButton(label: 'Sign out', expand: false, onTap: () => _signOut(s))
            : YfQuietButton(label: 'Sign in', expand: false, onTap: () => _signIn(s)),
      );
    }
    return YfRow(
      icon: icon,
      title: s.name,
      detail: 'Works without it',
      trailing: const SizedBox.shrink(),
      // Some posts there are for people who are signed in too.
      onTap: () => _signIn(s),
    );
  }
}

/// Linux: the browser whose sign-ins are used.
class _Browser extends StatelessWidget {
  const _Browser({required this.keeper});
  final SiteKeeper keeper;

  @override
  Widget build(BuildContext context) => YfCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(
          'Which browser are you signed in with?',
          style: YfType.strong.copyWith(color: context.yf.ink),
        ),
        YfChips<String>(
          inCard: true,
          choices: [
            const YfChoice('', 'None'),
            for (final MapEntry(key: id, value: name) in SignIns.browsers.entries)
              YfChoice(id, name),
          ],
          value: keeper.browser ?? '',
          onChanged: (id) => keeper.pickBrowser(id.isEmpty ? null : id).catchError((Object e) {
            if (context.mounted) showFailure(context, e);
          }),
        ),
      ],
    ),
  );
}

/// Asks for the address of a site that is not in the list.
class _HostSheet extends StatefulWidget {
  const _HostSheet();

  @override
  State<_HostSheet> createState() => _HostSheetState();
}

class _HostSheetState extends State<_HostSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// `https://www.example.org/post/1`, or only `example.org`.
  String? get _host {
    final t = _text.text.trim();
    final host = Uri.tryParse(t.contains('://') ? t : 'https://$t')?.host ?? '';
    return RegExp(r'^[\w-]+(\.[\w-]+)+$').hasMatch(host) ? host : null;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final host = _host;
    void go() => Navigator.of(context).pop(host);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Which site?', style: YfType.heading.copyWith(color: p.ink)),
        TextField(
          controller: _text,
          autofocus: true,
          autocorrect: false,
          keyboardType: TextInputType.url,
          style: YfType.body.copyWith(color: p.ink),
          decoration: const InputDecoration(hintText: 'example.org'),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => host == null ? null : go(),
        ),
        YfPrimaryButton(label: 'Open it', icon: Ph.globe, onTap: host == null ? null : go),
      ],
    );
  }
}
