import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/phone_extras.dart';
import '../ui/amounts.dart';
import '../ui/button_row.dart';
import '../ui/copy_name.dart';
import '../ui/say.dart';
import '../ui/waiting.dart';
import '../ui/wide_page.dart';
import 'copy_row.dart';
import 'copy_sheet.dart';
import 'ignore_sheet.dart';
import 'settings.dart' show secretsOnAndroid;

/// Everything that was copied, on any device.
class ClipboardPage extends ConsumerStatefulWidget {
  const ClipboardPage({super.key});

  @override
  ConsumerState<ClipboardPage> createState() => _ClipboardPageState();
}

enum _Show { all, pictures, files, links, pinned }

const _clips = Query(kinds: {'clip'}, clips: true);

class _ClipboardPageState extends ConsumerState<ClipboardPage> {
  _Show _show = _Show.all;

  /// What is looked for; null when the search is closed.
  String? _words;

  /// The ones to paste, in this order; null when nothing is being picked.
  List<String>? _order;

  bool _fits(Thing t) => switch (_show) {
    _Show.all || _Show.pinned => true,
    _Show.pictures => t.text('clip') == 'picture',
    _Show.files => t.text('clip') == 'files',
    _Show.links => t.text('clip') == 'link',
  };

  Future<void> _paste() async {
    final ids = _order!;
    final got = await ref.run(PasteInOrder(ids));
    if (got == null || !mounted) return;
    if (got['put'] != true) {
      await putCopy(ref, object(got['copy']));
      ref.read(pasteOrderProvider.notifier).start(ids);
    }
    if (!mounted) return;
    setState(() => _order = null);
    showYfToast(
      context,
      ref.read(coreProvider).now.me.computer
          ? 'The first is ready. Each paste gives the next one.'
          : 'The first is ready. The yfme keyboard gives the next after each paste.',
    );
  }

  void _pick(String id) => setState(() {
    final o = [...?_order];
    o.contains(id) ? o.remove(id) : o.add(id);
    _order = o;
  });

  @override
  Widget build(BuildContext context) {
    final words = _words?.trim() ?? '';
    final q = _show == _Show.pinned ? _clips.copyWith(pinned: true) : _clips;
    final page = ref.watch(pageProvider(q));
    final found = words.isEmpty ? null : ref.watch(findProvider((text: words, q: q)));
    final clip = ref.now((s) => s.clip);
    final all = found == null
        ? page.things
        : [for (final h in found.value?.words ?? const <Hit>[]) h.thing];
    final top = words.isEmpty && _show == _Show.all && _order == null ? clip?.thing : null;
    final list = [
      for (final t in all)
        if (_fits(t) && t.id != top) t,
    ];
    // What is shown may lie far back.
    if (found == null && list.length < 12 && page.ready && !page.end && !page.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(pageProvider(q).notifier).more();
      });
    }
    final ready = found == null ? page.ready : found.hasValue || found.hasError;
    final picking = _order != null;
    final problem = found?.error ?? page.problem;
    final rows = [
      for (final t in list)
        CopyRow(
          key: ValueKey(t.id),
          copy: t,
          place: picking ? _order!.indexOf(t.id) : null,
          onTap: picking ? () => _pick(t.id) : () => showCopy(context, t.id),
          onCopy: () => copyAgain(context, ref, t.id),
          onPin: () => ref.run(SetField(t.id, 'pinned', t.pinned ? null : true)),
        ),
    ];
    final wide = context.yfWide;
    final children = <Widget>[
      if (_words != null) _search(),
      if (ref.now(_Trouble.has)) const _Trouble(),
      if (clip != null && clip.order > 0) _Waiting(left: clip.order),
      if (top != null) _Newest(clip: clip!),
      YfChips<_Show>(
        scroll: true,
        choices: const [
          YfChoice(_Show.all, 'Everything', icon: Ph.clipboardText),
          YfChoice(_Show.pictures, 'Pictures', icon: Ph.image),
          YfChoice(_Show.files, 'Files', icon: Ph.file),
          YfChoice(_Show.pinned, 'Pinned', icon: Ph.pushPin),
          YfChoice(_Show.links, 'Links', icon: Ph.link),
        ],
        value: _show,
        onChanged: (v) => setState(() => _show = v),
      ),
      if (problem != null && list.isEmpty)
        YfEmpty(
          icon: Ph.warning,
          title: 'The copies could not be read',
          detail: failureOf(problem).text,
          action: YfQuietButton(
            label: 'Try again',
            onPage: true,
            expand: false,
            onTap: () => ref.read(pageProvider(q).notifier).again(),
          ),
        )
      else if (ready && list.isEmpty && top == null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: YfSpace.xl),
          child: _nothing(words),
        )
      else if (!ready && list.isEmpty)
        const Waiting()
      else if (wide)
        CardGrid(gap: YfSpace.cards, least: 340, most: 3, children: rows)
      else
        ...rows,
      if (found == null && page.ready && !page.end && list.length >= 12)
        YfQuietButton(
          label: page.loading ? 'Reading' : 'Show older ones',
          onPage: true,
          onTap: page.loading ? null : () => ref.read(pageProvider(q).notifier).more(),
        ),
      if (picking)
        _PickBar(
          count: _order!.length,
          onPaste: _order!.length < 2 ? null : _paste,
          onCancel: () => setState(() => _order = null),
        )
      else if (list.length > 1 || list.isNotEmpty && top != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: YfQuietButton(
            label: 'Paste several in order',
            icon: Ph.listNumbers,
            onPage: true,
            // As wide as a computer's page it would not look like a button.
            expand: !wide,
            onTap: () => setState(() => _order = []),
          ),
        ),
      const _Rules(),
    ];
    final look = YfIconButton(
      icon: _words == null ? Ph.magnifyingGlass : Ph.x,
      label: _words == null ? 'Search' : 'Close the search',
      onTap: () => setState(() => _words = _words == null ? '' : null),
    );
    return wide
        ? WidePage(title: 'Clipboard', actions: [look], children: children)
        : YfPage(title: 'Clipboard', actions: [look], children: children);
  }

  Widget _search() => TextField(
    autofocus: true,
    style: YfType.body.copyWith(color: context.yf.ink),
    decoration: InputDecoration(
      hintText: 'Search what you copied',
      prefixIcon: const Icon(Ph.magnifyingGlass, size: 20),
      fillColor: context.yf.surface,
    ),
    onChanged: (v) => setState(() => _words = v),
  );

  Widget _nothing(String words) => words.isNotEmpty
      ? YfEmpty(
          icon: Ph.magnifyingGlass,
          title: 'Nothing like that',
          detail: 'Copies go after some time. What you pin stays.',
          action: YfQuietButton(
            label: 'Search everything',
            onPage: true,
            expand: false,
            onTap: () =>
                context.push(Uri(path: '/search', queryParameters: {'q': words}).toString()),
          ),
        )
      : switch (_show) {
          _Show.pinned => const YfEmpty(
            icon: Ph.pushPin,
            title: 'Nothing pinned',
            detail: 'Pin what you paste again and again. It never goes by itself.',
          ),
          _Show.all => const YfEmpty(
            icon: Ph.clipboardText,
            title: 'Nothing copied yet',
            detail: 'What you copy on one device can be pasted on all of them.',
          ),
          _ => const YfEmpty(
            icon: Ph.clipboardText,
            title: 'None of these yet',
            detail: 'They show here as soon as you copy one.',
          ),
        };
}

/// The newest copy, ready everywhere. A tap copies it here again.
class _Newest extends ConsumerWidget {
  const _Newest({required this.clip});
  final ClipNow clip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final t = ref.watch(thingProvider(clip.thing)).value;
    final by = ref.now((s) => clip.by == s.me.id ? 'here' : 'on ${s.nameOf(clip.by)}');
    final at = clip.at;
    final ago = at == null ? '' : ' ${agoText(at) == 'now' ? 'just now' : agoText(at)}';
    return YfCard(
      color: p.accentSoft,
      onTap: () => copyAgain(context, ref, clip.thing),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Row(
            spacing: YfSpace.s,
            children: [
              Icon(Ph.clipboardText, size: 22, color: p.accent),
              Expanded(
                child: Text(
                  'Ready to paste on every device',
                  style: YfType.strong.copyWith(color: p.ink),
                ),
              ),
            ],
          ),
          Row(
            spacing: YfSpace.m,
            children: [
              if (t != null && t.text('clip') != 'text') CopyPicture(copy: t),
              Expanded(
                child: Text(
                  t == null ? clip.text : copyName(t),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.headline.copyWith(fontSize: 24, color: p.ink),
                ),
              ),
            ],
          ),
          Text('Copied $by$ago', style: YfType.caption.copyWith(color: p.inkSoft)),
        ],
      ),
    );
  }
}

/// Says why this computer cannot see copies by itself, or that it was told not to look.
class _Trouble extends ConsumerWidget {
  const _Trouble();

  static bool has(CoreState s) =>
      s.settings['clip_watch'] == false || s.clip?.problem != null && s.me.computer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (watch, key) = ref.now(
      (s) => (s.settings['clip_watch'] != false, str(object(s.settings['shortcuts'])['picker'])),
    );
    if (!watch) {
      return YfCard(
        child: YfSwitchRow(
          icon: Ph.eyeSlash,
          title: 'Copies made here are not kept',
          detail: 'Switch it on to have them on your other devices',
          value: false,
          onChanged: (v) => ref.run(Setting('clip_watch', v)),
        ),
      );
    }
    return YfCard(
      child: YfRow(
        icon: Ph.warning,
        title: 'This desktop does not let yfme see copies',
        detail:
            'Press ${key.isEmpty ? 'the shortcut of the clipboard' : key.replaceAll('+', ' ')} after copying, and yfme takes it',
      ),
    );
  }
}

/// Several were picked and wait to be pasted.
class _Waiting extends ConsumerWidget {
  const _Waiting({required this.left});
  final int left;

  @override
  Widget build(BuildContext context, WidgetRef ref) => YfCard(
    child: ButtonRow(
      icon: Ph.listNumbers,
      title: '$left to paste in order',
      detail: 'Each paste gives the next one',
      button: YfQuietButton(
        label: 'Stop',
        expand: false,
        onTap: () {
          ref.read(pasteOrderProvider.notifier).start(const []);
          ref.run(const PasteInOrder([]));
        },
      ),
    ),
  );
}

class _PickBar extends StatelessWidget {
  const _PickBar({required this.count, required this.onPaste, required this.onCancel});
  final int count;
  final VoidCallback? onPaste;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.cards,
    children: [
      YfPrimaryButton(
        label: count < 2 ? 'Tap them in the order you want' : 'Paste these in order',
        icon: Ph.listNumbers,
        trailing: count == 0 ? null : '$count',
        onTap: onPaste,
      ),
      YfQuietButton(label: 'Cancel', onPage: true, onTap: onCancel),
    ],
  );
}

/// What is never kept.
class _Rules extends ConsumerWidget {
  const _Rules();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skip = ref.now((s) => s.on('clip_skip_secrets'));
    final apps = ref.now((s) => listOf(s.settings['clip_ignore'], str).length);
    return YfCard.rows([
      YfSwitchRow(
        icon: Ph.shieldCheck,
        title: 'Skip passwords',
        detail: skip ? 'Never kept from password apps' : secretsOnAndroid,
        value: skip,
        onChanged: (v) => ref.run(Setting('clip_skip_secrets', v)),
      ),
      YfRow(
        icon: Ph.prohibit,
        title: 'Ignore some apps',
        detail: apps == 0 ? 'None' : sayCount(apps, 'app'),
        onTap: () => showIgnored(context),
      ),
    ], gap: 6);
  }
}
