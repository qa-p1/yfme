import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/next_drop.dart';
import '../system/places.dart';
import '../system/ring.dart';
import '../ui/explain.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import '../ui/when_field.dart';
import '../ui/when_text.dart';
import 'place_sheet.dart';
import 'remind_sheets.dart';

/// Makes a reminder, for itself or for a thing: at a time, at a place, or when the person sits down at a computer.
class RemindPage extends ConsumerStatefulWidget {
  const RemindPage({super.key, this.thing, this.text});

  final String? thing;

  /// What it is for, and words that stand there already.
  final String? text;

  @override
  ConsumerState<RemindPage> createState() => _RemindPageState();
}

enum _Way { time, place, computer }

class _RemindPageState extends ConsumerState<RemindPage> {
  final _words = TextEditingController();
  late bool _ready = widget.thing == null;

  /// The thing it belongs to.
  Thing? _thing;
  _Way _way = _Way.time;
  Understood _read = const Understood();

  /// Picked by hand; it stands until the words change.
  DateTime? _at;
  String? _every;
  bool _everyPicked = false;
  Place? _place;
  String? _computer;
  String _was = '';
  bool _busy = false;

  CoreApi get _core => ref.read(coreProvider);

  @override
  void initState() {
    super.initState();
    _words.text = _was = widget.text ?? '';
    if (widget.thing != null) _open(widget.thing!);
    _readDropped().ignore();
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  /// Takes what the thing says already.
  Future<void> _open(String id) async {
    Thing? t;
    try {
      t = await _core.thing(id);
    } on AppFailure {
      // Gone or locked: then it is a reminder of its own.
    }
    if (!mounted) return;
    final r = t?.remind;
    setState(() {
      _ready = true;
      _thing = t;
      if (r == null) return;
      _words.text = _was = widget.text ?? r.text;
      _at = r.at;
      _every = r.every;
      _everyPicked = r.every != null;
      _place = r.place;
      _computer = r.on;
      _way = r.place != null
          ? _Way.place
          : r.on != null
          ? _Way.computer
          : _Way.time;
    });
  }

  // ---- what it means ----

  Future<Object?> _ask(String text) async => (await _core.ask(Ask('when', {'text': text})))['when'];

  void _understood(Understood u) {
    setState(() {
      if (_words.text != _was) {
        _was = _words.text;
        _at = null;
        if (u.every != null) _everyPicked = false;
      }
      _read = u;
      // "when I get home" needs no tap on "At a place".
      final where = readPlace(u.text, sure: true) ?? _written;
      if (where != null && u.at == null) {
        _way = _Way.place;
        final known = _known(where.name);
        if (known != null) _place = known.copyWith(leaving: where.leaving);
      }
    });
  }

  List<Place> get _places => [
    for (final x in listOf(_core.now.settings['places'], object)) Place.fromJson(x),
  ];

  /// Places in the chat, so that "when I get home" knows the home that was dropped there.
  List<Place> _dropped = const [];

  Future<void> _readDropped() async {
    final all = await _core.things(const Query(kinds: {'place'}), limit: 200);
    if (!mounted) return;
    setState(
      () => _dropped = [
        for (final t in all.things)
          if (t.place case final at? when at.lat != 0 || at.lon != 0)
            at.copyWith(name: t.title.trim().isEmpty ? at.name : t.title.trim(), metres: 150),
      ],
    );
    // The words may have been read before.
    _understood(_read);
  }

  Place? _known(String name) {
    String bare(String s) => s.toLowerCase().replaceFirst(RegExp('^(the|my) '), '');
    return [..._places, ..._dropped].where((p) => bare(p.name) == bare(name)).firstOrNull;
  }

  WrittenPlace? get _written {
    if (_way != _Way.place) return null;
    final w = readPlace(_read.text);
    // "Look at photos" names no place, even here.
    final real =
        w != null &&
        (readPlace(_read.text, sure: true) != null ||
            _known(w.name) != null ||
            _read.text.toLowerCase().contains('near '));
    return real ? w : null;
  }

  /// The place that was written, and that nobody knows yet.
  String? get _unknown {
    final name = _written?.name;
    return name == null || _place != null || _known(name) != null ? null : name;
  }

  String get _title {
    var t = _written?.text ?? _read.text;
    t = t
        .replaceFirst(RegExp(r'^(remind me (to )?|remember to )', caseSensitive: false), '')
        .trim();
    if (t.isEmpty) return _thing?.name ?? '';
    return t[0].toUpperCase() + t.substring(1);
  }

  DateTime? get _when => _at ?? _read.at;
  String? get _again => _everyPicked ? _every : _read.every;

  List<Device> get _computers {
    final all = _core.now.all.where((d) => d.computer).toList();
    // Nobody sits down at a server.
    final own = all.where((d) => d.hasScreen || d.id == _core.now.me.id).toList();
    return own.isEmpty ? all : own;
  }

  Device? get _desk {
    final all = _computers;
    return all.where((d) => d.id == _computer).firstOrNull ?? all.firstOrNull;
  }

  String _name(Device d) => d.id == _core.now.me.id ? 'this computer' : d.name;

  String get _line {
    if (_title.isEmpty) return 'Write what, and when';
    final at = _when;
    switch (_way) {
      case _Way.time:
        if (at == null) return 'No time yet. It goes to your to-dos.';
        final again = _again;
        return again == null
            ? whenWhole(at)
            : '${everyText(again)}, from ${whenText(at).replaceFirst('T', 't')}';
      case _Way.place:
        final p = _place;
        if (p != null) return placeText(p);
        return _unknown == null ? 'Pick a place below' : 'Where is $_unknown?';
      case _Way.computer:
        final d = _desk;
        if (d == null) return 'No computer is in your chat yet';
        final from = at == null ? '' : ', from ${whenText(at).replaceFirst('T', 't')}';
        return 'When you sit down at ${_name(d)}$from';
    }
  }

  bool get _whole =>
      _title.isNotEmpty &&
      switch (_way) {
        _Way.time => true,
        _Way.place => _place != null,
        _Way.computer => _desk != null,
      };

  // ---- what a tap does ----

  void _chip(String words) {
    final left = _title;
    final text = left.isEmpty || _read.text.isEmpty ? words : '$left $words';
    _words.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  Future<void> _pickTime() async {
    final now = Clock.now();
    final start = _when ?? now.add(const Duration(hours: 1));
    final day = await showDatePicker(
      context: context,
      initialDate: start.isBefore(now) ? now : start,
      firstDate: now,
      lastDate: DateTime(now.year + 20),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
    if (time == null || !mounted) return;
    setState(() {
      _way = _way == _Way.place ? _Way.time : _way;
      _at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    });
  }

  Future<void> _pickEvery() async {
    final got = await showYfSheet<({String? every})>(
      context,
      builder: (_) => EverySheet(value: _again),
    );
    if (got == null || !mounted) return;
    setState(() {
      _everyPicked = true;
      _every = got.every;
    });
  }

  Future<void> _newPlace([Place? old]) async {
    final to = await showYfSheet<Place>(
      context,
      builder: (_) => PlaceSheet(place: old, name: old == null ? _unknown : null),
    );
    if (to == null || !mounted) return;
    final kept = [
      for (final p in _places)
        if (p.name != old?.name && p.name != to.name) p.toJson(),
    ];
    final gone = to.name.isEmpty;
    final done = await ref.run(
      Setting('places', [...kept, if (!gone) to.copyWith(leaving: false).toJson()]),
    );
    if (done == null || !mounted) return;
    setState(() => _place = gone ? null : to.copyWith(leaving: _written?.leaving));
  }

  Future<void> _save() async {
    final at = _way == _Way.place ? null : _when;
    final now = Clock.now();
    if (at != null && _again == null && !at.isAfter(now)) {
      return showYfToast(context, 'That time is over. Pick a later one.');
    }
    setState(() => _busy = true);
    final r = Remind(
      at: at,
      every: at == null ? null : _again,
      place: _way == _Way.place ? _place : null,
      on: _way == _Way.computer ? _desk?.id : null,
      text: _title,
    );
    final t = _thing;
    final done = t == null
        ? await ref.dropNext(Drop(kind: 'event', title: _title, remind: r))
        : await ref.run(
            SetFields(t.id, {
              'remind': r.toJson(),
              'remind_done': null,
              'remind_later': null,
              if (t.kind == 'event') 'title': _title,
            }),
          );
    if (!mounted) return;
    setState(() => _busy = false);
    if (done == null) return;
    if (r.place != null && _core.now.me.phone) await _rightToRing();
    if (at != null || r.place != null) await _mayRing();
    if (mounted) _leave(at == null && r.place == null && r.on == null ? 'In your to-dos' : _line);
  }

  Future<void> _mayRing() => askToRing(
    ref,
    explain: () => explain(
      context,
      icon: Ph.bell,
      title: 'Let it ring',
      text:
          'yfme shows a notification when a reminder is due, and for nothing you did not ask for.',
    ),
  );

  /// A phone may only ring at a place when it may know where it is while yfme is closed.
  Future<void> _rightToRing() async {
    final places = ref.read(placesProvider);
    var go = true;
    if (await places.given() == null && mounted) {
      go = await explain(
        context,
        icon: Ph.mapPin,
        title: 'Ring at ${_place!.name}',
        text: 'For that yfme has to know where this phone is, also while it is closed. It stays on this phone.',
      );
    }
    final right = go ? await places.askAlways() : PlaceRight.never;
    if (right == PlaceRight.always || !mounted) return;
    await showYfSheet<void>(
      context,
      builder: (_) => PlaceRightSheet(right: right, open: places.openSettings),
    );
  }

  Future<void> _remove() async {
    final t = _thing!;
    // A reminder of its own is nothing without its time.
    final done = await ref.run(
      t.kind == 'event'
          ? Remove([t.id])
          : SetFields(t.id, const {'remind': null, 'remind_done': null, 'remind_later': null}),
    );
    if (done != null && mounted) _leave('The reminder is gone');
  }

  void _leave(String say) {
    showYfToast(context, say);
    context.canPop() ? context.pop() : context.go('/remember');
  }

  // ---- the page ----

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    // The names of places and devices.
    ref.now((s) => (s.settings['places'], s.devices));
    final again = _again;
    final time = _way == _Way.place ? null : _when;
    return YfPage(
      title: 'Remind me',
      bottom: YfPrimaryButton(
        label: _way == _Way.time && _when == null && _title.isNotEmpty
            ? 'Put it in to do'
            : 'Set reminder',
        icon: Ph.bell,
        trailing: time == null ? null : sayTime(time),
        busy: _busy,
        onTap: _whole ? _save : null,
      ),
      children: [
        if (_ready)
          WhenField(
            controller: _words,
            read: _ask,
            onRead: _understood,
            title: _title.isEmpty ? 'What is it?' : _title,
            line: _line,
            autofocus: widget.thing == null && (widget.text ?? '').isEmpty,
            onTap: _pickTime,
          ),
        YfChips<_Way>(
          choices: [
            const YfChoice(_Way.time, 'At a time', icon: Ph.clock),
            const YfChoice(_Way.place, 'At a place', icon: Ph.mapPin),
            if (_computers.isNotEmpty)
              YfChoice(
                _Way.computer,
                _computers.length == 1 ? 'On my PC' : 'On my computer',
                icon: Ph.desktop,
              ),
          ],
          value: _way,
          onChanged: (w) => setState(() => _way = w),
        ),
        ...switch (_way) {
          _Way.time => [_Quick(onTap: _chip)],
          _Way.place => [_placeCard(p)],
          _Way.computer => [_computerCard(p)],
        },
        YfCard.rows([
          if (_way != _Way.place)
            YfRow(
              icon: Ph.repeat,
              title: 'Again',
              detail: again != null && _when == null
                  ? '${everyText(again)}, once it has a time'
                  : everyText(again),
              trailing: const SizedBox.shrink(),
              onTap: _pickEvery,
            ),
          YfRow(
            icon: Ph.devices,
            title: 'Rings on',
            detail: _way == _Way.place
                ? 'The phone that is there'
                : 'Whichever device you’re using',
            trailing: const SizedBox.shrink(),
            onTap: () => showYfSheet<void>(context, builder: (_) => const RingsSheet()),
          ),
        ]),
        if (_thing?.remind != null)
          YfQuietButton(label: 'Remove reminder', icon: Ph.trash, danger: true, onTap: _remove),
      ],
    );
  }

  Widget _placeCard(YfPalette p) {
    final picked = _place;
    final unknown = _unknown;
    return YfCard.rows([
      for (final x in _places)
        YfRow(
          icon: placeIcon(x.name),
          title: x.name.toLowerCase() == 'home' ? 'When I get home' : 'Near ${x.name}',
          trailing: x.name == picked?.name
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Ph.check, size: 20, color: p.accentText),
                    YfIconButton(
                      icon: Ph.pencilSimple,
                      label: 'Change ${x.name}',
                      onTap: () => _newPlace(x),
                    ),
                  ],
                )
              : const SizedBox.shrink(),
          onTap: () => setState(() => _place = x.copyWith(leaving: _written?.leaving)),
        ),
      YfRow(
        icon: Ph.mapPinLine,
        title: unknown == null ? 'Another place' : 'Show where $unknown is',
        detail: unknown == null ? 'Pick it on the map' : 'Once. Then yfme knows it.',
        onTap: _newPlace,
      ),
      if (picked != null)
        YfSegmented<bool>(
          values: const [false, true],
          labels: const ['When I get there', 'When I leave'],
          value: picked.leaving,
          onChanged: (v) => setState(() => _place = picked.copyWith(leaving: v)),
        ),
    ], gap: YfSpace.m);
  }

  Widget _computerCard(YfPalette p) {
    final desk = _desk;
    if (desk == null) return const SizedBox.shrink();
    return YfCard.rows([
      Text('Waits until you sit down at ${_name(desk)}', style: YfType.body.copyWith(color: p.ink)),
      if (_computers.length > 1)
        YfChips<String>(
          inCard: true,
          choices: [for (final d in _computers) YfChoice(d.id, d.name, icon: Ph.desktop)],
          value: desk.id,
          onChanged: (id) => setState(() => _computer = id),
        ),
    ], gap: YfSpace.m);
  }
}

/// Four ways to say when, with one tap.
class _Quick extends StatelessWidget {
  const _Quick({required this.onTap});
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Wrap(
      children: [
        for (final (label, words) in const [
          ('In 1 hour', 'in 1 hour'),
          ('Tonight', 'tonight'),
          ('Tomorrow', 'tomorrow'),
          ('Next week', 'next week'),
        ])
          YfPress(
            radius: YfRadii.pill,
            onTap: () => onTap(words),
            child: Padding(
              // The label is small, the place to tap is not.
              padding: const EdgeInsetsDirectional.only(top: 9, bottom: 9, end: 6),
              child: Container(
                constraints: const BoxConstraints(minHeight: 26),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: YfSpace.xs),
                decoration: BoxDecoration(
                  color: p.raised,
                  borderRadius: BorderRadius.circular(YfRadii.pill),
                ),
                child: Text(label, style: YfType.small.copyWith(color: p.ink, height: 1.5)),
              ),
            ),
          ),
      ],
    );
  }
}
