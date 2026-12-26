import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../core/live.dart';
import '../../system/codes.dart';
import '../../system/map_tiles.dart';
import '../../system/maps.dart';
import '../../system/open_file.dart';
import '../../system/paste.dart';
import '../../system/spot_sheet.dart';
import '../../system/way_there.dart';
import '../../ui/kind.dart';
import '../../ui/place_map.dart';
import '../../ui/say.dart';
import '../../ui/thing_body.dart' show codeStyle;
import '../../ui/thing_picture.dart';
import '../../ui/thing_words.dart';
import '../../ui/tool_tiles.dart';
import 'line.dart' show moved;
import 'shop_card.dart';
import 'wifi.dart';

/// Short things with a look of their own: a sum with its answer, code, a reminder, a place, a copy.
class PlainPage extends ConsumerWidget {
  const PlainPage(this.t, {super.key});
  final Thing t;

  @override
  Widget build(BuildContext context, WidgetRef ref) => YfPage(
    title: '',
    maxWidth: context.yfWide ? 760 : YfSize.pageMax,
    actions: [
      YfIconButton(
        icon: t.pinned ? PhFill.pushPin : Ph.pushPin,
        label: t.pinned ? 'Unpin' : 'Pin',
        iconColor: t.pinned ? context.yf.accent : null,
        onTap: () => ref.run(SetField(t.id, 'pinned', t.pinned ? null : true)).ignore(),
      ),
      YfIconButton(
        icon: Ph.dotsThree,
        label: 'More',
        onTap: () => context.push('/hold/${t.id}').ignore(),
      ),
    ],
    children: switch (t.kind) {
      'sum' => [_Sum(t)],
      'event' => [_Event(t)],
      'place' => [_PlaceOf(t)],
      'code' when WifiNet.of(t.words) != null => [WifiOf(t, WifiNet.of(t.words)!)],
      'code' when isShopCard(t) => [ShopCardOf(t)],
      'code' => [
        YfCard(
          child: SavedField(
            t,
            'text',
            style: codeStyle(context),
            hint: 'Code',
            keyboard: TextInputType.multiline,
          ),
        ),
        _Copy(t.words, 'Copy the code'),
      ],
      _ => [_Clip(t)],
    },
  );
}

/// One field of a thing, written in place and saved while typing. What another device writes comes in when nothing is being
/// written here.
class SavedField extends ConsumerStatefulWidget {
  const SavedField(
    this.t,
    this.field, {
    super.key,
    required this.style,
    required this.hint,
    this.value,
    this.save,
    this.keyboard,
    this.onText,
  });

  final Thing t;
  final String field;
  final TextStyle style;
  final String hint;

  /// What stands there, when it is not simply the field.
  final String? value;

  /// The fields to write for a text. Without it, the field alone.
  final Future<Map<String, Object?>> Function(String text)? save;
  final TextInputType? keyboard;
  final ValueChanged<String>? onText;

  @override
  ConsumerState<SavedField> createState() => _SavedFieldState();
}

class _SavedFieldState extends ConsumerState<SavedField> {
  late final _core = ref.read(coreProvider);
  late final _text = TextEditingController(text: _now);
  late String _saved = _now;
  Timer? _timer;

  String get _now => widget.value ?? widget.t.text(widget.field);

  @override
  void initState() {
    super.initState();
    // It is still needed when the page goes.
    _core;
  }

  @override
  void didUpdateWidget(SavedField old) {
    super.didUpdateWidget(old);
    if (_now == _saved || _text.text != _saved) return;
    _saved = _now;
    _text.value = TextEditingValue(
      text: _now,
      selection: _text.selection.isValid
          ? TextSelection.collapsed(offset: moved(_text.text, _now, _text.selection.end))
          : _text.selection,
    );
  }

  Future<void> _save() async {
    _timer?.cancel();
    final text = _text.text;
    if (text == _saved) return;
    final before = _saved;
    _saved = text;
    try {
      final set =
          await widget.save?.call(text) ?? {widget.field: text.trim().isEmpty ? null : text};
      await _core.run(SetFields(widget.t.id, set));
    } on Object catch (e) {
      _saved = before;
      if (mounted) showFailure(context, e);
    }
  }

  @override
  void dispose() {
    _save().ignore();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    maxLines: null,
    keyboardType: widget.keyboard,
    textInputAction: widget.keyboard == TextInputType.multiline ? null : TextInputAction.done,
    style: widget.style,
    onChanged: (text) {
      widget.onText?.call(text);
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 400), () => _save().ignore());
    },
    decoration: InputDecoration(
      hintText: widget.hint,
      hintStyle: widget.style.copyWith(color: context.yf.inkSoft),
      filled: false,
      isCollapsed: true,
      contentPadding: EdgeInsets.zero,
      border: InputBorder.none,
      focusedBorder: InputBorder.none,
    ),
  );
}

class _Copy extends ConsumerWidget {
  const _Copy(this.text, this.label);
  final String text;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) => YfPrimaryButton(
    label: label,
    icon: Ph.copy,
    onTap: () async {
      await ref.read(pasteProvider).put({'text': text});
      if (context.mounted) showYfToast(context, 'Copied');
    },
  );
}

class _Sum extends ConsumerStatefulWidget {
  const _Sum(this.t);
  final Thing t;

  @override
  ConsumerState<_Sum> createState() => _SumState();
}

class _SumState extends ConsumerState<_Sum> {
  late String _text = widget.t.words;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final core = ref.read(coreProvider);
    final got = ref.watch(askProvider(Ask('sum', {'text': _text})));
    final answer = object(_text == widget.t.words ? widget.t.f['answer'] : got.value?['answer']);
    final text = str(answer['text']);
    final date = DateTime.tryParse(str(answer['date']));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        SavedField(
          widget.t,
          'text',
          style: YfType.headline.copyWith(color: p.ink),
          hint: '18% of 129',
          onText: (x) => setState(() => _text = x),
          save: (x) async => {
            'text': x.trim().isEmpty ? null : x,
            'answer': (await core.ask(Ask('sum', {'text': x})))['answer'],
          },
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            text.isEmpty ? 'No answer yet' : text,
            style: text.isEmpty
                ? YfType.body.copyWith(color: p.inkSoft)
                : YfType.display.copyWith(color: p.accentText),
          ),
        ),
        if (date != null)
          Text(
            'Rates of ${sayDate(date)}, from the European Central Bank',
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
        if (text.isNotEmpty) _Copy(text, 'Copy the answer'),
      ],
    );
  }
}

class _Event extends ConsumerWidget {
  const _Event(this.t);
  final Thing t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = t.remind;
    final done = t.yes('remind_done') && r?.every == null;
    final later = momentOr(t.f['remind_later']);
    final origin = str(t.f['of']);
    final from = origin.isEmpty ? null : ref.watch(thingProvider(origin)).value;
    final on = ref.now((s) => s.nameOf(r?.on));
    final when = later != null
        ? sayWhen(later)
        : r?.at != null
        ? sayWhen(r!.at!)
        : r?.place != null
        ? '${r!.place!.leaving ? 'When you leave' : 'At'} ${r.place!.name}'
        : r?.on != null
        ? 'When you are at $on'
        : 'No time set';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        SavedField(
          t,
          'title',
          value: t.name,
          style: YfType.display.copyWith(color: context.yf.ink),
          hint: 'What',
          save: (x) async => {
            'title': x.trim().isEmpty ? null : x.trim(),
            if (r != null) 'remind': r.copyWith(text: x.trim()).toJson(),
          },
        ),
        YfCard.rows([
          YfRow(
            icon: Ph.bell,
            title: when,
            detail: 'Tap to change it',
            onTap: () => context.push('/remind?thing=${t.id}').ignore(),
          ),
          if (from != null)
            YfRow(
              icon: iconOfKind(from.kind),
              title: from.name,
              detail: 'Made from your ${nameOfKind(from.kind)}',
              onTap: () => context.push('/thing/${from.id}').ignore(),
            ),
        ]),
        if (done)
          YfQuietButton(
            label: 'Not done yet',
            icon: Ph.arrowCounterClockwise,
            onPage: true,
            onTap: () => ref.run(SetField(t.id, 'remind_done', null)).ignore(),
          )
        else
          YfPrimaryButton(
            label: 'Done',
            icon: Ph.check,
            onTap: () => ref.run(RemindDone(t.id)).ignore(),
          ),
      ],
    );
  }
}

class _PlaceOf extends ConsumerWidget {
  const _PlaceOf(this.t);
  final Thing t;

  Future<void> _move(BuildContext context, WidgetRef ref, MapSpot spot) async {
    final got = await showYfSheet<ChosenSpot>(
      context,
      builder: (_) => SpotSheet(
        title: spot.hasPoint ? 'Move the pin' : 'Set the pin',
        button: 'Save',
        icon: Ph.check,
        at: spot.hasPoint ? t.place : null,
        name: spot.name,
      ),
    );
    if (got == null) return;
    await ref.run(SetFields(t.id, {'title': got.name, 'place': got.place?.toJson()}));
  }

  Future<void> _copy(BuildContext context, WidgetRef ref) async {
    try {
      await ref
          .read(pasteProvider)
          .put(await ref.read(coreProvider).ask(Ask('copy', {'thing': t.id})));
      if (context.mounted) showYfToast(context, 'Copied, with a link to the map');
    } on Object catch (e) {
      if (context.mounted) showFailure(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final spot = MapSpot.of(t);
    final app = ref.now(mapsOf);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        SavedField(
          t,
          'title',
          value: spot.name,
          style: YfType.display.copyWith(color: p.ink),
          hint: 'A name',
        ),
        SavedField(
          t,
          'text',
          style: YfType.body.copyWith(color: p.ink),
          hint: 'What to remember about it',
          keyboard: TextInputType.multiline,
        ),
        if (spot.hasPoint)
          PlaceMap(
            places: [t.place!],
            tiles: ref.watch(mapTilesProvider),
            height: 300,
            onCredit: () => ref
                .read(fileOpenerProvider)
                .link(Uri.https('www.openstreetmap.org', '/copyright'))
                .catchError((Object e) {
                  if (context.mounted) showFailure(context, e);
                })
                .ignore(),
          ),
        ToolTiles([
          if (!spot.isEmpty)
            Tool(Ph.mapTrifold, 'See on a map', () => ref.goTo(context, spot, way: false).ignore()),
          Tool(
            Ph.mapPin,
            spot.hasPoint ? 'Move the pin' : 'Set the pin',
            () => _move(context, ref, spot).ignore(),
          ),
          if (!spot.isEmpty) Tool(Ph.copy, 'Copy', () => _copy(context, ref).ignore()),
          Tool(Ph.shareNetwork, 'Share', () => context.push('/friend/${t.id}').ignore()),
        ]),
        if (!spot.isEmpty) ...[
          YfPrimaryButton(
            label: 'Show me the way',
            icon: Ph.navigationArrow,
            trailing: app?.label,
            onTap: () => ref.goTo(context, spot).ignore(),
          ),
          if (app != null)
            YfQuietButton(
              label: 'Use other maps',
              icon: Ph.mapTrifold,
              onPage: true,
              onTap: () => ref.goTo(context, spot, ask: true).ignore(),
            ),
        ],
      ],
    );
  }
}

class _Clip extends ConsumerWidget {
  const _Clip(this.t);
  final Thing t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final by = ref.now((s) => s.nameOf(t.by));
    final app = t.text('app');
    final link = t.link;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        Text(
          [
            'Copied ${sayAgo(t.at)}',
            if (by.isNotEmpty) 'on $by',
            if (app.isNotEmpty) 'in $app',
          ].join(' '),
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
        if (t.words.trim().isNotEmpty)
          SelectableText(t.words, style: YfType.body.copyWith(color: p.ink)),
        for (final f in t.mains)
          if (f.mime.startsWith('image/'))
            ThingPicture(f, kind: 'photo', height: 320, fit: BoxFit.contain, color: p.raised)
          else
            Row(
              spacing: YfSpace.m,
              children: [
                FileBadge(f.ext),
                Expanded(
                  child: Text(f.name, style: YfType.strong.copyWith(color: p.ink)),
                ),
                Text(sayBytes(f.size), style: YfType.caption.copyWith(color: p.inkSoft)),
              ],
            ),
        if (t.words.trim().isNotEmpty) _Copy(t.words, 'Copy it'),
        if (link != null)
          YfQuietButton(
            label: 'Open the link',
            icon: Ph.arrowSquareOut,
            onPage: true,
            onTap: () async {
              try {
                await ref.read(fileOpenerProvider).link(Uri.parse(link.url));
              } on Object catch (e) {
                if (context.mounted) showFailure(context, e);
              }
            },
          ),
        YfQuietButton(
          label: 'All copies',
          icon: Ph.clipboardText,
          onPage: true,
          onTap: () => context.push('/clipboard').ignore(),
        ),
      ],
    );
  }
}
