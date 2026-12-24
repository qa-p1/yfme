import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide SearchBar;
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/next_drop.dart';
import '../ui/kind_chips.dart';
import '../ui/search_bar.dart';
import '../ui/thing_card.dart';
import '../ui/thing_list.dart';
import '../ui/waiting.dart';
import 'backup_note.dart';
import 'beside.dart';
import 'box.dart';
import 'drop.dart';
import 'first.dart';
import 'kinds.dart';
import 'picked.dart';
import 'swipe.dart';

/// The chat with yourself: the search, the chips, the things, the drop box. On a computer an open thing stands beside
/// it, on a tablet its whole page.
class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key});

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  final _box = FocusNode();
  Shelf _shelf = Shelf.all;

  /// Lets going back, and with it Escape, close the thing at the side first.
  LocalHistoryEntry? _side;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(ref.read(besideProvider)));
  }

  void _follow(String? id) {
    if (!mounted || !ref.read(coreProvider).now.me.computer) return;
    if (id == null || !context.yfWide) {
      _side?.remove();
    } else if (_side == null) {
      final side = LocalHistoryEntry(
        onRemove: () {
          _side = null;
          if (mounted) ref.read(besideProvider.notifier).open(null);
        },
      );
      ModalRoute.of(context)?.addLocalHistoryEntry(_side = side);
    }
  }

  @override
  void dispose() {
    _box.dispose();
    super.dispose();
  }

  void _search() => context.push('/search').ignore();

  @override
  Widget build(BuildContext context) {
    final tablet = ref.now((s) => s.me.kind == DeviceKind.ipad || s.me.kind == DeviceKind.android);
    ref.listen(besideProvider, (_, id) => _follow(id));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _search,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _search,
      },
      child: Scaffold(
        body: SafeArea(
          child: !context.yfWide
              ? _narrow(context)
              : tablet
              ? _tablet(context)
              : _computer(context),
        ),
      ),
    );
  }

  /// What the name, searching, the shelves, the box and a few lines of the chat need.
  static const _room = 360.0;

  Widget _narrow(BuildContext context) {
    final fresh = ref.now((s) => s.counts.things == 0);
    const edge = EdgeInsets.symmetric(horizontal: YfSpace.xl);
    // Over a keyboard on a small phone, or with large letters, searching waits until nobody writes.
    final all = MediaQuery.sizeOf(context).height;
    final keys = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.paddingOf(context).vertical;
    final tight = keys > 0 && all - keys - safe < MediaQuery.textScalerOf(context).scale(_room);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
        child: Padding(
          padding: const EdgeInsets.only(top: YfSpace.xl + 2, bottom: YfSpace.l + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: edge,
                child: ChatHeader(devices: !fresh),
              ),
              if (!tight) ...[
                const SizedBox(height: YfSpace.m),
                Padding(
                  padding: edge,
                  child: SearchBar(
                    onTap: _search,
                    end: fresh
                        ? null
                        : Padding(
                            padding: const EdgeInsetsDirectional.only(end: YfSpace.s),
                            child: Icon(Ph.fadersHorizontal, size: 20, color: context.yf.inkSoft),
                          ),
                  ),
                ),
              ],
              if (!fresh && !tight) ...[
                const SizedBox(height: YfSpace.m),
                KindChips.shelves(value: _shelf, onChanged: (s) => setState(() => _shelf = s)),
              ],
              const _Trouble(edge: edge),
              const BackupNote(edge: edge),
              // Or a line that scrolls away is cut right under the chips.
              const SizedBox(height: YfSpace.m),
              Expanded(
                child: fresh
                    ? const Padding(padding: edge, child: FirstBody())
                    : ChatThings(shelf: _shelf),
              ),
              const SizedBox(height: YfSpace.m),
              Padding(padding: edge, child: _below()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _computer(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(YfSpace.l + 2, YfSpace.xxl - 4, YfSpace.xxl - 2, 36),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        SearchBar(
          hint: 'Search everything, even words in pictures and videos',
          onTap: _search,
          end: KeysPill(defaultTargetPlatform == TargetPlatform.macOS ? '⌘ K' : 'Ctrl K'),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.l + 2,
            children: [
              Expanded(
                flex: 577,
                child: _middle(
                  const ChatBox(wide: true, hint: 'Write, paste or drop anything here, or @'),
                  gap: YfSpace.m,
                ),
              ),
              // On the first day there is nothing that could be open.
              if (ref.now((s) => s.counts.things > 0))
                const Expanded(flex: 423, child: BesidePanel()),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _tablet(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(YfSpace.xxl - 2, YfSpace.xxl - 4, YfSpace.xxl - 2, 0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 388,
          child: Padding(
            padding: const EdgeInsets.only(bottom: YfSpace.xxl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ChatHeader(devices: false),
                const SizedBox(height: YfSpace.s),
                SearchBar(onTap: _search),
                Expanded(child: _middle(const ChatBox(paste: false), gap: YfSpace.m)),
              ],
            ),
          ),
        ),
        // The page at the side brings its own margins.
        const SizedBox(width: YfSpace.m),
        const Expanded(flex: 612, child: BesidePage()),
      ],
    ),
  );

  Widget _middle(Widget box, {required double gap}) {
    final fresh = ref.now((s) => s.counts.things == 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Trouble(edge: EdgeInsets.zero),
        const BackupNote(edge: EdgeInsets.zero),
        Expanded(
          child: fresh
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
                    child: const FirstBody(),
                  ),
                )
              : ChatThings(
                  shelf: Shelf.all,
                  short: true,
                  onOpen: (t) => ref.read(besideProvider.notifier).open(t.id),
                ),
        ),
        SizedBox(height: gap),
        _below(box),
      ],
    );
  }

  /// The drop box, or while things are picked what can be done with them.
  Widget _below([Widget? box]) => ref.watch(pickedProvider).isNotEmpty
      ? const _PickedBar()
      : Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ScreenRecordingCard(),
            const _NextLine(),
            box ?? ChatBox(focus: _box),
          ],
        );
}

/// The name, the devices and the way to everything else.
class ChatHeader extends ConsumerWidget {
  const ChatHeader({super.key, this.devices = true});

  /// Off where there is no other device to speak of yet.
  final bool devices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final (n, moving, there, waiting) = ref.now(
      (s) => (
        s.devices.length + 1,
        s.transfers.where((t) => t.state == TransferState.moving).length,
        s.devices.isEmpty || s.devices.any((d) => d.connected),
        s.transfers.any((t) => t.state == TransferState.failed),
      ),
    );
    final how = moving > 0
        ? '$moving on the way'
        : waiting
        ? 'something did not arrive'
        : there
        ? 'all up to date'
        : 'none of the others is connected';
    return Row(
      spacing: 6,
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: YfWordmark('yfme', live: moving > 0),
          ),
        ),
        if (devices)
          YfPress(
            onTap: () => context.push('/devices').ignore(),
            radius: YfRadii.chip,
            color: p.surface,
            label: n == 1 ? 'Only this device' : '$n devices, $how',
            child: ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minHeight: YfSize.minTap),
                padding: const EdgeInsets.symmetric(horizontal: YfSpace.blocks),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: YfSpace.s,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: there ? p.accent : p.line,
                        shape: BoxShape.circle,
                      ),
                    ),
                    Text(
                      n == 1 ? '1 device' : '$n devices',
                      style: YfType.strong.copyWith(color: p.ink),
                    ),
                  ],
                ),
              ),
            ),
          ),
        YfIconButton(
          icon: Ph.squaresFour,
          label: 'Everything else',
          onTap: () => context.push('/menu').ignore(),
        ),
      ],
    );
  }
}

/// The things of the chat, or of one shelf of it, wired to the core.
class ChatThings extends ConsumerWidget {
  const ChatThings({super.key, required this.shelf, this.short = false, this.onOpen});

  final Shelf shelf;
  final bool short;
  final ValueChanged<Thing>? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (me, copies) = ref.now((s) => (s.me.id, s.on('clip_lines')));
    final devices = ref.now((s) => CardDevices([...s.all]));
    final all = shelf == Shelf.all;
    final query = Query(kinds: shelf.kinds, clips: all && copies);
    final list = ref.watch(pageProvider(query));
    if (!list.ready) return const Center(child: Waiting());
    if (list.problem != null && list.things.isEmpty) {
      return SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(YfSpace.xl),
          child: YfEmpty(
            icon: Ph.warning,
            title: 'The chat could not be read',
            detail: list.problem!.text,
            action: YfQuietButton(
              label: 'Try again',
              expand: false,
              onPage: true,
              onTap: () => ref.read(pageProvider(query).notifier).again().ignore(),
            ),
          ),
        ),
      );
    }
    if (list.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(YfSpace.xl),
          child: YfEmpty(
            icon: shelf.icon,
            title: all ? 'Nothing here' : 'No ${shelf.label.toLowerCase()} yet',
            detail: 'Drop one in the box below. It is on all your devices then.',
          ),
        ),
      );
    }
    return ThingList(
      key: ValueKey(shelf),
      things: list.things,
      end: list.end,
      me: me,
      whole: !all,
      gap: short ? YfSpace.m : YfSpace.blocks,
      padding: EdgeInsets.symmetric(horizontal: short ? 0 : YfSpace.xl),
      onMore: () => ref.read(pageProvider(query).notifier).more().ignore(),
      top: const FirstWays(),
      copies: all && copies
          ? (context, newest, n) => CopiesCard(
              newest,
              devices: devices,
              count: n,
              onTap: () => context.push('/clipboard').ignore(),
            )
          : null,
      item: (context, t) => Swipe(
        key: ValueKey('swipe ${t.id}'),
        pinned: t.pinned,
        onRemind: () => context.push('/remind?thing=${t.id}').ignore(),
        onPin: () => ref.run(SetField(t.id, 'pinned', t.pinned ? null : true)).ignore(),
        child: ChatThing(t, short: short, onOpen: onOpen),
      ),
    );
  }
}

/// Something is wrong with all of yfme, like a full disk. One line, and the way out.
class _Trouble extends ConsumerWidget {
  const _Trouble({required this.edge});
  final EdgeInsets edge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = ref.now((s) => s.problem);
    if (code == null) return const SizedBox.shrink();
    final p = context.yf;
    final f = AppFailure(code);
    final to = f.fixRoute;
    return Padding(
      padding: edge.copyWith(top: YfSpace.m),
      child: YfCard(
        color: p.warnSoft,
        padding: const EdgeInsets.symmetric(horizontal: YfSpace.l, vertical: YfSpace.s),
        onTap: to == null ? null : () => context.push(to).ignore(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: YfSize.minTap),
          child: Row(
            spacing: YfSpace.m,
            children: [
              Icon(Ph.warning, size: 20, color: p.warn),
              Expanded(
                child: Text(f.text, style: YfType.caption.copyWith(color: p.ink)),
              ),
              if (f.fix != null) Text(f.fix!, style: YfType.strong.copyWith(color: p.warn)),
            ],
          ),
        ),
      ),
    );
  }
}

/// What was chosen on Drop for the next thing, so that nobody wonders later why it is only on one device.
class _NextLine extends ConsumerWidget {
  const _NextLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = ref.watch(nextDropProvider);
    if (next.isPlain) return const SizedBox.shrink();
    final p = context.yf;
    final to = ref.now((s) => s.nameOf(next.to));
    final how = [
      if (to.isNotEmpty) 'only for $to',
      if (next.hide) 'hidden',
      if (next.day) 'gone after a day',
    ].join(', ');
    return Row(
      children: [
        const SizedBox(width: YfSpace.s),
        Expanded(
          child: Text('The next one is $how', style: YfType.caption.copyWith(color: p.inkSoft)),
        ),
        // Else a screen reader takes it and the words beside it for one.
        Semantics(
          container: true,
          child: YfIconButton(
            icon: Ph.x,
            label: 'Drop it as always',
            onTap: ref.read(nextDropProvider.notifier).clear,
          ),
        ),
      ],
    );
  }
}

/// In place of the drop box while things are picked.
class _PickedBar extends ConsumerWidget {
  const _PickedBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picked = ref.watch(pickedProvider);
    final p = context.yf;
    return Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(YfRadii.picture),
      ),
      child: Row(
        spacing: YfSpace.s,
        children: [
          // Else a screen reader takes it and the words beside it for one.
          Semantics(
            container: true,
            child: YfIconButton(
              icon: Ph.x,
              label: 'Pick nothing',
              onTap: ref.read(pickedProvider.notifier).clear,
            ),
          ),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text('${picked.length} picked', style: YfType.strong.copyWith(color: p.ink)),
            ),
          ),
          YfPress(
            onTap: () => context.push('/hold/${picked.join(',')}').ignore(),
            color: p.accent,
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: YfSpace.xl),
              child: Text('What to do', style: YfType.strong.copyWith(color: p.onAccent)),
            ),
          ),
        ],
      ),
    );
  }
}
