import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/kind.dart';
import '../ui/pictures.dart';
import '../ui/when_text.dart';

/// Something that comes up: a reminder, or a ticket that says when it is.
@immutable
class Coming {
  const Coming({
    required this.thing,
    required this.title,
    this.at,
    this.place,
    this.on,
    this.every,
    this.found = false,
    this.seat,
  });

  factory Coming.fromJson(Map<String, Object?> j) => Coming(
    thing: Thing.fromJson(object(j['thing'])),
    title: str(j['title']),
    at: momentOr(j['at']),
    place: j['place'] == null ? null : Place.fromJson(object(j['place'])),
    on: j['on'] as String?,
    every: j['every'] as String?,
    found: j['why'] == 'found',
    seat: j['seat'] as String?,
  );

  final Thing thing;
  final String title;
  final DateTime? at;
  final Place? place;
  final String? on;
  final String? every;

  /// yfme read it in a ticket; nobody wrote a reminder.
  final bool found;
  final String? seat;

  /// When what it is about happens. A warranty is said some weeks before it ends.
  DateTime? get day {
    final months = int.tryParse(thing.fact('warranty') ?? '');
    final bought = DateTime.tryParse(thing.fact('date') ?? '');
    if (found || months == null || bought == null || at == null) return at;
    final last = DateTime(bought.year, bought.month + months + 1, 0).day;
    final ends = DateTime(
      bought.year,
      bought.month + months,
      bought.day < last ? bought.day : last,
    );
    return ends.isAfter(at!) && ends.difference(at!).inDays < 100 ? ends : at;
  }

  IconData get icon {
    if (place != null) return Ph.mapPin;
    if (thing.fact('train') != null) return Ph.train;
    if (thing.fact('seat') != null) return Ph.ticket;
    if (thing.fact('warranty') != null) return Ph.shieldCheck;
    if (thing.fact('ingredient') != null) return Ph.cookingPot;
    if (on != null) return Ph.desktop;
    return iconOfKind(thing.kind);
  }

  /// Where a tap leads: to the thing, or to the reminder when it is nothing else.
  String get route => thing.kind == 'event' ? '/remind?thing=${thing.id}' : '/thing/${thing.id}';

  String detail(CoreState s) => [
    if (place != null)
      placeText(place!)
    else ...[
      if (day != null) whenText(day!),
      if (on != null) 'at ${on == s.me.id ? 'this computer' : s.nameOf(on)}',
      if (every != null)
        everyText(every)
            .toLowerCase()
            .replaceFirst('monday', 'Monday')
            .replaceFirst('friday', 'Friday'),
    ],
    if (seat != null) 'seat $seat',
    if (found) 'found in your ticket',
  ].join(', ').replaceFirstMapped(RegExp('^at '), (_) => 'When you sit down at ');
}

/// The next one with its tick, filled the more the nearer it is, and the others below.
List<Widget> comingCards(List<Coming> all) => [
  if (all.isNotEmpty) _Next(all.first),
  if (all.length > 1) YfCard.rows([for (final c in all.skip(1)) _Line(c)], gap: YfSpace.m),
];

/// How near it is, of the five days before.
double _near(DateTime at) {
  const all = Duration(days: 5);
  return (1 - at.difference(Clock.now()).inMinutes / all.inMinutes).clamp(0, 1).toDouble();
}

class _Next extends ConsumerWidget {
  const _Next(this.c);
  final Coming c;

  @override
  Widget build(BuildContext context, WidgetRef ref) => YfCard(
    progress: c.at == null ? null : _near(c.at!),
    active: false,
    child: Row(
      spacing: YfSpace.m,
      children: [
        Expanded(
          child: YfRow(
            icon: c.thing.kind == 'event' ? Ph.bell : c.icon,
            title: c.title,
            detail: ref.now(c.detail),
            trailing: const SizedBox.shrink(),
            onTap: () => context.push(c.route),
          ),
        ),
        // A ticket goes by itself, once its day is over.
        if (!c.found)
          YfIconButton(
            icon: Ph.check,
            label: 'Done',
            filled: true,
            onTap: () => ref.run(RemindDone(c.thing.id)),
          ),
      ],
    ),
  );
}

class _Line extends ConsumerWidget {
  const _Line(this.c);
  final Coming c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final small = c.found || c.thing.fact('warranty') != null ? null : c.thing.thumb();
    final image = small == null ? null : Pictures.of(context)(small);
    return YfRow(
      icon: c.icon,
      title: c.title,
      detail: ref.now(c.detail),
      onTap: () => context.push(c.route),
      trailing: image == null
          ? const SizedBox.shrink()
          : ClipRRect(
              borderRadius: BorderRadius.circular(YfRadii.pill),
              child: Image(
                image: image,
                width: 44,
                height: 44,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
    );
  }
}

/// A line that can be ticked: a reminder without a time, or a line of a list.
@immutable
class ToDo {
  const ToDo({
    required this.thing,
    this.line,
    required this.text,
    this.done = false,
    this.list = '',
  });

  factory ToDo.fromJson(Map<String, Object?> j) => ToDo(
    thing: str(j['thing']),
    line: j['line'] as String?,
    text: str(j['text']),
    done: yes(j['done']),
    list: str(j['list']),
  );

  final String thing;

  /// The field that ticks it; null for a reminder.
  final String? line;
  final String text;
  final bool done;
  final String list;

  Command tick() => line != null
      ? SetField(thing, line!, done ? null : true)
      : done
      ? SetField(thing, 'remind_done', null)
      : RemindDone(thing);
}
