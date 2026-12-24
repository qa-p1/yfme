import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/old_card.dart';
import '../ui/pictures.dart';
import '../ui/say.dart';
import '../ui/wide_page.dart';
import 'bell_card.dart';
import 'coming.dart';
import 'later_sheet.dart';

/// What comes up, what is to do, what waits for a day, and something old.
class RememberPage extends ConsumerStatefulWidget {
  const RememberPage({super.key, this.later});

  /// Opens with the sheet for a note that waits for its day, with these words in it.
  final String? later;

  @override
  ConsumerState<RememberPage> createState() => _RememberPageState();
}

class _RememberPageState extends ConsumerState<RememberPage> {
  @override
  void initState() {
    super.initState();
    final later = widget.later;
    if (later == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showYfSheet<void>(context, builder: (_) => LaterSheet(text: later)).ignore();
    });
  }

  static const _ask = Ask('reminders');

  @override
  Widget build(BuildContext context) {
    final answer = ref.watch(askProvider(_ask));
    final a = answer.value;
    final wide = context.yfWide;
    void add() => context.push('/remind');
    Widget page(String title, List<Widget> children) => wide
        ? WidePage(
            title: title,
            actions: [LoudButton(label: 'New reminder', icon: Ph.plus, onTap: add)],
            children: children,
          )
        : YfPage(
            title: 'Remember',
            actions: [YfIconButton(icon: Ph.plus, label: 'New reminder', filled: true, onTap: add)],
            children: children,
          );
    if (a == null) {
      return page('Remember', [
        if (answer.hasError)
          YfEmpty(
            icon: Ph.warning,
            title: 'It could not be read',
            detail: failureOf(answer.error!).text,
            action: YfQuietButton(
              label: 'Try again',
              onPage: true,
              expand: false,
              onTap: () => ref.invalidate(askProvider(_ask)),
            ),
          )
        else
          const Padding(
            padding: EdgeInsets.all(YfSpace.xxl),
            child: Center(child: CircularProgressIndicator()),
          ),
      ]);
    }
    final coming = listOf(a['coming'], (x) => Coming.fromJson(object(x)));
    final todo = listOf(a['todo'], (x) => ToDo.fromJson(object(x)));
    final later = listOf(a['later'], object);
    final n = coming.length;
    final headline = n == 0 ? 'Nothing coming up' : '${sayCount(n, 'thing')} coming up';
    final empty = n == 0 && todo.isEmpty && later.isEmpty;
    if (!wide) {
      return page(headline, [
        if (empty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: YfSpace.xl),
            child: _Empty(add: add),
          )
        else
          Text(headline, style: YfType.headline.copyWith(color: context.yf.ink)),
        if (n > 0 && BellCard.has(ref)) const BellCard(),
        ...comingCards(coming),
        if (todo.isNotEmpty) ...[
          YfSection('To do', note: _done(todo)),
          YfCard(child: _ToDos(todo: todo, tight: true)),
        ],
        YfSection('For later', trailing: _AddLater()),
        _Later(later: later),
        const _OldOne(),
      ]);
    }
    return page(headline, [
      if (empty) _Empty(add: add),
      if (n > 0 && BellCard.has(ref)) const BellCard(),
      CardGrid(
        least: 330,
        most: 2,
        children: [
          if (coming.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: YfSpace.blocks,
              children: comingCards(coming),
            ),
          if (todo.isNotEmpty)
            YfCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: YfSpace.m,
                children: [
                  Semantics(
                    header: true,
                    child: Text('To do', style: YfType.title.copyWith(color: context.yf.ink)),
                  ),
                  _ToDos(todo: todo),
                ],
              ),
            ),
        ],
      ),
      const _ThisDay(),
      YfSection('For later', trailing: _AddLater()),
      _Later(later: later),
      const _OldOne(unlessPictures: true),
    ]);
  }

  static String _done(List<ToDo> all) => '${all.where((t) => t.done).length} of ${all.length}';
}

class _Empty extends StatelessWidget {
  const _Empty({required this.add});
  final VoidCallback add;

  @override
  Widget build(BuildContext context) => YfEmpty(
    icon: Ph.bell,
    title: 'Nothing to remember',
    detail: 'Write it as you would say it: “dentist tomorrow at half nine”.',
    action: YfQuietButton(
      label: 'New reminder',
      icon: Ph.plus,
      onPage: true,
      expand: false,
      onTap: add,
    ),
  );
}

/// The to-dos, each with its tick.
class _ToDos extends ConsumerWidget {
  const _ToDos({required this.todo, this.tight = false});
  final List<ToDo> todo;
  final bool tight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    // A long list shows what is open first; the core has put it in order.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final t in todo)
          MergeSemantics(
            child: Semantics(
              checked: t.done,
              child: YfPress(
                key: ValueKey('${t.thing}/${t.line}'),
                radius: YfRadii.pill,
                haptic: true,
                onTap: () => ref.run(t.tick()),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: tight ? YfSize.minTap : 52),
                  child: Row(
                    spacing: YfSpace.m,
                    children: [
                      Icon(
                        t.done ? PhFill.checkCircle : Ph.circle,
                        size: 24,
                        color: t.done ? p.accent : p.inkSoft,
                      ),
                      Expanded(
                        child: Text(
                          t.text,
                          style: YfType.body.copyWith(color: t.done ? p.inkSoft : p.ink),
                        ),
                      ),
                      if (t.list.isNotEmpty)
                        Text(t.list, style: YfType.caption.copyWith(color: p.inkSoft)),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _AddLater extends StatelessWidget {
  @override
  Widget build(BuildContext context) => YfIconButton(
    icon: Ph.plus,
    label: 'Write something for later',
    onTap: () => showYfSheet<void>(context, builder: (_) => const LaterSheet()),
  );
}

/// Notes that stay closed until their day, and the switch for old things.
class _Later extends ConsumerWidget {
  const _Later({required this.later});
  final List<Map<String, Object?>> later;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.now((s) => s.on('bring_back_old'));
    return YfCard.rows([
      for (final x in later)
        YfRow(
          icon: Ph.hourglass,
          title: 'A note to you',
          detail: 'Opens on ${_day(moment(x['opens']))}',
          trailing: const SizedBox.shrink(),
          onTap: () => showYfToast(context, 'It stays closed until ${_day(moment(x['opens']))}'),
        ),
      YfSwitchRow(
        icon: Ph.sparkle,
        title: 'Bring back old things',
        detail: 'One a day, in the morning',
        value: on,
        onChanged: (v) => ref.run(Setting('bring_back_old', v)),
      ),
    ]);
  }

  /// The year only when it is more than a year away.
  static String _day(DateTime at) => sayDate(at, year: -daysAgo(at) > 365);
}

/// The one old thing of today, while the switch above it is on.
class _OldOne extends ConsumerWidget {
  const _OldOne({this.unlessPictures = false});

  /// Not when [_ThisDay] shows it among the pictures of its day.
  final bool unlessPictures;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.now((s) => s.on('bring_back_old'))) return const SizedBox.shrink();
    final a = ref.watch(askProvider(const Ask('old'))).value;
    if (a == null || a['thing'] == null) return const SizedBox.shrink();
    final pictured = Thing.fromJson(object(a['thing'])).thumb() != null;
    if (unlessPictures && a['why'] == 'day' && pictured) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
      child: OldCard(
        a,
        onOpen: (t) => context.push('/thing/${t.id}').ignore(),
        onLetGo: (t) => letGoOld(context, ref, t).ignore(),
      ),
    );
  }
}

/// What was dropped on this day in another year.
class _ThisDay extends ConsumerWidget {
  const _ThisDay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.now((s) => s.on('bring_back_old'))) return const SizedBox.shrink();
    final old = ref.watch(askProvider(const Ask('old'))).value;
    if (old == null || old['why'] != 'day' || old['thing'] == null) return const SizedBox.shrink();
    final at = Thing.fromJson(object(old['thing'])).at;
    final years = Clock.now().year - at.year;
    final day = DateTime(at.year, at.month, at.day);
    final all = ref
        .watch(pageProvider(Query(since: day, until: DateTime(at.year, at.month, at.day + 1))))
        .things;
    final shown = [
      for (final t in all)
        if (t.thumb() != null) t,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        YfSection('On this day', note: '${sayCount(years, 'year')} ago'),
        LayoutBuilder(
          builder: (context, box) {
            // One full line, or two: the last one never stands alone.
            final fit = ((box.maxWidth + YfSpace.m) / (190 + YfSpace.m)).floor().clamp(1, 4);
            final few = shown.length < 2 * fit ? min(shown.length, fit) : 2 * fit;
            return CardGrid(
              least: 190,
              gap: YfSpace.m,
              children: [for (final t in shown.take(few)) _Old(thing: t)],
            );
          },
        ),
      ],
    );
  }
}

class _Old extends StatelessWidget {
  const _Old({required this.thing});
  final Thing thing;

  @override
  Widget build(BuildContext context) {
    final image = Pictures.of(context)(thing.thumb()!);
    return YfPress(
      label: thing.name.isEmpty ? 'A photo of that day' : thing.name,
      radius: YfRadii.primary,
      color: context.yf.surface,
      onTap: () => context.push('/thing/${thing.id}'),
      child: SizedBox(
        height: 180,
        width: double.infinity,
        child: image == null
            ? Icon(Ph.image, color: context.yf.inkFaint)
            : Image(
                image: image,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => Icon(Ph.image, color: context.yf.inkFaint),
              ),
      ),
    );
  }
}
