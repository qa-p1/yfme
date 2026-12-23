import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import '../ui/when_field.dart';
import '../ui/when_text.dart';
import 'at.dart';
import 'at_do.dart';

/// Above the box while an @ is written: what there is to choose, or what will come of the words that stand there.
class AtStrip extends ConsumerStatefulWidget {
  const AtStrip({
    super.key,
    required this.text,
    required this.off,
    required this.can,
    required this.onPick,
    required this.onDevice,
    required this.onPlain,
  });

  final TextEditingController text;

  /// The person wants the words as they stand.
  final bool off;

  /// What this device can do.
  final bool Function(At) can;
  final ValueChanged<At> onPick;
  final ValueChanged<Device> onDevice;
  final VoidCallback onPlain;

  @override
  ConsumerState<AtStrip> createState() => _AtStripState();
}

class _AtStripState extends ConsumerState<AtStrip> {
  String _asked = '';
  Understood? _when;

  /// What the reader of times makes of it. An answer to words that are gone is of no use.
  void _read(String rest) {
    if (rest == _asked) return;
    _asked = rest;
    _when = null;
    readReminder(ref.read(coreProvider), rest).then((u) {
      if (mounted && _asked == rest) setState(() => _when = u);
    }).ignore();
  }

  String _line(AtCall c) {
    final rest = c.rest;
    if (c.what.opens != null) return 'Opens it';
    switch (c.what) {
      case At.remind:
        _read(rest);
        final u = _when;
        if (rest.isEmpty) return 'Write what and when, or drop it to be asked';
        if (u == null) return ' ';
        if (u.at == null) {
          final there = readPlace(rest, sure: true);
          return there == null
              ? 'Asks you when'
              : placeText(Place(lat: 0, lon: 0, name: there.name, leaving: there.leaving));
        }
        return u.text.trim().isEmpty
            ? '${whenText(u.at!)}. Write what, too'
            : '${whenText(u.at!)}${u.every == null ? '' : '. ${everyText(u.every)}'}';
      case At.place:
        return rest.isEmpty
            ? 'Write a name, or drop it to be asked'
            : 'Keeps where you are as “$rest”';
      case At.todo:
        return rest.isEmpty ? 'Write what' : 'Goes to your to-dos';
      case At.list || At.shopping:
        final n = itemsIn(rest).items.length;
        return n == 0
            ? 'Write the things with commas between'
            : c.what == At.list
            ? '${sayCount(n, 'thing')} to tick off'
            : '${sayCount(n, 'thing')} for the shopping list';
      case At.way:
        return rest.isEmpty
            ? 'Write where to, or drop it to see your places'
            : 'To $rest, in your maps';
      case At.find:
        return rest.isEmpty ? 'Write what' : 'Looks for “$rest”';
      case At.note:
        return rest.isEmpty ? 'Opens a new one' : 'Kept as a note';
      case At.later:
        return 'Asks you for the day';
      case At.wifi:
        return rest.isEmpty ? 'Asks you for its name and password' : 'Shows it to you first';
      default:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.text,
    builder: (context, _) {
      if (widget.off) return const SizedBox.shrink();
      final call = AtCall.of(widget.text.text);
      if (call != null && widget.can(call.what)) return _box(context, [_call(context, call)]);
      final now = atBeingWritten(widget.text.value);
      if (now == null) return const SizedBox.shrink();
      final begin = now.begin.toLowerCase();
      final devices = [
        for (final d in ref.now((s) => s.devices))
          if (d.hasScreen && d.name.toLowerCase().replaceAll(' ', '-').startsWith(begin)) d,
      ];
      final all = At.like(begin).where(widget.can);
      final rows = [
        for (final a in all)
          _row(
            context,
            icon: a.icon,
            name: '@${a.name}',
            detail: a.example.isEmpty ? a.label : a.example,
            onTap: () => widget.onPick(a),
          ),
        for (final d in devices)
          _row(
            context,
            icon: iconOfDevice(d.kind, home: d.home),
            name: '@${d.name}',
            detail: 'only there',
            onTap: () => widget.onDevice(d),
          ),
      ];
      return rows.isEmpty ? const SizedBox.shrink() : _box(context, rows);
    },
  );

  Widget _box(BuildContext context, List<Widget> rows) {
    // Room for the chat is left, also over a keyboard.
    final free = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: const EdgeInsets.only(bottom: YfSpace.s),
      child: Material(
        color: context.yf.surface,
        borderRadius: BorderRadius.circular(YfRadii.card),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: (free * .34).clamp(56, 264)),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(YfSpace.xs + 2),
            children: rows,
          ),
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String name,
    required String detail,
    required VoidCallback onTap,
  }) {
    final p = context.yf;
    return YfPress(
      onTap: onTap,
      radius: YfRadii.quiet,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: YfSize.minTap),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: YfSpace.s, vertical: YfSpace.xs),
          child: Row(
            spacing: YfSpace.m,
            children: [
              Icon(icon, size: 22, color: p.accentText),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: name,
                    style: YfType.strong.copyWith(color: p.ink),
                    children: [
                      TextSpan(
                        text: '  $detail',
                        style: YfType.caption.copyWith(color: p.inkSoft),
                      ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _call(BuildContext context, AtCall c) {
    final p = context.yf;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: YfSpace.s),
      child: Row(
        spacing: YfSpace.m,
        children: [
          Icon(c.what.icon, size: 22, color: p.accentText),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.what.label, style: YfType.strong.copyWith(color: p.ink)),
                  Text(
                    _line(c),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.caption.copyWith(color: p.inkSoft),
                  ),
                ],
              ),
            ),
          ),
          YfIconButton(icon: Ph.x, label: 'Keep it as plain text', onTap: widget.onPlain),
        ],
      ),
    );
  }
}
