import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/maps.dart';
import '../system/open_file.dart';
import '../system/way_there.dart';
import '../ui/collection_look.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import '../ui/thing_body.dart';
import '../ui/thing_pages.dart';
import '../ui/thing_picture.dart';
import '../ui/thing_words.dart';
import 'picked.dart';

/// The open thing beside a tablet's chat: its whole page.
class BesidePage extends ConsumerWidget {
  const BesidePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(besideProvider);
    final page = ThingPages.of(context);
    if (id == null || page == null) return const BesidePanel();
    return LayoutBuilder(
      builder: (context, box) => MediaQuery(
        // The page takes this for the whole screen, so it shows as on a phone and not as on a computer.
        data: MediaQuery.of(context).copyWith(size: box.biggest),
        child: KeyedSubtree(key: ValueKey(id), child: page(id)),
      ),
    );
  }
}

/// The open thing beside a computer's chat: a short look, and what is done most.
class BesidePanel extends ConsumerWidget {
  const BesidePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(besideProvider);
    if (id == null) return const _Nothing();
    final read = ref.watch(thingProvider(id));
    final t = read.value;
    if (t == null || t.yes('removed')) {
      return read.isLoading ? const SizedBox.shrink() : const _Nothing();
    }
    return SingleChildScrollView(
      child: YfCard(
        padding: const EdgeInsets.all(YfSpace.blocks),
        child: _Look(t, key: ValueKey(id)),
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) => const Center(
    child: SingleChildScrollView(
      child: YfEmpty(
        icon: Ph.sidebarSimple,
        title: 'Nothing is open',
        detail: 'Pick a thing in the chat to see it here.',
      ),
    ),
  );
}

class _Look extends ConsumerWidget {
  const _Look(this.t, {super.key});
  final Thing t;

  bool get _film => t.kind == 'reel' || t.kind == 'video';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final body = YfType.body.copyWith(color: p.ink);
    final picture = pictureOf(t);
    final name = t.name;
    // A text is its own title.
    final plain = const {'text', 'code', 'sum', 'clip'}.contains(t.kind) && t.title.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        if (picture != null || _film)
          YfPress(
            onTap: () => context.push('/thing/${t.id}').ignore(),
            label: _film ? 'Play it' : 'Open it',
            child: Stack(
              alignment: Alignment.center,
              children: [
                ThingPicture.of(
                  t,
                  height: 250,
                  pills: [
                    if (_film && t.isHere)
                      const YfPill('Plays offline', icon: Ph.check, onPicture: true)
                    else if (t.mains.length > 1)
                      YfPill(sayCount(t.mains.length, 'photo'), icon: Ph.image, onPicture: true),
                  ],
                ),
                if (_film) const PlaySign(size: 64),
              ],
            ),
          )
        else if (t.mains.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: t.kind == 'folder'
                ? const YfBadge(Ph.folder, size: 72, filled: true)
                : t.kind == 'file' && t.main!.ext.isNotEmpty
                ? FileBadge(t.main!.ext)
                : YfBadge(iconOfKind(t.kind), size: 72),
          ),
        if (!plain && name.isNotEmpty)
          Semantics(
            header: true,
            child: Text(name, style: YfType.heading.copyWith(color: p.ink)),
          ),
        _Pills(t),
        if (t.note.isNotEmpty) SelectableText(t.note, style: body),
        if (t.kind == 'list')
          Column(
            children: [
              for (final (field, line) in tickLines(t.words))
                TickLine(
                  line,
                  done: t.yes(field),
                  onTap: () => ref.run(SetField(t.id, field, t.yes(field) ? null : true)).ignore(),
                ),
            ],
          )
        else if (t.kind == 'note')
          SelectableText(noteLines(t).join('\n'), style: body)
        else if (isWifi(t))
          Text(wifiLine, style: body)
        else if (t.words.isNotEmpty)
          SelectableText(t.words, style: t.kind == 'code' ? codeStyle(context) : body),
        ?_found(context),
        _Buttons(t),
      ],
    );
  }

  /// What was read out of it: what a recipe needs, what is said, what stands on a page.
  Widget? _found(BuildContext context) {
    final p = context.yf;
    final needs = t.facts.where((f) => f.f == 'ingredient').map((f) => f.v).toList();
    final (title, text) = needs.isNotEmpty
        ? ('Found in the ${_film ? 'video' : nameOfKind(t.kind)}', _list(needs))
        : t.said.isNotEmpty
        ? ('What is said', t.said.map((s) => s.text).join(' '))
        : t.text('read').isNotEmpty
        ? (t.kind == 'photo' ? 'Read from the photo' : 'What it says', t.text('read'))
        : ('', '');
    if (text.isEmpty) return null;
    return Container(
      padding: const EdgeInsets.all(YfSpace.m),
      decoration: BoxDecoration(
        color: p.raised,
        borderRadius: BorderRadius.circular(YfRadii.quiet),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: YfSpace.xs,
        children: [
          Text(title, style: YfType.caption.copyWith(color: p.inkSoft)),
          Text(
            text,
            maxLines: 8,
            overflow: TextOverflow.ellipsis,
            style: YfType.body.copyWith(color: p.ink),
          ),
        ],
      ),
    );
  }

  /// `400 g pasta, 600 g tomatoes, a handful of basil`: small letters after the first.
  static String _list(List<String> all) => [
    for (final (i, x) in all.indexed)
      if (i == 0 || x.isEmpty)
        x
      else if (x.startsWith('Handful'))
        'a h${x.substring(1)}'
      else
        x[0].toLowerCase() + x.substring(1),
  ].join(', ');
}

/// Who made it, where it lies, and how large it is.
class _Pills extends ConsumerWidget {
  const _Pills(this.t);
  final Thing t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(askProvider(const Ask('collections'))).value;
    final collections = listOf(lists?['collections'], object);
    final creator = t.link?.creator ?? '';
    final host = t.link?.host ?? '';
    final pills = [
      if (creator.isNotEmpty)
        YfPill(creator, icon: Ph.user)
      else if (host.isNotEmpty)
        YfPill(host, icon: Ph.link),
      for (final c in collections)
        if (t.collections.contains(c['id']))
          YfPill(str(c['name']), icon: collectionIcon(str(c['icon'])), accent: true),
      if (t.kind != 'reel' && t.size > 0) YfPill(sayBytes(t.size)),
      if (t.kind == 'folder' && t.main?.count != null) YfPill(sayCount(t.main!.count!, 'file')),
    ];
    if (pills.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 6, runSpacing: 6, children: pills);
  }
}

class _Buttons extends ConsumerWidget {
  const _Buttons(this.t);
  final Thing t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = ref.now((s) => s.devices.where((d) => d.phone).firstOrNull?.id);
    final opener = ref.watch(fileOpenerProvider);
    final plays = const {'reel', 'video', 'voice', 'sound'}.contains(t.kind);
    final film = t.kind == 'reel' || t.kind == 'video';
    final moving = ref.now((s) => transferHere(s, t.id));

    Future<void> onPhone() async {
      final ms = whole(t.f['played']);
      final done = await ref.run(
        DoOn(phone!, {'t': 'open', 'thing': t.id, if (plays && ms > 0) 'ms': ms}),
      );
      if (done != null && context.mounted) showYfToast(context, 'It is open on your phone');
    }

    Future<void> show() async {
      try {
        final copy = await ref.read(coreProvider).ask(Ask('copy', {'thing': t.id}));
        final file = listOf(copy['files'], str).firstOrNull ?? str(copy['picture']);
        if (file.isEmpty) throw const AppFailure('not_found');
        await opener.show(file);
      } on Object catch (e) {
        if (context.mounted) showFailure(context, e);
      }
    }

    final buttons = [
      if (phone != null)
        (Ph.deviceMobile, plays ? 'Continue on phone' : 'Open on phone', onPhone)
      else
        (Ph.arrowsOut, 'Open it', () => context.push('/thing/${t.id}').ignore()),
      if (t.mains.isNotEmpty && t.isHere && opener.canShow)
        (Ph.folderOpen, 'Show file', show)
      else if (t.mains.isNotEmpty && !t.isHere && !moving)
        (Ph.arrowDown, 'Get it here', () => ref.run(Get(t.id)).ignore())
      else if (t.kind == 'place' && !MapSpot.of(t).isEmpty)
        (Ph.navigationArrow, 'Show me the way', () => ref.goTo(context, MapSpot.of(t)).ignore())
      else
        (Ph.arrowSquareOut, 'Whole page', () => context.push('/thing/${t.id}').ignore()),
      if (film)
        (Ph.scissors, 'Trim', () => context.push('/edit/${t.id}?tool=trim').ignore())
      else if (t.kind == 'photo')
        (Ph.scissors, 'Edit', () => context.push('/edit/${t.id}').ignore())
      else
        (Ph.copy, 'Copy', () => copyThing(context, ref, t.id).ignore()),
      (Ph.bell, 'Remind me', () => context.push('/remind?thing=${t.id}').ignore()),
    ];
    Widget button((IconData, String, VoidCallback) b) => Expanded(child: _Button(b.$1, b.$2, b.$3));
    return Column(
      spacing: YfSpace.s,
      children: [
        for (var i = 0; i < buttons.length; i += 2)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: YfSpace.s,
              children: [button(buttons[i]), button(buttons[i + 1])],
            ),
          ),
      ],
    );
  }

  static bool transferHere(CoreState s, String thing) =>
      s.transfers.any((m) => m.thing == thing && m.to == null && m.state != TransferState.done);
}

/// The kit's quiet button with less room at its sides, so that two fit beside each other.
class _Button extends StatelessWidget {
  const _Button(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfPress(
      onTap: onTap,
      radius: YfRadii.quiet,
      color: p.raised,
      child: Container(
        constraints: const BoxConstraints(minHeight: YfSize.quiet),
        padding: const EdgeInsets.all(YfSpace.s),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: YfSpace.s,
          children: [
            Icon(icon, size: 18, color: p.ink),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: YfType.strong.copyWith(color: p.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
