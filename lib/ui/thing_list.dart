import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'say.dart';

/// The chat: days, the newest at the bottom, and only what is seen is built. It begins with the newest day; "Show
/// yesterday", or pulling at the top, opens the rest.
///
/// The list is anchored at the thing that was newest when it opened. What is older grows upwards from there and what is
/// newer downwards, so neither loading nor a new thing moves what a person is reading.
class ThingList extends StatefulWidget {
  const ThingList({
    super.key,
    required this.things,
    required this.item,
    this.copies,
    this.onMore,
    this.end = true,
    this.me = '',
    this.gap = YfSpace.blocks,
    this.padding = const EdgeInsets.symmetric(horizontal: YfSpace.xl),
    this.whole = false,
    this.top,
  });

  /// Newest first, as the core gives them.
  final List<Thing> things;
  final Widget Function(BuildContext context, Thing t) item;

  /// The copies one device made within an hour, as one line: the newest of them, and how many. Null leaves copies out.
  final Widget Function(BuildContext context, Thing newest, int count)? copies;

  /// Reads further back. It is called whenever the end comes near.
  final VoidCallback? onMore;

  /// There is nothing further back.
  final bool end;

  /// This device. What was dropped on it always comes into view.
  final String me;
  final double gap;
  final EdgeInsets padding;

  /// Begins with all days, as when only one kind is shown.
  final bool whole;

  /// Stands above everything, once all of the chat is read.
  final Widget? top;

  @override
  State<ThingList> createState() => _ThingListState();
}

/// One line of the list, newest first.
sealed class _Row {
  const _Row();
}

final class _Day extends _Row {
  const _Day(this.day);
  final DateTime day;
}

final class _One extends _Row {
  const _One(this.thing);
  final Thing thing;
}

final class _Copies extends _Row {
  _Copies(this.newest);
  final Thing newest;
  int count = 1;
}

/// "Show yesterday".
final class _Open extends _Row {
  const _Open(this.label);
  final String label;
}

class _ThingListState extends State<ThingList> {
  final _scroll = ScrollController();
  final _center = GlobalKey();

  /// The newest thing when the list opened. Older ones stand above it, newer ones below.
  DateTime? _anchor;

  /// Where the list ends until the rest is opened.
  DateTime? _from;
  bool _opened = false;

  /// Stay with the newest.
  bool _follow = true;
  bool _going = false;

  /// How many came while the person was reading further up.
  int _unseen = 0;

  List<_Row> _newer = const [];
  List<_Row> _older = const [];

  @override
  void initState() {
    super.initState();
    _opened = widget.whole;
    _arrange();
  }

  @override
  void didUpdateWidget(ThingList old) {
    super.didUpdateWidget(old);
    if (identical(old.things, widget.things) &&
        old.end == widget.end &&
        (old.copies == null) == (widget.copies == null)) {
      return;
    }
    final was = old.things.firstOrNull;
    if (was != null && _anchor != null) {
      final came = widget.things.takeWhile((t) => t.at.isAfter(was.at)).where(_shown).toList();
      if (came.any((t) => t.by == widget.me)) {
        _follow = true;
        _unseen = 0;
        WidgetsBinding.instance.addPostFrameCallback((_) => _keepUp());
      } else if (!_follow) {
        _unseen += came.length;
      }
    }
    _arrange();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _shown(Thing t) => widget.copies != null || t.kind != 'clip';

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  void _arrange() {
    final all = widget.things.where(_shown);
    if (all.isEmpty) {
      _anchor = _from = null;
      _newer = _older = const [];
      return;
    }
    final anchor = _anchor ??= all.first.at;
    final from = _from ??= _dayOf(all.first.at);
    final (newer, older) = (<_Row>[], <_Row>[]);
    final groups = <(String, int), _Copies>{};
    var into = newer;
    DateTime? day;
    Thing? next;
    for (final t in all) {
      final its = _dayOf(t.at);
      if (!_opened && its.isBefore(from)) {
        next = t;
        break;
      }
      if (day != null && its != day) into.add(_Day(day));
      day = its;
      if (!t.at.isAfter(anchor)) into = older;
      if (t.kind == 'clip') {
        final hour = (t.by, t.at.millisecondsSinceEpoch ~/ Duration.millisecondsPerHour);
        final have = groups[hour];
        if (have != null) {
          have.count++;
          continue;
        }
        into.add(groups[hour] = _Copies(t));
      } else {
        into.add(_One(t));
      }
    }
    if (day != null) into.add(_Day(day));
    if (!_opened && (next != null || !widget.end)) {
      final label = next != null && daysAgo(next.at) == 1 ? 'Show yesterday' : 'Show earlier';
      older.add(_Open(label));
    }
    _newer = newer.reversed.toList(growable: false);
    _older = older;
  }

  void _openAll() {
    if (_opened) return;
    setState(() {
      _opened = true;
      _arrange();
    });
    // A little of the day before comes into view, so that the tap shows something.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final at = _scroll.position;
      final to = at.pixels + at.viewportDimension * .4;
      if (to < at.maxScrollExtent) _go(to).ignore();
    });
  }

  Future<void> _go(double to) async {
    if (context.yfCalm) return _scroll.jumpTo(to);
    await _scroll.animateTo(to, duration: YfMotion.standard, curve: YfMotion.curve);
  }

  /// Goes to the newest while the person follows it. How far down that is becomes known only on the way there, so it
  /// looks again when it arrives.
  Future<void> _keepUp() async {
    if (_going) return;
    _going = true;
    for (var i = 0; i < 5; i++) {
      if (!mounted || !_follow || !_scroll.hasClients) break;
      final at = _scroll.position;
      if ((at.pixels - at.minScrollExtent).abs() <= .5) break;
      // The end was guessed further down than it is: nothing else brings the list back from there.
      if (at.pixels < at.minScrollExtent) {
        at.jumpTo(at.minScrollExtent);
      } else {
        await _go(at.minScrollExtent);
      }
    }
    _going = false;
  }

  void _toNewest() {
    setState(() {
      _follow = true;
      _unseen = 0;
    });
    _keepUp().ignore();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    final m = n.metrics;
    // Whoever pulls upwards wants to read there. Where the list comes to rest decides whether it follows again.
    final up = n is UserScrollNotification && n.direction == ScrollDirection.reverse;
    if (up || n is ScrollEndNotification && !_going) {
      final near = !up && m.pixels <= m.minScrollExtent + 48;
      if (near != _follow) {
        setState(() {
          _follow = near;
          if (near) _unseen = 0;
        });
      }
    }
    final pulled = switch (n) {
      OverscrollNotification(:final overscroll, :final dragDetails) =>
        overscroll > 0 && dragDetails != null,
      ScrollUpdateNotification(:final dragDetails) =>
        dragDetails != null && m.pixels > m.maxScrollExtent + 24,
      _ => false,
    };
    if (pulled) _openAll();
    _maybeMore(m);
    return false;
  }

  bool _onMetrics(ScrollMetricsNotification n) {
    if (n.depth != 0) return false;
    final m = n.metrics;
    final past = m.pixels < m.minScrollExtent - .5 && !_scroll.position.isScrollingNotifier.value;
    if (_follow && (past || m.pixels > m.minScrollExtent + .5)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _keepUp().ignore();
      });
    }
    _maybeMore(m);
    return false;
  }

  void _maybeMore(ScrollMetrics m) {
    if (widget.end || widget.onMore == null) return;
    // Until the rest is opened only the newest day matters, and there may be more of it than was read.
    final wants = _opened || _older.lastOrNull is! _Open || widget.things.length < 2;
    if (!wants && _dayOf(widget.things.last.at) != _from) return;
    if (m.maxScrollExtent - m.pixels < 2 * m.viewportDimension) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onMore?.call();
      });
    }
  }

  Widget _row(BuildContext context, _Row row) {
    final body = switch (row) {
      _Day(:final day) => _DayLine(day),
      _One(:final thing) => widget.item(context, thing),
      _Copies(:final newest, :final count) => widget.copies!(context, newest, count),
      _Open(:final label) => _OpenLine(label, _openAll),
    };
    return Padding(
      key: ValueKey(switch (row) {
        _Day(:final day) => day,
        _One(:final thing) => thing.id,
        _Copies(:final newest) => newest.id,
        _Open() => 'open',
      }),
      padding: EdgeInsets.only(top: widget.gap),
      child: body,
    );
  }

  Widget _sliver(List<_Row> rows, {Key? key}) => SliverPadding(
    key: key,
    padding: EdgeInsets.only(left: widget.padding.left, right: widget.padding.right),
    sliver: SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, i) => _row(context, rows[i]),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: _onMetrics,
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: Semantics(
              container: true,
              label: 'Your chat',
              child: CustomScrollView(
                controller: _scroll,
                reverse: true,
                center: _center,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  _sliver(_newer),
                  _sliver(_older, key: _center),
                  if (widget.top != null && widget.end)
                    SliverPadding(
                      padding: widget.padding.copyWith(top: widget.gap, bottom: 0),
                      sliver: SliverToBoxAdapter(child: widget.top),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (_unseen > 0)
          PositionedDirectional(
            bottom: YfSpace.m,
            start: 0,
            end: 0,
            child: Center(
              child: YfPress(
                onTap: _toNewest,
                radius: YfRadii.chip,
                color: p.accent,
                child: Container(
                  constraints: const BoxConstraints(minHeight: YfSize.minTap),
                  padding: const EdgeInsets.symmetric(horizontal: YfSpace.l),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: YfSpace.s,
                    children: [
                      Icon(Ph.arrowDown, size: 18, color: p.onAccent),
                      Text('$_unseen new', style: YfType.strong.copyWith(color: p.onAccent)),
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

class _DayLine extends StatelessWidget {
  const _DayLine(this.day);
  final DateTime day;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: YfSpace.xs),
    child: Semantics(
      header: true,
      child: Text(
        sayDay(day),
        textAlign: TextAlign.center,
        style: YfType.small.copyWith(color: context.yf.inkSoft),
      ),
    ),
  );
}

class _OpenLine extends StatelessWidget {
  const _OpenLine(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Center(
    child: YfPress(
      onTap: onTap,
      radius: YfRadii.chip,
      child: Container(
        constraints: const BoxConstraints(minHeight: YfSize.minTap),
        padding: const EdgeInsets.symmetric(horizontal: YfSpace.blocks),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [Text(label, style: YfType.strong.copyWith(color: context.yf.accentText))],
        ),
      ),
    ),
  );
}
