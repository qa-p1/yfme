import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/drag_out.dart';
import '../system/open_file.dart';
import '../system/sound.dart';
import '../ui/kind.dart';
import '../ui/long_page.dart';
import '../ui/say.dart';
import '../ui/sound_wave.dart';
import '../ui/thing_picture.dart';
import '../ui/tool_tiles.dart';
import '../ui/where_it_is.dart';
import 'file_inside.dart';

/// A file or a folder: how large it is, which device has how much of it, and what is inside.
class FilePage extends ConsumerStatefulWidget {
  const FilePage({super.key, required this.thing});

  final String thing;

  @override
  ConsumerState<FilePage> createState() => _FilePageState();
}

class _FilePageState extends ConsumerState<FilePage> {
  /// The folder inside the folder that is shown. Empty is the top.
  String _at = '';

  /// How many lines of it are asked for. More when the end comes near.
  int _limit = 200;

  /// The lines before, which stay while more are read.
  Map<String, Object?>? _read;

  @override
  void didUpdateWidget(FilePage old) {
    super.didUpdateWidget(old);
    if (old.thing != widget.thing) _enter('');
  }

  void _enter(String at) => setState(() {
    _at = at;
    _limit = 200;
    _read = null;
  });

  void _up() => _enter(_at.contains('/') ? _at.substring(0, _at.lastIndexOf('/')) : '');

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(thingProvider(widget.thing)).value;
    if (t == null) return const YfPage(title: '', children: []);
    final where = ref.watch(askProvider(Ask('where', {'thing': t.id})));
    final (devices, transfers) = ref.now(
      (s) => ([...s.all], [...s.transfers.where((x) => x.thing == t.id)]),
    );
    final folder = t.main?.tree ?? false;
    final inside = folder
        ? ref.watch(askProvider(Ask('folder', {'thing': t.id, 'at': _at, 'limit': _limit})))
        : null;
    final got = _read = inside?.value ?? _read;
    final list = listOf(got?['list'], object);
    final count = whole(got?['count']);
    final kind = t.main?.mime ?? '';
    final bad = str(where.value?['problem']);

    return PopScope(
      // Back goes up inside the folder first.
      canPop: _at.isEmpty,
      onPopInvokedWithResult: (gone, _) {
        if (!gone) _up();
      },
      child: LongPage(
        gap: YfSpace.blocks,
        most: 1280,
        title: t.name.isEmpty ? nameOfKind(t.kind) : t.name,
        actions: [
          YfIconButton(
            icon: Ph.dotsThree,
            label: 'More',
            onTap: () => context.push('/hold/${t.id}').ignore(),
          ),
        ],
        head: [
          DragOut(things: () => [t.id], child: _Head(t, devices)),
          if (bad.isNotEmpty) _Trouble(t, bad, where.value!, devices),
          if (t.words.trim().isNotEmpty)
            YfCard(
              child: SelectableText(
                t.words.trim(),
                style: YfType.body.copyWith(color: context.yf.ink),
              ),
            ),
          if (kind.startsWith('audio/')) _Listen(t),
          if (t.mains.isNotEmpty) ...[
            const YfSection('Where it is'),
            if (where.value case final all?)
              WhereItIs(
                where: all,
                devices: devices,
                transfers: transfers,
                onGet: () => ref.run(Get(t.id)).ignore(),
                onSend: (d) => _send(t, d).ignore(),
              )
            else if (where.hasError)
              Text(
                failureOf(where.error!).text,
                style: YfType.body.copyWith(color: context.yf.inkSoft),
              ),
          ],
          if (folder) InsideTitle(_at, onUp: _at.isEmpty ? null : _up),
          if (folder && inside!.hasError)
            ListNote(
              icon: Ph.warning,
              title: 'The folder could not be read',
              detail: failureOf(inside.error!).text,
              action: 'Try again',
              onAction: () => ref.invalidate(askProvider),
            )
          else if (folder && inside!.value?['here'] == false)
            Text(
              'What is inside shows as soon as a device that has it is connected.',
              style: YfType.body.copyWith(color: context.yf.inkSoft),
            )
          else if (folder && inside!.hasValue && list.isEmpty)
            Text(
              'Nothing is in this folder.',
              style: YfType.body.copyWith(color: context.yf.inkSoft),
            ),
        ],
        onMore: list.length < count ? () => setState(() => _limit = list.length + 500) : null,
        slivers: [
          if (list.isNotEmpty)
            RowsCard(
              count: list.length,
              row: (context, i) => InsideRow(
                t,
                list[i],
                transfers: transfers,
                onEnter: (name) => _enter(_at.isEmpty ? name : '$_at/$name'),
              ),
            ),
        ],
        foot: [
          if (folder && !t.isHere)
            Row(
              spacing: YfSpace.s,
              children: [
                Icon(Ph.info, size: 18, color: context.yf.accent),
                Expanded(
                  child: Text(
                    'You can open one file without getting the whole folder.',
                    style: YfType.caption.copyWith(color: context.yf.inkSoft),
                  ),
                ),
              ],
            ),
          if (t.mains.isNotEmpty)
            _Actions(t, folder: folder, where: where.value, devices: devices, transfers: transfers),
        ],
      ),
    );
  }

  Future<void> _send(Thing t, Device d) async {
    final done = await ref.run(DoOn(d.id, {'t': 'get', 'thing': t.id}));
    if (done != null && mounted) showYfToast(context, '${d.name} gets it now');
  }
}

class _Head extends StatelessWidget {
  const _Head(this.t, this.devices);
  final Thing t;
  final List<Device> devices;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final main = t.main;
    final count = main?.count;
    final by = devices.where((d) => d.id == t.by).firstOrNull;
    final many = t.mains.length;
    final what = [
      if (main?.tree ?? false)
        sayCount(count ?? 0, 'file')
      else ...[
        if (many > 1)
          sayCount(many, 'file')
        else if (main != null && main.ext.isNotEmpty)
          main.ext.toUpperCase(),
        if (count != null) sayCount(count, 'page'),
      ],
      by == null
          ? 'dropped ${sayAgo(t.at)}'
          : by.id == devices.first.id
          ? 'dropped here ${sayAgo(t.at)}'
          : 'dropped on ${by.name} ${sayAgo(t.at)}',
    ].join(', ');
    return YfCard(
      padding: const EdgeInsets.all(YfRadii.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: YfSpace.m,
        children: [
          if (pictureOf(t) != null)
            ExcludeSemantics(child: ThingPicture.of(t, width: 72, height: 72, radius: YfRadii.card))
          else
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: p.accent,
                borderRadius: BorderRadius.circular(YfRadii.card),
              ),
              child: Icon(iconOfKind(t.kind), size: 36, color: p.onAccent),
            ),
          Semantics(
            header: true,
            child: Text(
              t.size > 0 ? sayBytes(t.size) : t.name,
              style: YfType.display.copyWith(color: p.ink),
            ),
          ),
          Text(
            '${what[0].toUpperCase()}${what.substring(1)}',
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
        ],
      ),
    );
  }
}

/// The original is not what it was, or a copy is damaged. Offers a device that still has all of it.
class _Trouble extends ConsumerWidget {
  const _Trouble(this.t, this.code, this.where, this.devices);
  final Thing t;
  final String code;
  final Map<String, Object?> where;
  final List<Device> devices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final whole = {
      for (final r in listOf(where['devices'], object))
        if (real(r['part']) >= 1) r['device'],
    };
    final from = devices.skip(1).where((d) => whole.contains(d.id)).toList()
      ..sort((a, b) => (b.connected ? 1 : 0) - (a.connected ? 1 : 0));
    final best = from.firstOrNull;
    return YfCard(
      color: p.warnSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Row(
            spacing: YfSpace.m,
            children: [
              Icon(Ph.warning, size: 22, color: p.warn),
              Expanded(
                child: Text(
                  '${AppFailure(code).text}'
                  '${best == null ? ' No other device has all of it.' : ' ${best.name} still has all of it.'}',
                  style: YfType.body.copyWith(color: p.ink),
                ),
              ),
            ],
          ),
          if (best != null)
            YfQuietButton(
              label: 'Get it from ${best.name}',
              icon: Ph.arrowDown,
              onTap: () => ref.run(Get(t.id)).ignore(),
            ),
        ],
      ),
    );
  }
}

/// A song or another sound, played as it comes in.
class _Listen extends ConsumerWidget {
  const _Listen(this.t);
  final Thing t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bars = listOf(
      ref.watch(askProvider(Ask('wave', {'thing': t.id, 'bars': 34}))).value?['bars'],
      real,
    );
    final player = ref.watch(soundProvider);
    final file = t.main!;
    return ValueListenableBuilder(
      valueListenable: player.now,
      builder: (context, now, _) {
        final its = now.thing == t.id;
        final length = its && now.length > Duration.zero
            ? now.length
            : Duration(milliseconds: file.ms ?? 0);
        final playing = its && now.playing;
        return YfCard(
          child: Row(
            spacing: YfSpace.m,
            children: [
              YfIconButton(
                icon: playing ? PhFill.pause : PhFill.play,
                label: playing ? 'Pause' : 'Play',
                filled: true,
                size: 48,
                onTap: () => playSound(ref, t),
              ),
              Expanded(
                child: SoundWave(
                  levels: bars.isEmpty ? List.filled(34, .12) : bars,
                  part: its ? now.part : 0,
                  onSeek: its ? (x) => player.seek(length * x).ignore() : null,
                ),
              ),
              if (length > Duration.zero)
                Text(
                  sayLength((its ? now.at : length).inMilliseconds),
                  style: YfType.numberSmall.copyWith(color: context.yf.inkSoft),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Get it, open it, and take it off this device again.
class _Actions extends ConsumerWidget {
  const _Actions(
    this.t, {
    required this.folder,
    required this.where,
    required this.devices,
    required this.transfers,
  });

  final Thing t;
  final bool folder;
  final Map<String, Object?>? where;
  final List<Device> devices;
  final List<Transfer> transfers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opener = ref.watch(fileOpenerProvider);
    final me = devices.first;
    // The whole of it, on its way here.
    final coming = transfers
        .where((x) => x.to == null || x.to == me.id)
        .where((x) => x.state != TransferState.done && !(folder && x.size < t.size / 2))
        .firstOrNull;
    final mime = t.main!.mime;
    final edits =
        mime == 'application/pdf' || mime.startsWith('image/') || mime.startsWith('audio/');
    final elsewhere = listOf(
      where?['devices'],
      object,
    ).any((r) => r['device'] != me.id && real(r['part']) >= 1);

    Future<void> open() => openThingFile(context, ref, t);

    Future<void> show() async {
      try {
        await opener.show(await pathOf(ref.read(coreProvider), t));
      } on Object catch (e) {
        if (context.mounted) showFailure(context, e);
      }
    }

    Future<void> letGo() async {
      if (await ref.run(LetGo(t.id)) == null || !context.mounted) return;
      showYfToast(
        context,
        'Gone from ${sayHere(me)}. Your other devices keep it.',
        action: 'Get it back',
        onAction: () => ref.run(Get(t.id)).ignore(),
      );
    }

    final all = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.cards,
      children: [
        if (!folder)
          ToolTiles([
            if (!t.isHere) Tool(Ph.arrowSquareOut, 'Open', () => open().ignore()),
            if (t.isHere && opener.canShow) Tool(Ph.folderOpen, 'Show file', () => show().ignore()),
            if (edits) Tool(Ph.scissors, 'Edit', () => context.push('/edit/${t.id}').ignore()),
            Tool(Ph.shareNetwork, 'Share', () => context.push('/friend/${t.id}').ignore()),
          ]),
        if (coming != null)
          YfQuietButton(
            label: coming.state == TransferState.paused ? 'Go on' : 'Pause',
            icon: coming.state == TransferState.paused ? Ph.play : Ph.pause,
            onPage: true,
            onTap: () => ref
                .run(PauseMove(id: coming.id, paused: coming.state != TransferState.paused))
                .ignore(),
          )
        else if (!t.isHere)
          YfPrimaryButton(
            label: folder || t.mains.length > 1 ? 'Get everything' : 'Get it',
            icon: Ph.arrowDown,
            trailing: sayBytes(t.size),
            onTap: () => ref.run(Get(t.id)).ignore(),
          )
        else if (!folder)
          YfPrimaryButton(label: 'Open', icon: Ph.arrowSquareOut, onTap: () => open().ignore())
        else if (opener.canShow)
          YfPrimaryButton(
            label: 'Open the folder',
            icon: Ph.folderOpen,
            onTap: () => show().ignore(),
          ),
        // What lies in a folder of its own on this computer is the person's, and stays.
        if (t.isHere && elsewhere && where?['stays'] != true)
          YfQuietButton(
            label: 'Take it off ${sayHere(me)}',
            icon: Ph.minusCircle,
            onPage: true,
            onTap: () => letGo().ignore(),
          ),
      ],
    );
    if (!context.yfWide) return all;
    // A button as wide as a computer's window does not look like one.
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
        child: all,
      ),
    );
  }
}
