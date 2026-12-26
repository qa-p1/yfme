import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'kind.dart';
import 'say.dart';
import 'sound_wave.dart';
import 'thing_card.dart';
import 'thing_picture.dart';
import 'thing_words.dart';

/// What is inside a [ThingCard]: one look for each kind, and below it how the thing is doing.
class ThingBody extends StatelessWidget {
  const ThingBody({super.key, required this.card, required this.tinted});

  final ThingCard card;

  /// It stands on the tinted card, so tiles in it are white.
  final bool tinted;

  Thing get t => card.thing;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final (parts, spoken) = switch (t.kind) {
      'reel' || 'video' => (_video(context), false),
      'photo' || 'drawing' || 'scan' when pictureOf(t) != null => (_photo(context), false),
      'link' => (_link(context), false),
      'voice' || 'sound' => (_voice(context), false),
      'event' => (_event(context), false),
      'list' => (_list(context), false),
      'note' => (_note(context), false),
      'place' => (_place(context), false),
      'contact' => (_contact(context), false),
      'code' => (_code(context), false),
      'sum' => (_sum(context), false),
      'text' || 'clip' when t.mains.isEmpty => (_text(context), false),
      'folder' => (_file(context, folder: true), true),
      _ => (_file(context), true),
    };
    final note = t.note.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: YfSpace.cards,
      children: [
        ...parts,
        if (note.isNotEmpty)
          Text(
            note,
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: YfType.body.copyWith(color: p.ink),
          ),
        if (!spoken && card.transfer != null && _moveText != null) _Moving(card, _moveText!),
        ?_state(context),
      ],
    );
  }

  String? get _moveText =>
      card.transfer == null ? null : sayMove(card.transfer!, card.devices, there: false);

  Widget _title(BuildContext context, String text) => Text(
    text,
    maxLines: 4,
    overflow: TextOverflow.ellipsis,
    style: YfType.strong.copyWith(color: context.yf.ink),
  );

  // ---- how it is doing ----

  Widget? _state(BuildContext context) {
    final bad = card.problem;
    if (bad != null) return _Problem(bad, again: card.on.again, tinted: tinted);
    if (t.saveState == 'saving' || t.saveState == 'wait') {
      return CardPill('Saving it now', icon: Ph.downloadSimple, tinted: tinted);
    }
    final moving = card.transfer != null && card.transfer!.state != TransferState.done;
    if (moving || t.mains.isEmpty || t.isHere) return null;
    final at = _holder;
    return CardPill(
      at.isEmpty ? 'Not on this device' : 'On $at',
      icon: Ph.hardDrives,
      quiet: true,
      tinted: tinted,
    );
  }

  /// A device that has all of it: one that says so, or else the one it came from.
  String get _holder {
    for (final d in card.devices.all.skip(1)) {
      if (object(t.f['on/${d.id}'])['all'] == true) return d.name;
    }
    return card.mine ? '' : card.devices.name(t.by);
  }

  // ---- the kinds ----

  List<Widget> _video(BuildContext context) {
    final host = t.link?.host ?? '';
    final reel = t.kind == 'reel';
    final ms = t.main?.ms;
    final name = t.title.trim();
    return [
      ThingPicture.of(
        t,
        height: card.pictureHeight ?? (card.short ? 170 : 230),
        color: context.yf.raised,
        play: t.mains.isNotEmpty,
        pills: [
          YfPill(reel ? 'Reel' : 'Video', icon: iconOfHost(host), onPicture: true),
          if (ms != null) YfPill(sayLength(ms), onPicture: true),
        ],
      ),
      _title(context, name.isNotEmpty ? name : (host.isEmpty ? t.name : 'From $host')),
    ];
  }

  List<Widget> _photo(BuildContext context) {
    final n = t.mains.length;
    final total = t.fact('total');
    final ends = _warrantyEnd(t);
    final shape = pictureOf(t)?.shape ?? 1;
    final named = t.title.trim().isNotEmpty;
    return [
      ThingPicture.of(
        t,
        // A receipt is read, not looked at. A group shows one of its pictures, a picture alone its own shape.
        height: card.pictureHeight != null
            ? card.pictureHeight!
            : total != null
            ? 130
            : n > 1
            ? 190
            : (258 / shape).clamp(120, card.short ? 170 : 230).toDouble(),
        color: context.yf.raised,
        pills: [
          if (n > 1)
            YfPill(
              sayCount(n, t.mains.every((f) => f.mime.startsWith('image/')) ? 'photo' : 'thing'),
              icon: Ph.image,
              onPicture: true,
            ),
        ],
      ),
      if (named || total != null)
        _title(context, [if (named) t.title.trim() else 'Receipt', ?total].join(', ')),
      if (ends != null)
        CardPill(
          'Warranty ends ${sayDate(ends, year: true)}',
          icon: Ph.shieldCheck,
          tinted: tinted,
        ),
    ];
  }

  List<Widget> _link(BuildContext context) {
    final picture = pictureOf(t);
    final host = t.link?.host ?? '';
    final page = t.f['page'] is Map || t.files.any((f) => f.role == 'page');
    final name = t.title.trim();
    return [
      if (picture != null)
        ThingPicture.of(t, height: card.pictureHeight ?? 120, color: context.yf.raised),
      if (name.isEmpty && picture == null)
        _Tile(
          leading: _badge(context, Ph.link),
          title: host.isEmpty ? t.words : host,
          detail: t.link?.url,
        )
      else
        _title(context, name.isEmpty ? host : name),
      if (page && t.isHere)
        CardPill('Saved, works offline', icon: Ph.check, tinted: tinted)
      else if (name.isNotEmpty && host.isNotEmpty)
        Text(host, style: YfType.caption.copyWith(color: context.yf.inkSoft)),
    ];
  }

  List<Widget> _voice(BuildContext context) {
    final p = context.yf;
    final first = t.said.firstOrNull?.text ?? '';
    final title = t.kind == 'sound' ? t.name : '';
    return [
      Row(
        spacing: YfSpace.cards,
        children: [
          YfIconButton(
            icon: card.playing ? PhFill.pause : PhFill.play,
            label: card.playing ? 'Pause' : 'Play ${nameOfKind(t.kind)}',
            filled: true,
            size: 46,
            onTap: card.on.play,
          ),
          Expanded(
            child: SoundWave(levels: card.wave, part: card.played),
          ),
          Text(sayLength(t.main?.ms ?? 0), style: YfType.caption.copyWith(color: p.inkSoft)),
        ],
      ),
      if (title.isNotEmpty) _title(context, title),
      if (first.isNotEmpty)
        Text(
          '“$first”',
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: YfType.body.copyWith(color: p.ink),
        ),
    ];
  }

  List<Widget> _event(BuildContext context) {
    final p = context.yf;
    final r = t.remind;
    final done = t.yes('remind_done') && r?.every == null;
    final later = momentOr(t.f['remind_later']);
    final when = done
        ? 'Done'
        : later != null
        ? sayWhen(later)
        : r?.at != null
        ? sayWhen(r!.at!)
        : r?.place != null
        ? '${r!.place!.leaving ? 'When you leave' : 'At'} ${r.place!.name}'
        : r?.on != null
        ? 'When you are at ${card.devices.name(r!.on)}'
        : 'To do';
    return [
      _Tile(
        leading: _badge(context, done ? Ph.check : Ph.bell, size: YfSize.badge),
        title: t.name,
        detail: when,
      ),
      if (card.origin.isNotEmpty)
        Text(
          'Made from your ${nameOfKind(card.origin)}',
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
    ];
  }

  static const _most = 8;

  List<Widget> _list(BuildContext context) {
    final p = context.yf;
    final lines = tickLines(t.words);
    final left = lines.length - _most;
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (t.title.trim().isNotEmpty) Text(t.title, style: YfType.title.copyWith(color: p.ink)),
          for (final (field, line) in lines.take(left > 1 ? _most : lines.length))
            TickLine(
              line,
              done: t.yes(field),
              onTap: card.on.tick == null ? null : () => card.on.tick!(field, !t.yes(field)),
            ),
          if (left > 1)
            Padding(
              padding: const EdgeInsets.only(top: YfSpace.xs),
              child: Text('and $left more', style: YfType.caption.copyWith(color: p.inkSoft)),
            ),
        ],
      ),
    ];
  }

  List<Widget> _note(BuildContext context) {
    final p = context.yf;
    final opens = momentOr(t.f['opens']);
    if (opens != null && opens.isAfter(Clock.now())) {
      return [
        _Tile(
          leading: _badge(context, Ph.envelopeSimple),
          title: t.name,
          detail: 'Opens on ${sayDate(opens, year: true)}',
        ),
      ];
    }
    final lines = noteLines(t).take(5).toList();
    return [
      if (t.title.trim().isNotEmpty) Text(t.title, style: YfType.title.copyWith(color: p.ink)),
      if (lines.isNotEmpty)
        Text(
          lines.join('\n'),
          maxLines: 6,
          overflow: TextOverflow.ellipsis,
          style: YfType.body.copyWith(color: p.ink),
        ),
    ];
  }

  List<Widget> _place(BuildContext context) => [
    _Tile(
      leading: _badge(context, Ph.mapPin),
      title: t.title.isNotEmpty ? t.title : (t.place?.name ?? 'A place'),
      detail: t.words.trim(),
    ),
  ];

  List<Widget> _contact(BuildContext context) => [
    _Tile(
      leading: _badge(context, Ph.user),
      title: t.name,
      detail: t.words.trim().split('\n').where((l) => l != t.name).take(2).join(', '),
    ),
  ];

  List<Widget> _code(BuildContext context) {
    final p = context.yf;
    // A Wi-Fi that was kept. Its password stays off the chat.
    if (isWifi(t)) {
      return [
        _Tile(
          leading: _badge(context, Ph.wifiHigh),
          title: t.title.trim().isEmpty ? 'A Wi-Fi' : t.title,
          detail: wifiLine,
        ),
      ];
    }
    if (isShopCard(t)) {
      return [
        _Tile(
          leading: _badge(context, Ph.barcode),
          title: t.title.trim().isEmpty ? 'A shop card' : t.title,
          detail: 'Tap to show it at the till',
        ),
      ];
    }
    final copy = card.on.copy;
    return [
      YfPress(
        onTap: copy,
        radius: YfRadii.chip,
        color: p.raised,
        label: copy == null ? null : 'Copy the code',
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: YfSize.minTap),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: YfSpace.m, vertical: YfSpace.cards),
            child: Row(
              spacing: YfSpace.s,
              children: [
                Expanded(
                  child: Text(
                    t.words,
                    maxLines: 10,
                    overflow: TextOverflow.ellipsis,
                    style: codeStyle(context),
                  ),
                ),
                if (copy != null) Icon(Ph.copy, size: 18, color: p.inkSoft),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _sum(BuildContext context) {
    final p = context.yf;
    final answer = object(t.f['answer']);
    final date = DateTime.tryParse(str(answer['date']));
    return [
      Text(t.words, style: YfType.body.copyWith(color: p.ink)),
      if (str(answer['text']).isNotEmpty)
        Text(str(answer['text']), style: YfType.headline.copyWith(color: p.accentText)),
      if (date != null)
        Text('Rates of ${sayDate(date)}', style: YfType.caption.copyWith(color: p.inkSoft)),
    ];
  }

  List<Widget> _text(BuildContext context) {
    final p = context.yf;
    return [
      Text(
        t.words,
        maxLines: 14,
        overflow: TextOverflow.ellipsis,
        style: YfType.body.copyWith(color: p.ink),
      ),
      if (t.f['clip'] != null && !card.mine)
        CardPill('Copied on ${card.devices.name(t.by)}', icon: Ph.copy, tinted: tinted),
    ];
  }

  List<Widget> _file(BuildContext context, {bool folder = false}) {
    final n = t.mains.length;
    final main = t.main;
    final move = card.transfer;
    final ext = main?.ext ?? '';
    final size = sayBytes(t.size);
    final detail = [
      if (folder && main?.count != null) sayCount(main!.count!, 'file'),
      if (!folder && n > 1) sayCount(n, 'file'),
      if (t.size > 0) size,
      if (move != null && move.state != TransferState.failed)
        sayMove(move, card.devices)!
      else if (!folder && ext == 'pdf' && n == 1 && main?.count != null)
        sayCount(main!.count!, 'page'),
    ].join(', ');
    return [
      Row(
        spacing: YfSpace.m,
        children: [
          Expanded(
            child: _Tile(
              leading: folder
                  ? const YfBadge(Ph.folder, size: FileBadge.size, filled: true)
                  : FileBadge(ext),
              title: t.name,
              detail: detail,
            ),
          ),
          ?_moveButton(card),
        ],
      ),
    ];
  }

  Widget _badge(BuildContext context, IconData icon, {double size = FileBadge.size}) =>
      YfBadge(icon, size: size, color: tinted ? context.yf.surface : null);
}

/// Pause while it moves, go on after that. Nothing while it only waits: it goes on by itself.
Widget? _moveButton(ThingCard card) {
  final t = card.transfer;
  final act = card.on.pause;
  // The saving of a link does not stop halfway.
  if (t == null || act == null || t.saves) return null;
  return switch (t.state) {
    TransferState.moving => YfIconButton(icon: Ph.pause, label: 'Pause', onTap: () => act(t, true)),
    TransferState.paused => YfIconButton(icon: Ph.play, label: 'Go on', onTap: () => act(t, false)),
    _ => null,
  };
}

/// Where a thing on its way stands: `62% to Desk PC`, `62% here`, `waits for Wi-Fi`. Null when it is done. Without
/// [there] it begins a line of its own.
String? sayMove(Transfer t, CardDevices devices, {bool there = true}) {
  final to = t.to == null || t.to == devices.me ? '' : devices.name(t.to);
  final from = devices.name(t.from);
  final part = sayPart(t.part);
  // A link: until its size is known "Saving it now" says it all.
  if (t.saves && (t.size == 0 || t.state != TransferState.moving)) return null;
  final text = switch (t.state) {
    TransferState.moving => to.isEmpty ? '$part here' : '$part to $to',
    TransferState.paused => 'paused at $part',
    TransferState.waiting => switch (t.why) {
      'wifi' => 'waits for Wi-Fi',
      'battery' => 'waits for the charger',
      'relay' => 'waits for a direct way',
      'asleep' =>
        'waits until ${[to, from, 'the other device'].firstWhere((x) => x.isNotEmpty)} wakes',
      _ => 'waits for its turn',
    },
    TransferState.failed || TransferState.done => null,
  };
  return text == null || there ? text : text[0].toUpperCase() + text.substring(1);
}

/// When the warranty on a receipt ends, from the day on it and its months.
DateTime? _warrantyEnd(Thing t) {
  final months = int.tryParse(t.fact('warranty') ?? '');
  final from = DateTime.tryParse(t.fact('date') ?? '');
  if (months == null || from == null) return null;
  final last = DateTime(from.year, from.month + months + 1, 0);
  return DateTime(last.year, last.month, from.day > last.day ? last.day : from.day);
}

/// The first words of a note, paragraph by paragraph, without pictures and files.
Iterable<String> noteLines(Thing t) sync* {
  final parts = [
    for (final e in t.f.entries)
      if (e.key.startsWith('p/') && e.value is Map) object(e.value),
  ]..sort((a, b) => str(a['o']).compareTo(str(b['o'])));
  if (parts.isEmpty) yield* t.words.split('\n').where((l) => l.trim().isNotEmpty);
  for (final p in parts) {
    final s = str(p['s']).trim();
    if (s.isEmpty) continue;
    yield p['t'] == 'check' ? '${p['done'] == true ? '✓' : '○'} $s' : s;
  }
}

/// Text in a fixed-width face.
TextStyle codeStyle(BuildContext context) => TextStyle(
  fontFamily: 'monospace',
  // iPhones, Macs and Windows have no face of that name.
  fontFamilyFallback: const ['Menlo', 'Consolas', 'Courier New'],
  fontSize: YfType.caption.fontSize,
  height: YfType.body.height,
  color: context.yf.ink,
);

/// A line of a list with its tick.
class TickLine extends StatelessWidget {
  const TickLine(this.text, {super.key, required this.done, this.onTap});

  final String text;
  final bool done;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Semantics(
      checked: done,
      child: YfPress(
        onTap: onTap,
        radius: YfRadii.pill,
        haptic: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: YfSize.minTap),
          child: Row(
            spacing: YfSpace.s,
            children: [
              Icon(
                done ? PhFill.checkCircle : Ph.circle,
                size: 22,
                color: done ? p.accent : p.inkSoft,
              ),
              Expanded(
                child: Text(
                  text,
                  style: YfType.body.copyWith(
                    color: done ? p.inkSoft : p.ink,
                    decoration: done ? TextDecoration.lineThrough : null,
                    decorationColor: p.inkSoft,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small fact on a card. The kit's `YfPill` does not know the tinted card, on which this one is white.
class CardPill extends StatelessWidget {
  const CardPill(this.label, {super.key, this.icon, this.tinted = false, this.quiet = false});

  final String label;
  final IconData? icon;
  final bool tinted;

  /// Says where it is, not that something is good.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final fg = quiet && !tinted ? p.inkSoft : p.accentText;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: YfSpace.xs),
        decoration: BoxDecoration(
          color: tinted
              ? p.surface
              : quiet
              ? p.raised
              : p.accentSoft,
          borderRadius: BorderRadius.circular(YfRadii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            if (icon != null) Icon(icon, size: 14, color: fg),
            Flexible(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: YfType.small.copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.leading, required this.title, this.detail});

  final Widget leading;
  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Row(
      spacing: YfSpace.m,
      children: [
        // As high as the rows of the kit, also with the smaller badge.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: FileBadge.size),
          child: Center(widthFactor: 1, child: leading),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(
                title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: YfType.strong.copyWith(color: p.ink),
              ),
              if (detail?.isNotEmpty ?? false)
                Text(
                  detail!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.caption.copyWith(color: p.inkSoft),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The way of a thing that is no file, in a line of its own.
class _Moving extends StatelessWidget {
  const _Moving(this.card, this.text);
  final ThingCard card;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(text, style: YfType.caption.copyWith(color: context.yf.inkSoft)),
      ),
      ?_moveButton(card),
    ],
  );
}

class _Problem extends StatelessWidget {
  const _Problem(this.problem, {this.again, required this.tinted});

  final CardProblem problem;
  final VoidCallback? again;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final fill = tinted ? p.surface : p.raised;
    Widget button(String label, VoidCallback? onTap) => YfPress(
      onTap: onTap,
      radius: YfRadii.chip,
      color: fill,
      child: Container(
        constraints: const BoxConstraints(minHeight: YfSize.minTap),
        padding: const EdgeInsets.symmetric(horizontal: YfSpace.m, vertical: YfSpace.s),
        alignment: Alignment.center,
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: YfType.strong.copyWith(color: p.ink),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.s,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Icon(Ph.warning, size: 18, color: p.warn),
            Expanded(
              child: Text(problem.text, style: YfType.caption.copyWith(color: p.ink)),
            ),
          ],
        ),
        if (problem.fix != null || again != null)
          Row(
            spacing: YfSpace.s,
            children: [
              if (problem.fix != null && problem.onFix != null)
                Expanded(child: button(problem.fix!, problem.onFix)),
              if (again != null) Expanded(child: button('Try again', again)),
            ],
          ),
      ],
    );
  }
}
