import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../ui/button_row.dart';
import '../ui/kind.dart';
import '../ui/rule_text.dart';
import 'backup.dart';
import 'rule_when_sheet.dart';

/// One thing a rule does, as the core keeps it.
typedef RuleAct = Map<String, Object?>;

const _hour = Duration.millisecondsPerHour;
const _day = Duration.millisecondsPerDay;

/// What a rule can do, with its icon, its name and one line about it.
const _ways = <String, (IconData, String, String?)>{
  'collection': (Ph.stack, 'Put it in a collection', null),
  'folder': (Ph.folderOpen, 'Put it in a folder', 'On one of your computers'),
  'tag': (Ph.tag, 'Tag it', null),
  'pin': (Ph.pushPin, 'Pin it', null),
  'remove': (Ph.timer, 'Remove it after a time', 'Unless you pin it'),
  'smaller': (Ph.arrowsIn, 'Send a smaller copy', 'For photos'),
  'print': (Ph.printer, 'Print it', 'On one of your computers'),
  'remind': (Ph.bell, 'Remind me', null),
};

/// One thing a rule does: which, and then how. [now] is the one that is changed.
Future<Picked<RuleAct>?> pickAct(BuildContext context, RuleAct? now, RuleNames names) async {
  var what = now;
  if (now == null) {
    what = await showYfSheet<RuleAct>(context, builder: (_) => _WhichSheet(names));
    if (what == null) return null;
    // Nothing more to say about these.
    if (what['do'] == 'pin' || what['do'] == 'plugin') return (value: what);
    if (!context.mounted) return null;
  }
  return showYfSheet<Picked<RuleAct>>(
    context,
    builder: (_) => _HowSheet(act: what!, names: names, old: now != null),
  );
}

class _WhichSheet extends StatelessWidget {
  const _WhichSheet(this.names);
  final RuleNames names;

  @override
  Widget build(BuildContext context) {
    void give(RuleAct a) => Navigator.of(context).pop(a);
    final computers = names.all.any((d) => d.computer);
    return PartSheet(
      title: 'Then do what?',
      children: [
        for (final MapEntry(key: way, value: (icon, title, detail)) in _ways.entries)
          if (computers || way != 'folder' && way != 'print')
            YfRow(icon: icon, title: title, detail: detail, onTap: () => give({'do': way})),
        for (final MapEntry(:key, value: label) in names.steps.entries)
          YfRow(
            icon: Ph.puzzlePiece,
            title: label,
            detail: 'A plugin',
            onTap: () => give({
              'do': 'plugin',
              'plugin': key.split('/').first,
              'step': key.split('/').skip(1).join('/'),
            }),
          ),
      ],
    );
  }
}

class _HowSheet extends ConsumerStatefulWidget {
  const _HowSheet({required this.act, required this.names, required this.old});
  final RuleAct act;
  final RuleNames names;
  final bool old;

  @override
  ConsumerState<_HowSheet> createState() => _HowSheetState();
}

class _HowSheetState extends ConsumerState<_HowSheet> {
  late RuleAct _act = widget.act;

  void _give(RuleAct a) => Navigator.of(context).pop((value: a));

  Iterable<Device> get _computers => widget.names.all.where((d) => d.computer);

  Widget _devices(
    Iterable<Device> all, {
    String? every,
    required void Function(String id) onPick,
  }) => YfChips<String>(
    inCard: true,
    value: str(_act['device']),
    choices: [
      if (every != null) YfChoice('', every),
      for (final d in all)
        YfChoice(
          d.id,
          d.id == widget.names.me.id ? '${d.name}, this one' : d.name,
          icon: iconOfDevice(d.kind, home: d.home),
        ),
    ],
    onChanged: onPick,
  );

  Future<void> _folderHere(String device) async {
    final path = await pickFolder(context, ref, 'yfme writes into the folder you pick.');
    if (path != null && mounted) _give({'do': 'folder', 'device': device, 'path': path});
  }

  @override
  Widget build(BuildContext context) {
    final names = widget.names;
    final p = context.yf;
    final what = str(_act['do']);
    final children = switch (what) {
      'collection' => [
        CollectionChips(
          names: names,
          now: str(_act['id']),
          onPick: (id) => _give({'do': 'collection', 'id': id}),
        ),
      ],
      'tag' => [
        WordsForm(
          label: 'Like tax',
          start: str(_act['tag']),
          onDone: (t) => _give({'do': 'tag', 'tag': t.replaceFirst(RegExp('^#+'), '')}),
        ),
      ],
      'remove' => [
        YfChips<int>(
          inCard: true,
          value: wholeOr(_act['ms']),
          choices: const [
            YfChoice(_day, 'A day'),
            YfChoice(3 * _day, '3 days'),
            YfChoice(7 * _day, 'A week'),
            YfChoice(30 * _day, 'A month'),
            YfChoice(90 * _day, '3 months'),
            YfChoice(365 * _day, 'A year'),
          ],
          onChanged: (ms) => _give({'do': 'remove', 'ms': ms}),
        ),
        Text(
          'After that it waits in the Recycle bin for 30 days, like everything else.',
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
      ],
      'remind' => [
        YfChips<int>(
          inCard: true,
          value: wholeOr(_act['ms']),
          choices: const [
            YfChoice(_hour, 'After an hour'),
            YfChoice(3 * _hour, '3 hours'),
            YfChoice(_day, 'A day'),
            YfChoice(7 * _day, 'A week'),
          ],
          onChanged: (ms) => setState(() => _act = {..._act, 'ms': ms}),
        ),
        WordsForm(
          key: ValueKey(_act['ms']),
          label: 'What to say then',
          start: str(_act['text']),
          button: 'Remind me',
          onDone: (t) => _give({'do': 'remind', 'ms': wholeOr(_act['ms']) ?? _day, 'text': t}),
        ),
      ],
      'smaller' => [
        _devices(
          names.devices,
          every: 'Every device',
          onPick: (id) => setState(() => _act = {..._act, 'device': id}),
        ),
        Text('How large, at most', style: YfType.body.copyWith(color: p.inkSoft)),
        YfChips<int>(
          inCard: true,
          value: wholeOr(_act['most']) ?? 1600,
          choices: const [
            YfChoice(1024, '1024 wide'),
            YfChoice(1600, '1600 wide'),
            YfChoice(2560, '2560 wide'),
          ],
          onChanged: (n) => setState(() => _act = {..._act, 'most': n}),
        ),
        YfPrimaryButton(
          label: 'Use it',
          icon: Ph.check,
          onTap: () {
            final to = str(_act['device']);
            _give({
              'do': 'smaller',
              if (to.isNotEmpty) 'device': to,
              'most': wholeOr(_act['most']) ?? 1600,
            });
          },
        ),
      ],
      'print' => [
        _devices(_computers, onPick: (id) => _give({'do': 'print', 'device': id})),
      ],
      'folder' => _folder(p),
      _ => [Text(actText(_act, names), style: YfType.body.copyWith(color: p.ink))],
    };
    return PartSheet(
      title: switch (what) {
        'collection' => 'In which collection?',
        'tag' => 'With which tag?',
        'remove' => 'After how long?',
        'remind' => 'Remind you when?',
        'smaller' => 'Send it to',
        'print' => 'Print it on',
        'folder' => 'In a folder on',
        _ => 'What it does',
      },
      onAway: widget.old ? () => Navigator.of(context).pop((value: null)) : null,
      children: children,
    );
  }

  List<Widget> _folder(YfPalette p) {
    final to = str(_act['device']);
    final other = to.isNotEmpty && to != widget.names.me.id;
    return [
      _devices(
        _computers,
        onPick: (id) {
          setState(() => _act = {..._act, 'device': id});
          if (id == widget.names.me.id) _folderHere(id);
        },
      ),
      if (to == widget.names.me.id && str(_act['path']).isNotEmpty)
        ButtonRow(
          icon: Ph.folderOpen,
          title: lastOf(str(_act['path'])),
          detail: str(_act['path']),
          button: YfQuietButton(label: 'Change', expand: false, onTap: () => _folderHere(to)),
        ),
      if (other) ...[
        Text(
          'This device cannot look into ${widget.names.deviceName(to)}. Write where the folder is, as it stands there.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        WordsForm(
          key: ValueKey(to),
          label: widget.names.device(to)?.kind == DeviceKind.windows
              ? r'Like C:\Users\me\Documents'
              : 'Like /home/me/Documents',
          start: str(_act['path']),
          check: (t) => RegExp(r'^([A-Za-z]:[\\/]|/|\\\\)').hasMatch(t)
              ? null
              : 'The whole path, from the start',
          onDone: (t) => _give({'do': 'folder', 'device': to, 'path': t}),
        ),
      ],
    ];
  }
}
