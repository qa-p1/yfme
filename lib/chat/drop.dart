import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/next_drop.dart';
import '../system/paste.dart';
import '../system/screen_recorder.dart';
import '../system/unlock.dart';
import '../ui/drop_box.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import '../ui/thing_card.dart';
import 'drop_ways.dart';
import 'picked.dart';
import 'unlock.dart';

/// Every way to put something into the chat, and where it goes.
class DropPage extends ConsumerStatefulWidget {
  const DropPage({super.key, this.way});

  /// What opens at once: `photos`, `camera`, `voice` and so on. Null shows all ways in.
  final String? way;

  @override
  ConsumerState<DropPage> createState() => _DropPageState();
}

class _DropPageState extends ConsumerState<DropPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final way = DropWay.of(widget.way);
    if (way != null) WidgetsBinding.instance.addPostFrameCallback((_) => _go(way));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Back to the chat, where the new thing is.
  void _leave() => backToChat(context);

  Future<void> _go(DropWay way) async {
    if (_busy) return;
    setState(() => _busy = true);
    final done = await goIn(context, ref, way, note: _text.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) _leave();
  }

  Future<void> _drop() async {
    if (_text.text.trim().isEmpty) return _focus.requestFocus();
    if (_busy) return;
    setState(() => _busy = true);
    final id = await ref.dropNext(Drop(text: _text.text));
    if (!mounted) return;
    setState(() => _busy = false);
    if (id != null) _leave();
  }

  Future<void> _paste() async {
    try {
      final got = await ref.read(pasteProvider).read();
      if (!mounted) return;
      if (got.files.isNotEmpty) {
        final id = await ref.dropNext(Drop(files: got.files));
        if (id != null && mounted) _leave();
      } else if (got.isEmpty) {
        showYfToast(context, 'Nothing is copied on this device');
      } else {
        insertText(_text, got.text.trim());
        _focus.requestFocus();
      }
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  Future<void> _hide(bool on) async {
    final next = ref.read(nextDropProvider.notifier);
    if (!on) {
      if (ref.read(nextDropProvider).lockAgain) ref.run(const LockNow()).ignore();
      return next.hide(false);
    }
    final open = ref.read(coreProvider).now.lock.open;
    if (await askUnlock(context, ref)) next.hide(true, lockAgain: !open);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final next = ref.watch(nextDropProvider);
    final others = ref.now((s) => CardDevices([...s.devices.where((d) => d.hasScreen)])).all;
    final pin = ref.now((s) => s.lock.pin);
    return YfPage(
      title: 'Drop anything',
      children: [
        if (ref.watch(screenRecordingProvider) != null) const ScreenRecordingCard(),
        _writing(context),
        for (final part in DropPart.values) ...[
          YfSection(part.label),
          _Ways([
            for (final w in DropWay.values)
              if (w.part == part && canGo(ref, w)) w,
          ], onTap: _go),
        ],
        if (others.isNotEmpty) ...[
          const YfSection('Send it to'),
          YfChips<String>(
            choices: [
              const YfChoice('', 'All devices', icon: Ph.devices),
              for (final d in others)
                YfChoice(d.id, d.name, icon: iconOfDevice(d.kind, home: d.home)),
            ],
            value: next.to ?? '',
            onChanged: (id) => ref.read(nextDropProvider.notifier).to(id.isEmpty ? null : id),
          ),
        ],
        YfCard.rows([
          YfSwitchRow(
            icon: Ph.eyeSlash,
            title: 'Hide it',
            detail: pin
                ? 'Shows only after ${ref.watch(lockerProvider.select((s) => s.way))?.name ?? 'your PIN'}'
                : 'Shows only on the Hidden page',
            value: next.hide,
            onChanged: _hide,
          ),
          YfSwitchRow(
            icon: Ph.timer,
            title: 'Remove it after a day',
            value: next.day,
            onChanged: ref.read(nextDropProvider.notifier).day,
          ),
        ], gap: 6),
        Text(
          'Any file, any size, original quality. No limit but your disk. Faster still: write @ in the chat, like '
          '“@reminder call Mum at 5”, or tap the microphone there and say it.',
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
      ],
    );
  }

  Widget _writing(BuildContext context) {
    final p = context.yf;
    final body = YfType.body.copyWith(color: p.ink);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _drop,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _drop,
      },
      // A tap on its buttons is no tap outside, so the keyboard stays.
      child: TextFieldTapRegion(
        child: YfCard(
          padding: const EdgeInsets.all(YfSpace.l + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.m,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
                child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  minLines: 1,
                  maxLines: 8,
                  textCapitalization: TextCapitalization.sentences,
                  style: body,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    contentPadding: EdgeInsets.zero,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: 'Write, or paste a link',
                    hintStyle: body.copyWith(color: p.inkSoft),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: YfSpace.s,
                children: [
                  Flexible(
                    child: YfQuietButton(
                      label: 'Paste link',
                      icon: Ph.link,
                      expand: false,
                      onTap: _paste,
                    ),
                  ),
                  YfIconButton(
                    icon: Ph.arrowUp,
                    label: 'Drop it',
                    filled: true,
                    size: 50,
                    onTap: _drop,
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

/// Ways in side by side, three in a row. Large text needs wider tiles.
class _Ways extends StatelessWidget {
  const _Ways(this.ways, {required this.onTap});
  final List<DropWay> ways;
  final ValueChanged<DropWay> onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final large = MediaQuery.textScalerOf(context).scale(10) > 13;
      final columns = large || box.maxWidth < 330 ? 2 : 3;
      return Column(
        spacing: YfSpace.cards,
        children: [
          for (var i = 0; i < ways.length; i += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: YfSpace.cards,
                children: [
                  for (var j = i; j < i + columns; j++)
                    Expanded(
                      child: j < ways.length
                          ? _Tile(ways[j], onTap: () => onTap(ways[j]))
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile(this.way, {required this.onTap});
  final DropWay way;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfPress(
      onTap: onTap,
      radius: YfRadii.card,
      color: p.surface,
      child: Container(
        constraints: const BoxConstraints(minHeight: 112),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: YfSpace.m),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: YfSpace.cards,
          children: [
            YfBadge(way.icon, size: 48),
            // "Record screen" just fits on one line.
            Text(
              way.label,
              textAlign: TextAlign.center,
              style: YfType.caption.weight(600).copyWith(color: p.ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows while yfme records the screen, wherever the person is in the chat.
class ScreenRecordingCard extends ConsumerStatefulWidget {
  const ScreenRecordingCard({super.key});

  @override
  ConsumerState<ScreenRecordingCard> createState() => _ScreenRecordingCardState();
}

class _ScreenRecordingCardState extends ConsumerState<ScreenRecordingCard> {
  Timer? _clock;

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _stop() async {
    try {
      await ref.read(screenRecordingProvider.notifier).stop();
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final since = ref.watch(screenRecordingProvider);
    if (since == null) {
      _clock?.cancel();
      _clock = null;
      return const SizedBox.shrink();
    }
    _clock ??= Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    final p = context.yf;
    return YfCard(
      child: Row(
        spacing: YfSpace.m,
        children: [
          YfLive(sayLength(Clock.now().difference(since).inMilliseconds)),
          Expanded(
            child: Text('Your screen is recorded', style: YfType.strong.copyWith(color: p.ink)),
          ),
          YfQuietButton(
            label: 'Stop',
            icon: PhFill.stop,
            danger: true,
            expand: false,
            onTap: _stop,
          ),
        ],
      ),
    );
  }
}
