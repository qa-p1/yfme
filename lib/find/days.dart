import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/kind.dart';
import '../ui/long_page.dart';
import '../ui/say.dart';
import '../ui/thing_picture.dart';
import '../ui/waiting.dart';
import 'tiles.dart';

/// A calendar with the days that have things, the things of one day, and one old thing.
class DaysPage extends ConsumerStatefulWidget {
  const DaysPage({super.key, this.day});

  /// The day that is picked first. Today without it.
  final DateTime? day;

  @override
  ConsumerState<DaysPage> createState() => _DaysPageState();
}

class _DaysPageState extends ConsumerState<DaysPage> {
  late DateTime _day = widget.day ?? Clock.now();
  late DateTime _month = DateTime(_day.year, _day.month);

  /// A day shows its first line of pictures, and all of it when asked.
  bool _all = false;

  @override
  void didUpdateWidget(DaysPage old) {
    super.didUpdateWidget(old);
    if (widget.day != null && widget.day != old.day) _pick(widget.day!);
  }

  void _pick(DateTime day) => setState(() {
    _day = day;
    _month = DateTime(day.year, day.month);
    _all = false;
  });

  @override
  Widget build(BuildContext context) {
    final q = Query(
      since: DateTime(_day.year, _day.month, _day.day),
      until: DateTime(_day.year, _day.month, _day.day + 1),
    );
    final list = ref.watch(pageProvider(q));
    final calendar = _Calendar(
      month: _month,
      day: _day,
      onMonth: (m) => setState(() => _month = m),
      onDay: _pick,
    );
    if (!context.yfWide) return _page(context, q, list, [calendar]);
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 400,
            child: SingleChildScrollView(
              padding: LongPage.edge(context).copyWith(right: 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: YfSpace.blocks,
                children: [
                  const YfTopBar(title: 'Days'),
                  calendar,
                  const _Old(),
                ],
              ),
            ),
          ),
          Expanded(child: _page(context, q, list, const [])),
        ],
      ),
    );
  }

  Widget _page(BuildContext context, Query q, Paged list, List<Widget> above) {
    final wide = above.isEmpty;
    // Not all things of the day may be read yet, but the calendar knows how many there are.
    final days = object(ref.watch(askProvider(_Calendar.ask(_day))).value?['days']);
    final n = wholeOr(days[_key(_day)]) ?? list.things.length;
    final all = _all || wide;
    return LongPage(
      gap: YfSpace.blocks,
      title: wide ? null : 'Days',
      head: [
        ...above,
        YfSection(
          '${dayNames[_day.weekday - 1]} ${sayDate(_day)}',
          trailing: n == 0
              ? null
              : n <= 3 || wide
              ? Text(
                  sayCount(n, 'thing'),
                  style: YfType.caption.copyWith(color: context.yf.inkSoft),
                )
              : _Count(n, open: _all, onTap: () => setState(() => _all = !_all)),
        ),
        if (list.problem != null)
          ListNote(
            icon: Ph.warning,
            title: 'The day could not be read',
            detail: list.problem!.text,
            action: 'Try again',
            onAction: () => ref.read(pageProvider(q).notifier).again().ignore(),
          )
        else if (!list.ready)
          const Waiting()
        else if (list.isEmpty)
          Text(
            daysAgo(_day) < 0 ? 'This day is still to come.' : 'Nothing on this day.',
            style: YfType.body.copyWith(color: context.yf.inkSoft),
          ),
      ],
      onMore: all ? () => ref.read(pageProvider(q).notifier).more().ignore() : null,
      slivers: [
        TileGrid(
          count: all || list.things.length < 3 ? list.things.length : 3,
          height: wide ? 170 : 120,
          gap: YfSpace.s,
          width: 150,
          least: 3,
          tile: (context, i) => PictureTile(list.things[i]),
        ),
      ],
      foot: [if (!wide) const _Old()],
    );
  }
}

String _key(DateTime d) => d.toIso8601String().substring(0, 10);

/// How many things the day has, which also shows all of them.
class _Count extends StatelessWidget {
  const _Count(this.n, {required this.open, required this.onTap});
  final int n;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfPress(
      onTap: onTap,
      radius: YfRadii.pill,
      label: open ? 'Show the first 3' : 'Show all ${sayNumber(n)}',
      child: SizedBox(
        height: YfSize.minTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: YfSpace.xs,
          children: [
            Text(sayCount(n, 'thing'), style: YfType.caption.copyWith(color: p.inkSoft)),
            Icon(open ? Ph.caretUp : Ph.caretDown, size: 16, color: p.inkSoft),
          ],
        ),
      ),
    );
  }
}

/// One month. A dot, two or three below a day say how much there is.
class _Calendar extends ConsumerWidget {
  const _Calendar({
    required this.month,
    required this.day,
    required this.onMonth,
    required this.onDay,
  });

  final DateTime month;
  final DateTime day;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<DateTime> onDay;

  /// The days of the month that [day] is in.
  static Ask ask(DateTime day) => Ask('days', {
    'since': DateTime(day.year, day.month).millisecondsSinceEpoch,
    'until': DateTime(day.year, day.month + 1).millisecondsSinceEpoch,
  });

  static int _dots(int n) => switch (n) {
    0 => 0,
    < 4 => 1,
    < 8 => 2,
    _ => 3,
  };

  Future<void> _jump(BuildContext context) async {
    final to = await showYfSheet<DateTime>(context, builder: (_) => _Months(month));
    if (to != null) onMonth(to);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final days = object(ref.watch(askProvider(ask(month))).value?['days']);
    final sunday = weekStartsOnSunday(
      ref.now((s) => s.settings['week_start'] as String?),
      View.of(context).platformDispatcher.locale.countryCode,
    );
    final first = sunday ? month.weekday % 7 : month.weekday - 1;
    final count = DateTime(month.year, month.month + 1, 0).day;
    final names = [for (var i = 0; i < 7; i++) dayNames[(i + (sunday ? 6 : 0)) % 7]];
    final today = Clock.now();
    final large = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5);

    Widget cell(int i) {
      final n = i - first + 1;
      if (n < 1 || n > count) return const SizedBox.shrink();
      final at = DateTime(month.year, month.month, n);
      final on = _key(at) == _key(day);
      final has = whole(days[_key(at)]);
      final fg = on ? p.onAccent : p.ink;
      return YfPress(
        onTap: () => onDay(at),
        radius: YfRadii.badge,
        selected: on,
        color: on ? p.accent : p.raised,
        label: '${dayNames[at.weekday - 1]} ${sayDate(at)}, ${sayCount(has, 'thing')}',
        child: Container(
          height: 46 * large,
          decoration: _key(at) == _key(today) && !on
              ? BoxDecoration(
                  border: Border.all(color: p.accent, width: 1.5),
                  borderRadius: BorderRadius.circular(YfRadii.badge),
                )
              : null,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text('$n', style: YfType.strong.copyWith(color: fg)),
              Positioned(
                bottom: 5,
                child: Row(
                  spacing: 2,
                  children: [
                    for (var d = 0; d < _dots(has); d++)
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: on ? p.onAccent : p.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return YfCard(
      padding: const EdgeInsets.all(YfSpace.m),
      child: Column(
        spacing: 5,
        children: [
          Row(
            children: [
              YfIconButton(
                icon: Ph.caretLeft,
                label: 'Month before',
                onTap: () => onMonth(DateTime(month.year, month.month - 1)),
              ),
              Expanded(
                child: YfPress(
                  onTap: () => _jump(context),
                  radius: YfRadii.badge,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: YfSize.minTap),
                    child: Center(
                      child: Text(
                        '${monthNames[month.month - 1]}${month.year == today.year ? '' : ' ${month.year}'}',
                        textAlign: TextAlign.center,
                        style: YfType.heading.copyWith(color: p.ink),
                      ),
                    ),
                  ),
                ),
              ),
              YfIconButton(
                icon: Ph.caretRight,
                label: 'Next month',
                onTap: () => onMonth(DateTime(month.year, month.month + 1)),
              ),
            ],
          ),
          const SizedBox(height: 2),
          ExcludeSemantics(
            child: Row(
              children: [
                for (final name in names)
                  Expanded(
                    child: Text(
                      name[0],
                      textAlign: TextAlign.center,
                      style: YfType.small.copyWith(color: p.inkSoft),
                    ),
                  ),
              ],
            ),
          ),
          for (var week = 0; week * 7 < first + count; week++)
            Row(
              spacing: 5,
              children: [for (var i = 0; i < 7; i++) Expanded(child: cell(week * 7 + i))],
            ),
        ],
      ),
    );
  }
}

/// Whether a week starts on Sunday: as it was set, or else as it is usual in the person's country.
bool weekStartsOnSunday(String? set, String? country) => switch (set) {
  'sunday' => true,
  'monday' => false,
  _ => _sunday.contains(country),
};

/// Countries whose calendars start on Sunday, from the Unicode CLDR.
const _sunday = {
  'AG', 'AS', 'BD', 'BR', 'BS', 'BT', 'BW', 'BZ', 'CA', 'CO', 'DM', 'DO', 'ET', 'GT', 'GU', 'HK', //
  'HN', 'ID', 'IL', 'IN', 'JM', 'JP', 'KE', 'KH', 'KR', 'LA', 'MH', 'MM', 'MO', 'MT', 'MX', 'MZ',
  'NI', 'NP', 'PA', 'PE', 'PH', 'PK', 'PR', 'PT', 'PY', 'SA', 'SG', 'SV', 'TH', 'TT', 'TW', 'UM',
  'US', 'VE', 'VI', 'WS', 'YE', 'ZA', 'ZW',
};

/// Goes to a month far away without a tap for each one between.
class _Months extends StatefulWidget {
  const _Months(this.month);
  final DateTime month;

  @override
  State<_Months> createState() => _MonthsState();
}

class _MonthsState extends State<_Months> {
  late int _year = widget.month.year;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Row(
        children: [
          YfIconButton(
            icon: Ph.caretLeft,
            label: 'Year before',
            onTap: () => setState(() => _year--),
          ),
          Expanded(
            child: Text(
              '$_year',
              textAlign: TextAlign.center,
              style: YfType.heading.copyWith(color: context.yf.ink),
            ),
          ),
          YfIconButton(
            icon: Ph.caretRight,
            label: 'Next year',
            onTap: () => setState(() => _year++),
          ),
        ],
      ),
      Wrap(
        spacing: YfSpace.s,
        runSpacing: YfSpace.s,
        children: [
          for (final (i, name) in monthNames.indexed)
            () {
              final on = _year == widget.month.year && i + 1 == widget.month.month;
              final p = context.yf;
              return YfPress(
                onTap: () => Navigator.of(context).pop(DateTime(_year, i + 1)),
                radius: YfRadii.chip,
                selected: on,
                color: on ? p.accent : p.raised,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: YfSize.minTap, minWidth: 92),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: YfSpace.m),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        name,
                        style: YfType.strong.copyWith(color: on ? p.onAccent : p.ink),
                      ),
                    ),
                  ),
                ),
              );
            }(),
        ],
      ),
    ],
  );
}

/// One thing from long ago: of this day, never opened, or pinned once.
class _Old extends ConsumerWidget {
  const _Old();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final a = ref.watch(askProvider(const Ask('old'))).value;
    if (a == null || a['thing'] == null) return const SizedBox.shrink();
    final t = Thing.fromJson(object(a['thing']));
    final years = whole(a['years']);
    final day = a['why'] == 'day';

    Future<void> letGo() async {
      if (await ref.run(Remove([t.id])) == null || !context.mounted) return;
      showYfToast(
        context,
        'It is gone. History has it for 30 days.',
        action: 'Bring back',
        onAction: () => ref.run(BringBack([t.id])).ignore(),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        YfSection(
          day ? 'On this day' : 'From long ago',
          note: day ? '${sayCount(years, 'year')} ago' : sayDate(t.at),
        ),
        YfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.m,
            children: [
              if (pictureOf(t) != null) ExcludeSemantics(child: ThingPicture.of(t, height: 150)),
              Text(
                t.name.isEmpty ? nameOfKind(t.kind) : t.name,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: YfType.strong.copyWith(color: p.ink),
              ),
              Text(_why(t), style: YfType.caption.copyWith(color: p.inkSoft)),
              Row(
                spacing: YfSpace.cards,
                children: [
                  Expanded(
                    child: YfQuietButton(
                      label: 'Open',
                      icon: Ph.arrowSquareOut,
                      onTap: () => openThing(context, t),
                    ),
                  ),
                  Expanded(
                    child: YfQuietButton(label: 'Let it go', icon: Ph.trash, onTap: letGo),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _why(Thing t) {
    final host = t.link?.host ?? '';
    final from = host.isEmpty ? 'You kept this' : 'You kept this from $host';
    return t.yes('opened')
        ? '$from${t.pinned ? ' and pinned it' : ''}.'
        : '$from and never opened it again.';
  }
}
