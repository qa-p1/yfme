import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/codes.dart';
import '../system/maps.dart';
import '../system/paste.dart';
import '../system/share_out.dart';
import '../system/way_there.dart';
import '../ui/kind.dart';
import '../ui/no_thing.dart';
import '../ui/say.dart';
import '../ui/thing_card.dart';
import '../ui/thing_words.dart';
import '../ui/waiting.dart';
import 'hold_sheets.dart';
import 'picked.dart';
import 'unlock.dart';

/// Everything that can be done with one thing, or with several that were picked. What a kind cannot do is not shown.
class HoldPage extends ConsumerWidget {
  const HoldPage({super.key, required this.things});

  /// What can be done with these things. Mostly one; several when several were picked.
  final List<String> things;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = [for (final id in things) ref.watch(thingProvider(id))];
    if (read.any((r) => !r.hasValue && !r.hasError)) {
      return const YfPage(title: '', children: [Waiting()]);
    }
    final all = [
      for (final r in read)
        if (r.value case final t? when !t.yes('removed')) t,
    ];
    if (all.isEmpty) {
      final problem = read.where((r) => r.hasError).firstOrNull?.error;
      return YfPage(
        title: '',
        children: [
          NoThing(
            problem: problem == null ? null : failureOf(problem).text,
            onAgain: () {
              for (final id in things) {
                ref.invalidate(thingProvider(id));
              }
            },
            onRemoved: () => context.push('/history').ignore(),
          ),
        ],
      );
    }
    final hold = Hold(context, ref, all);
    final one = all.length == 1 ? all.single : null;
    return YfPage(
      children: [
        if (one != null) _One(one) else _Several(all),
        _Quick(hold),
        _Rows(hold),
        YfQuietButton(label: 'Remove', icon: Ph.trash, danger: true, onTap: hold.remove),
        YfQuietButton(label: 'Back to the chat', icon: Ph.x, onPage: true, onTap: hold.back),
      ],
    );
  }
}

/// What is done with the things, each a command to the core.
class Hold {
  const Hold(this.context, this.ref, this.all);

  final BuildContext context;
  final WidgetRef ref;
  final List<Thing> all;

  Thing get first => all.first;
  bool get single => all.length == 1;
  List<String> get ids => [for (final t in all) t.id];
  bool every(String field) => all.every((t) => t.yes(field));

  /// Runs a command for each thing. Stops at the first that fails, which says why itself.
  Future<bool> each(Command? Function(Thing t) make) async {
    for (final t in all) {
      final c = make(t);
      if (c != null && await ref.run(c) == null) return false;
    }
    return true;
  }

  void back() {
    ref.read(pickedProvider.notifier).clear();
    backToChat(context);
  }

  void mark(String field) {
    HapticFeedback.selectionClick().ignore();
    final on = !every(field);
    each((t) => t.yes(field) == on ? null : SetField(t.id, field, on ? true : null)).ignore();
  }

  Future<void> remove() async {
    final core = ref.read(coreProvider);
    final gone = ids;
    if (await ref.run(Remove(gone)) == null || !context.mounted) return;
    showYfToast(
      context,
      gone.length == 1 ? 'Removed. It stays for 30 days.' : '${gone.length} things removed',
      action: 'Bring back',
      onAction: () => core.run(BringBack(gone)).ignore(),
    );
    back();
  }

  Future<void> hide() async {
    final open = ref.read(coreProvider).now.lock.open;
    if (!await askUnlock(context, ref)) return;
    final done = await ref.run(Hide(ids));
    if (!open) await ref.run(const LockNow());
    if (done == null || !context.mounted) return;
    showYfToast(context, 'Hidden. It shows on the Hidden page only.');
    back();
  }

  Future<void> share(Rect? from) async {
    if (single) return context.push('/friend/${first.id}').ignore();
    try {
      await shareThings(ref.read(coreProvider), ref.read(shareOutProvider), ids, from: from);
    } on Object catch (e) {
      if (context.mounted) showFailure(context, e);
    }
  }

  Future<void> copyWords() async {
    await ref.read(pasteProvider).put({'text': wordsIn(first)});
    if (context.mounted) showYfToast(context, 'Copied');
  }

  Future<void> sheet(Widget Function() make) => showYfSheet<void>(context, builder: (_) => make());
}

/// What is written, pictures, PDFs, and what the programs of an office make.
bool prints(Thing t) => t.mains.isEmpty
    ? const {'note', 'text', 'list', 'code'}.contains(t.kind)
    : t.mains.every(
        (f) =>
            !f.tree &&
            (f.mime.startsWith('image/') ||
                f.mime == 'application/pdf' ||
                const {
                  'txt',
                  'doc',
                  'docx',
                  'odt',
                  'rtf',
                  'xls',
                  'xlsx',
                  'ods',
                  'ppt',
                  'pptx',
                  'odp',
                }.contains(f.ext.toLowerCase())),
      );

/// What the edit row says for a kind, or null where there is nothing to edit.
String? editsOf(Thing t) {
  final mime = t.main?.mime ?? '';
  if (t.mains.isEmpty) return null;
  if (mime.startsWith('video/')) return 'Trim, crop, shrink, change type';
  if (mime.startsWith('image/')) return 'Crop, turn, draw, change type';
  if (mime == 'application/pdf') return 'Sign, draw, change its pages';
  if (mime.startsWith('audio/')) return 'Trim it';
  return null;
}

class _One extends ConsumerWidget {
  const _One(this.t);
  final Thing t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.now((s) => CardDevices([...s.all]));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        YfIconButton(
          icon: Ph.checks,
          label: 'Pick more',
          onTap: () {
            ref.read(pickedProvider.notifier).begin([t.id]);
            backToChat(context);
          },
        ),
        Expanded(
          child: ThingCard(
            // The note is long at times, and what can be done matters here.
            t.copyWith(f: {...t.f}..remove('note')),
            devices: devices,
            pictureHeight: 150,
            line: false,
            on: CardActions(open: () => context.push('/thing/${t.id}').ignore()),
          ),
        ),
      ],
    );
  }
}

class _Several extends StatelessWidget {
  const _Several(this.all);
  final List<Thing> all;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final names = [
      for (final t in all.take(3))
        if (t.name.isNotEmpty) t.name,
    ].join(', ');
    return YfCard(
      color: p.accentSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.xs,
        children: [
          Text(sayCount(all.length, 'thing'), style: YfType.heading.copyWith(color: p.ink)),
          Text(
            all.length > 3 ? '$names and ${all.length - 3} more' : names,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
        ],
      ),
    );
  }
}

/// Star, pin, remind, collect, copy.
class _Quick extends StatelessWidget {
  const _Quick(this.hold);
  final Hold hold;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final t = hold.first;
    final (star, pin) = (hold.every('starred'), hold.every('pinned'));
    Widget button(IconData icon, String label, VoidCallback onTap, {bool on = false}) => Expanded(
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: YfPress(
          onTap: onTap,
          radius: YfRadii.quiet,
          color: on ? p.accentSoft : p.raised,
          label: label,
          child: SizedBox(
            height: 52,
            child: Icon(icon, size: 24, color: on ? p.accentText : p.ink),
          ),
        ),
      ),
    );
    return YfCard(
      padding: const EdgeInsets.all(6),
      child: Row(
        spacing: 6,
        children: [
          button(
            star ? PhFill.star : Ph.star,
            star ? 'Take the star away' : 'Star',
            () => hold.mark('starred'),
            on: star,
          ),
          button(
            pin ? PhFill.pushPin : Ph.pushPin,
            pin ? 'Unpin' : 'Pin',
            () => hold.mark('pinned'),
            on: pin,
          ),
          if (hold.single)
            button(Ph.bell, 'Remind me', () => context.push('/remind?thing=${t.id}').ignore()),
          button(
            Ph.stack,
            'Put in a collection',
            () => hold.sheet(() => CollectSheet(things: hold.ids)).ignore(),
          ),
          // A folder does not fit on a clipboard, and what is elsewhere cannot be copied.
          if (hold.single && t.kind != 'folder' && (t.mains.isEmpty || t.isHere))
            button(Ph.copy, 'Copy', () => copyThing(context, hold.ref, t.id).ignore()),
        ],
      ),
    );
  }
}

class _Rows extends ConsumerWidget {
  const _Rows(this.hold);
  final Hold hold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = hold.first;
    final one = hold.single;
    final others = ref.now((s) => CardDevices([...s.devices.where((d) => d.hasScreen)])).all;
    // Computers have the printers. A phone lets one of them print.
    final printers = ref
        .now(
          (s) => CardDevices([
            for (final d in s.all)
              if (d.computer && d.hasScreen) d,
          ]),
        )
        .all;
    final words = one ? wordsIn(t) : '';
    // Numbers and passwords are no text to translate or to print.
    final facts = one && (t.kind == 'contact' || t.kind == 'code' && WifiNet.of(t.words) != null);
    final edit = one ? editsOf(t) : null;
    final tags = hold.all.map((t) => t.tags).reduce((a, b) => a.intersection(b)).toList()..sort();
    final until = one ? momentOr(t.f['until']) : null;
    final plugins = one
        ? listOf(ref.watch(askProvider(const Ask('plugins'))).value?['plugins'], object)
        : const <Map<String, Object?>>[];
    final versions =
        one && const {'note', 'text', 'list', 'file', 'folder', 'photo', 'drawing'}.contains(t.kind)
        ? listOf(
            ref.watch(askProvider(Ask('versions', {'thing': t.id}))).value?['versions'],
            object,
          ).length
        : 0;
    final canShare = one || ref.watch(shareOutProvider).can;
    final rows = <Widget>[
      if (one && others.isNotEmpty)
        YfRow(
          icon: Ph.monitorArrowUp,
          title: 'Open on another device',
          detail: others.map((d) => d.name).join(', '),
          onTap: () => hold.sheet(() => OpenOnSheet(thing: t)).ignore(),
        ),
      if (one && t.kind == 'place' && !MapSpot.of(t).isEmpty)
        YfRow(
          icon: Ph.navigationArrow,
          title: 'Show me the way',
          detail: ref.now(mapsOf)?.label,
          onTap: () => ref.goTo(context, MapSpot.of(t)).ignore(),
        ),
      if (canShare)
        Builder(
          builder: (row) => YfRow(
            icon: Ph.shareNetwork,
            title: one ? 'Share or send to a friend' : 'Share them',
            onTap: () {
              final box = row.findRenderObject() as RenderBox?;
              hold.share(box == null ? null : box.localToGlobal(Offset.zero) & box.size).ignore();
            },
          ),
        ),
      if (edit != null)
        YfRow(icon: Ph.scissors, title: edit, onTap: () => context.push('/edit/${t.id}').ignore()),
      if (words.isNotEmpty && t.mains.isNotEmpty)
        _Plain(icon: Ph.textAa, title: 'Copy the words in it', onTap: hold.copyWords),
      if (words.isNotEmpty && !facts)
        _Plain(
          icon: Ph.translate,
          title: 'Translate',
          onTap: () => hold.sheet(() => TranslateSheet(text: words)).ignore(),
        ),
      if (one && !facts && prints(t) && printers.isNotEmpty)
        _Plain(
          icon: Ph.printer,
          title: 'Print it',
          detail: printers.length == 1 ? 'On ${printers.single.name}' : null,
          onTap: () => printers.length == 1
              ? printOn(context, ref, t, printers.single).ignore()
              : hold.sheet(() => PrintSheet(thing: t, on: printers)).ignore(),
        ),
      YfRow(
        icon: Ph.tag,
        title: 'Tags',
        detail: tags.isEmpty ? null : tags.join(', '),
        onTap: () => hold.sheet(() => TagSheet(things: hold.ids)).ignore(),
      ),
      if (one)
        YfRow(
          icon: Ph.devices,
          title: 'Where it is',
          detail: sayCount(t.devices, 'device'),
          onTap: () => hold.sheet(() => WhereSheet(thing: t.id)).ignore(),
        ),
      if (versions > 0)
        YfRow(
          icon: Ph.clockCounterClockwise,
          title: 'Older versions',
          detail: sayCount(versions, 'version'),
          onTap: () => context.push('/history?thing=${t.id}').ignore(),
        ),
      YfRow(icon: Ph.eyeSlash, title: 'Hide', onTap: hold.hide),
      _Plain(
        icon: Ph.timer,
        title: 'Remove after a while',
        detail: until == null ? null : 'Goes ${sayWhen(until)}',
        onTap: () => hold.sheet(() => UntilSheet(things: hold.ids, now: until)).ignore(),
      ),
      for (final plugin in plugins)
        if (plugin['on'] == true && plugin['problem'] == null)
          for (final b in listOf(plugin['buttons'], object))
            if (listOf(b['kinds'], str).isEmpty || listOf(b['kinds'], str).contains(t.kind))
              _Plain(
                icon: Ph.puzzlePiece,
                title: str(b['label']),
                detail: str(object(plugin['info'])['name']),
                onTap: () async {
                  final info = object(plugin['info']);
                  final done = await ref.run(RunPlugin(str(info['id']), str(b['id']), t.id));
                  final say = str(done?['say']);
                  if (done != null && context.mounted) {
                    showYfToast(context, say.isEmpty ? 'Done' : say);
                  }
                },
              ),
    ];
    return YfCard.rows(rows, gap: 6);
  }
}

/// A row that acts at once, so it points nowhere.
class _Plain extends StatelessWidget {
  const _Plain({required this.icon, required this.title, required this.onTap, this.detail});
  final IconData icon;
  final String title;
  final String? detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => YfRow(
    icon: icon,
    title: title,
    detail: detail,
    trailing: const SizedBox.shrink(),
    onTap: onTap,
  );
}
