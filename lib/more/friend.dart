import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/share_out.dart';
import '../ui/amounts.dart';
import '../ui/kind.dart';
import '../ui/qr_card.dart';
import '../ui/say.dart';

/// Gives one thing to somebody else: to a camera on the same Wi-Fi, or with a link to a yfme far away.
class FriendPage extends ConsumerStatefulWidget {
  const FriendPage({super.key, required this.thing});

  final String thing;

  @override
  ConsumerState<FriendPage> createState() => _FriendPageState();
}

class _FriendPageState extends ConsumerState<FriendPage> {
  late final CoreApi _core = ref.read(coreProvider);
  late bool _far;
  bool _busy = false;
  AppFailure? _problem;

  /// Another thing whose link still works. It ends when this one starts, so the person says so first.
  GiftNow? _other;

  @override
  void initState() {
    super.initState();
    final now = _core.now.gift;
    final works = now != null && now.far && now.done == 0;
    _far = works && now.thing == widget.thing;
    _other = works && !_far ? now : null;
    if (!_far && _other == null) _start().ignore();
  }

  @override
  void dispose() {
    // A link for far away goes on working. The page on this Wi-Fi ends with the screen.
    if (_core.now.gift?.far != true || _busy && !_far) _core.run(const StopGiving()).ignore();
    super.dispose();
  }

  Future<void> _start() async {
    final far = _far;
    setState(() => (_busy = true, _problem = null, _other = null));
    AppFailure? problem;
    try {
      await _core.run(Give(widget.thing, far: far));
    } on Object catch (e) {
      problem = failureOf(e);
    }
    if (!mounted) {
      // The screen was left while a folder was still being looked through.
      if (problem == null && !far) _core.run(const StopGiving()).ignore();
      return;
    }
    setState(() => (_busy = false, _problem = problem));
    if (far != _far) await _start();
  }

  void _turn(bool far) {
    if (far == _far) return;
    setState(() => (_far = far, _problem = null));
    if (_other == null && !_busy) _start().ignore();
  }

  Future<void> _awayOn() async {
    if (await ref.run(const Setting('away', true)) != null && mounted) await _start();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final t = ref.watch(thingProvider(widget.thing)).value;
    final gift = ref.now((s) => s.gift);
    final here = ref.now((s) => thisIs(s.me));
    final mine = gift != null && gift.thing == widget.thing && gift.far == _far && _problem == null
        ? gift
        : null;
    // Not all of it was here. It is on its way now, and goes on by itself when it came.
    ref.listen(thingProvider(widget.thing).select((x) => x.value?.isHere ?? false), (_, now) {
      if (now && _problem?.code == 'not_found' && !_busy) _start().ignore();
    });
    return YfPage(
      title: 'Send to a friend',
      actions: [
        if (ref.watch(shareOutProvider).can)
          Builder(
            builder: (context) => YfIconButton(
              icon: Ph.shareNetwork,
              label: 'Send it with another app',
              onTap: () => _share(context, [widget.thing]),
            ),
          ),
      ],
      bottom: YfQuietButton(
        label: 'Copy the link',
        icon: Ph.link,
        onTap: mine == null || mine.done > 0 && _far ? null : () => _copy(mine.url),
      ),
      children: [
        if (t != null) _What(t),
        if (_other != null)
          _Other(gift: _other!, onGo: _start)
        else if (_problem != null)
          _Why(
            problem: _problem!,
            far: _far,
            thing: t,
            here: here,
            onAgain: _problem!.why == 'away' ? _awayOn : _start,
          )
        else if (_far && mine != null && mine.done > 0)
          const _Taken()
        else
          QrCard(
            data: mine?.url,
            height: 320,
            size: 260,
            radius: YfRadii.sheet,
            label: 'Code for your friend’s camera',
          ),
        Text(
          _far ? 'Send them the link' : 'They scan it and it downloads',
          textAlign: TextAlign.center,
          style: YfType.heading.copyWith(color: p.ink),
        ),
        Text(
          _far
              ? 'Or let them scan it. It works once, for a day, and shows them only this.'
              : 'No app and no account. It goes straight from your $here to theirs on the same Wi-Fi.',
          textAlign: TextAlign.center,
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        YfSegmented(
          values: const [false, true],
          labels: const ['Same Wi-Fi', 'Far away'],
          value: _far,
          onChanged: _turn,
        ),
        if (_far)
          YfCard.rows([
            const YfRow(
              icon: Ph.chatCircle,
              title: 'They open the link in yfme',
              detail: 'Free, no account. It stays sealed all the way.',
            ),
            if (mine?.until != null && mine!.done == 0)
              YfRow(
                icon: Ph.timer,
                title: 'Works until ${_until(mine.until!)}',
                detail: 'Your $here has to be on and connected then',
              ),
            if (mine != null && mine.done == 0 && ref.watch(shareOutProvider).can)
              Builder(
                builder: (context) => YfQuietButton(
                  label: 'Send the link',
                  icon: Ph.paperPlaneTilt,
                  onTap: () => _send(context, mine.url),
                ),
              ),
            if (mine != null && mine.done == 0)
              YfQuietButton(
                label: 'End the link',
                icon: Ph.x,
                onTap: () async {
                  await ref.run(const StopGiving());
                  if (context.mounted) Navigator.of(context).maybePop().ignore();
                },
              ),
          ], gap: YfSpace.m)
        else
          YfCard.rows([
            YfRow(
              icon: Ph.timer,
              title: 'Stops when you leave this screen',
              detail: 'Until then, anyone on this Wi-Fi who has the code can get it too',
            ),
            if (mine != null && (mine.seen > 0 || mine.sent > 0)) _Going(mine),
          ], gap: YfSpace.m),
      ],
    );
  }

  static String _until(DateTime t) =>
      sayWhen(t).replaceFirst(', ', ' at ').replaceFirst('Today', 'today');

  Future<void> _copy(String link) async {
    await Clipboard.setData(ClipboardData(text: link));
    if (mounted) showYfToast(context, 'The link is copied');
  }

  static Rect? _where(BuildContext context) {
    final box = context.findRenderObject();
    return box is RenderBox ? box.localToGlobal(Offset.zero) & box.size : null;
  }

  Future<void> _send(BuildContext from, String link) =>
      _out(() => ref.read(shareOutProvider).share(text: link, from: _where(from)));

  Future<void> _share(BuildContext from, List<String> ids) =>
      _out(() => shareThings(_core, ref.read(shareOutProvider), ids, from: _where(from)));

  Future<void> _out(Future<void> Function() share) async {
    try {
      await share();
    } on Object catch (e) {
      if (!mounted) return;
      failureOf(e).code == 'not_found'
          ? showYfToast(context, 'It is not on this ${thisIs(_core.now.me)} yet')
          : showFailure(context, e);
    }
  }
}

/// What they get.
class _What extends StatelessWidget {
  const _What(this.t);
  final Thing t;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final main = t.main;
    final many = main?.count ?? t.mains.length;
    // A folder comes as one zip.
    final ext = main == null
        ? ''
        : main.tree
        ? 'zip'
        : main.ext;
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.blocks),
      child: MergeSemantics(
        child: Row(
          spacing: YfSpace.m,
          children: [
            ext.isEmpty ? YfBadge(iconOfKind(t.kind), size: FileBadge.size) : FileBadge(ext),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    t.name.isEmpty ? 'Without a name' : t.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.strong.copyWith(color: p.ink),
                  ),
                  Text(
                    [
                      if (t.size > 0) sizeText(t.size) else 'Only words',
                      if (many > 1) sayCount(many, 'file'),
                    ].join(', '),
                    style: YfType.caption.copyWith(color: p.inkSoft),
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

/// Somebody opened the page, or gets it right now.
class _Going extends StatelessWidget {
  const _Going(this.gift);
  final GiftNow gift;

  @override
  Widget build(BuildContext context) {
    final part = gift.size == 0 ? 0.0 : (gift.sent % (gift.size + 1)) / gift.size;
    final (icon, text) = gift.done > 0
        ? (Ph.check, gift.done == 1 ? 'Somebody has it' : '${sayNumber(gift.done)} people have it')
        : gift.sent > 0
        ? (Ph.downloadSimple, 'Going over, ${sayPart(part)}')
        : (Ph.eye, 'Somebody opened the page');
    return Semantics(
      liveRegion: true,
      child: YfRow(icon: icon, title: text),
    );
  }
}

class _Taken extends StatelessWidget {
  const _Taken();

  @override
  Widget build(BuildContext context) => const YfCard(
    child: Padding(
      padding: EdgeInsets.symmetric(vertical: YfSpace.xxl),
      child: YfEmpty(
        icon: Ph.check,
        title: 'They have it',
        detail: 'The link is used up. Nobody else can open it.',
      ),
    ),
  );
}

class _Other extends ConsumerWidget {
  const _Other({required this.gift, required this.onGo});
  final GiftNow gift;
  final VoidCallback onGo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final name = ref.watch(thingProvider(gift.thing)).value?.name ?? '';
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.blocks,
        children: [
          Text('A link you sent still works', style: YfType.heading.copyWith(color: p.ink)),
          Text(
            'Nobody has opened the one for “$name” yet. Only one thing can be given at a time, so that link ends now if '
            'you go on.',
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
          YfPrimaryButton(label: 'Give this one', icon: Ph.gift, onTap: onGo),
        ],
      ),
    );
  }
}

/// Why there is no code, and what helps.
class _Why extends StatelessWidget {
  const _Why({
    required this.problem,
    required this.far,
    required this.thing,
    required this.here,
    required this.onAgain,
  });

  final AppFailure problem;
  final bool far;
  final Thing? thing;
  final String here;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final coming = problem.code == 'not_found' && thing != null;
    final (title, text, button) = switch (problem.code) {
      'not_found' when coming => (
        'It comes to your $here first',
        'All of it has to be here before it can be given. This goes on by itself.',
        null,
      ),
      'not_supported' when problem.why == 'away' => (
        'Away from home is off',
        'yfme meets your friend through sealed relays. They pass on what they cannot read.',
        'Turn it on',
      ),
      'no_link' => (
        'Your $here is in no Wi-Fi',
        'Connect it to the Wi-Fi your friend is in, then try again.',
        'Try again',
      ),
      'locked' => (
        'This one is hidden',
        far
            ? 'Hidden things go only to somebody on the same Wi-Fi.'
            : 'Open it under Hidden, then give it from there.',
        null,
      ),
      _ => ('It cannot be given now', problem.text, 'Try again'),
    };
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.xl),
      progress: coming ? thing!.here.clamp(0, 1).toDouble() : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.blocks,
        children: [
          Text(title, style: YfType.heading.copyWith(color: p.ink)),
          Text(text, style: YfType.body.copyWith(color: p.inkSoft)),
          if (button != null)
            YfPrimaryButton(label: button, icon: Ph.arrowClockwise, onTap: onAgain),
        ],
      ),
    );
  }
}
