import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'bubble.dart';
import 'kind.dart';
import 'say.dart';
import 'thing_body.dart';

/// What can be pressed on a card. What is null is not shown.
@immutable
class CardActions {
  const CardActions({
    this.open,
    this.hold,
    this.tick,
    this.pause,
    this.play,
    this.copy,
    this.again,
  });

  final VoidCallback? open;

  /// A long press, or a right click.
  final VoidCallback? hold;

  /// Ticks a line of a list, by the name of its field.
  final void Function(String field, bool on)? tick;

  /// Stops or goes on moving it.
  final void Function(Transfer t, bool pause)? pause;

  /// Plays a voice note in its place, or stops it.
  final VoidCallback? play;
  final VoidCallback? copy;

  /// "Try again", after it failed.
  final VoidCallback? again;
}

/// Why something failed, and the way out.
@immutable
class CardProblem {
  const CardProblem(this.text, {this.fix, this.onFix});
  final String text;
  final String? fix;
  final VoidCallback? onFix;
}

/// The devices as a card needs them: their names and icons by id.
@immutable
class CardDevices {
  const CardDevices(this.all);

  /// This one first, then the others.
  final List<Device> all;

  String get me => all.isEmpty ? '' : all.first.id;
  Device? of(String? id) => all.where((d) => d.id == id).firstOrNull;
  String name(String? id) => of(id)?.name ?? '';
  IconData icon(String? id) {
    final d = of(id);
    return d == null ? Ph.desktop : iconOfDevice(d.kind, home: d.home);
  }

  @override
  bool operator ==(Object other) =>
      other is CardDevices &&
      other.all.length == all.length &&
      [
        for (final (i, d) in all.indexed)
          d.id == other.all[i].id &&
              d.name == other.all[i].name &&
              d.kind == other.all[i].kind &&
              d.home == other.all[i].home,
      ].every((x) => x);
  @override
  int get hashCode => Object.hashAll([for (final d in all) d.id]);
}

/// One thing in the chat, whatever its kind: from this device on the right and tinted, from another one on the left and
/// white. It says whether it is here, on its way, elsewhere, being saved, or what went wrong.
class ThingCard extends StatelessWidget {
  const ThingCard(
    this.thing, {
    super.key,
    required this.devices,
    this.on = const CardActions(),
    this.transfer,
    this.problem,
    this.origin = '',
    this.wave = const [],
    this.played = 0,
    this.playing = false,
    this.short = false,
    this.pictureHeight,
    this.line = true,
    this.selected,
  });

  final Thing thing;
  final CardDevices devices;
  final CardActions on;

  /// Where it stands when it is on its way to or from this device.
  final Transfer? transfer;
  final CardProblem? problem;

  /// The kind of the thing this one was made from.
  final String origin;

  /// The bars of a voice note, how much of it was heard, 0 to 1, and whether it plays now.
  final List<double> wave;
  final double played;
  final bool playing;

  /// Lower pictures, for the wide layouts.
  final bool short;

  /// The height of its picture, where another one than usual fits better.
  final double? pictureHeight;

  /// The line below with the time and the number of devices.
  final bool line;

  /// Null when nothing is being picked.
  final bool? selected;

  static const width = 282.0;

  /// A sum is short.
  static const narrow = 180.0;

  bool get mine => thing.by == devices.me || thing.by.isEmpty;

  @override
  Widget build(BuildContext context) {
    final t = transfer;
    final moving = t != null && t.state != TransferState.done && t.state != TransferState.failed;
    final saving = thing.saveState == 'saving' || thing.saveState == 'wait';
    return LayoutBuilder(
      builder: (context, box) => Align(
        alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        // The list asks for the height, and the card has the one of its content.
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints.tightFor(
            width: (thing.kind == 'sum' ? narrow : width).clamp(0, box.maxWidth * .88).toDouble(),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 5,
            children: [
              Bubble(
                mine: mine,
                tide: moving || saving,
                progress: moving && t.size > 0 ? t.part : null,
                active: moving ? t.state == TransferState.moving : saving,
                onTap: on.open,
                onLongPress: on.hold,
                selected: selected,
                child: ThingBody(card: this, tinted: mine && !moving && !saving),
              ),
              if (line) ThingLine(this, moving: moving || saving),
            ],
          ),
        ),
      ),
    );
  }
}

/// The line below a card: which device it came from, when, and how many devices have all of it.
class ThingLine extends StatelessWidget {
  const ThingLine(this.card, {super.key, this.moving = false});

  final ThingCard card;

  /// While it is on its way the number is not said yet.
  final bool moving;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final t = card.thing;
    final style = YfType.small.copyWith(color: p.inkSoft);
    final from = card.devices.name(t.by);
    final to = card.devices.name(str(t.f['to']));
    final alone = card.devices.all.length < 2;
    final time = sayTime(t.at);
    final said = [
      if (!card.mine && from.isNotEmpty) 'from $from',
      'at $time',
      if (t.pinned) 'pinned',
      if (to.isNotEmpty) 'only for $to',
      if (!moving && !alone) 'on ${sayCount(t.devices, 'device')}',
    ];
    return Semantics(
      label: said.join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: YfSpace.xs),
        child: Row(
          mainAxisAlignment: card.mine ? MainAxisAlignment.end : MainAxisAlignment.start,
          spacing: 5,
          children: [
            if (!card.mine) ...[
              Icon(card.devices.icon(t.by), size: 14, color: p.inkSoft),
              if (from.isNotEmpty)
                Flexible(
                  child: Text(from, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
                ),
            ],
            if (t.pinned) Icon(PhFill.pushPin, size: 13, color: p.accentText),
            if (to.isNotEmpty) ...[
              Icon(Ph.arrowRight, size: 13, color: p.inkSoft),
              Flexible(
                child: Text(to, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
              ),
            ],
            Text(time, style: style),
            if (!moving && !alone) ...[
              Icon(t.devices > 1 ? Ph.checks : Ph.check, size: 15, color: p.accent),
              Text('${t.devices}', style: style),
            ],
          ],
        ),
      ),
    );
  }
}

/// The copies made on one device within an hour, as one line with the newest of them. It opens the clipboard.
class CopiesCard extends StatelessWidget {
  const CopiesCard(this.newest, {super.key, required this.devices, this.count = 1, this.onTap});

  final Thing newest;
  final CardDevices devices;
  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final card = ThingCard(newest, devices: devices);
    final where = newest.by == devices.me ? 'here' : 'on ${devices.name(newest.by)}';
    return LayoutBuilder(
      builder: (context, box) => Align(
        alignment: card.mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints.tightFor(
            width: ThingCard.width.clamp(0, box.maxWidth * .88).toDouble(),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 5,
            children: [
              Bubble(
                mine: card.mine,
                onTap: onTap,
                child: Row(
                  spacing: YfSpace.m,
                  children: [
                    YfBadge(Ph.copy, size: FileBadge.size, color: card.mine ? p.surface : null),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text('Copied $where', style: YfType.strong.copyWith(color: p.ink)),
                          Text(
                            count > 1
                                ? '${sayCopy(newest)}, and ${count - 1} more'
                                : sayCopy(newest),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: YfType.caption.copyWith(color: p.inkSoft),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ThingLine(card, moving: true),
            ],
          ),
        ),
      ),
    );
  }
}

/// A copy in one line.
String sayCopy(Thing t) => switch (t.text('clip')) {
  'picture' => 'A picture',
  'files' => t.mains.length == 1 ? t.mains.first.name : sayCount(t.mains.length, 'file'),
  _ => t.words.trim().replaceAll(RegExp(r'\s+'), ' '),
};
