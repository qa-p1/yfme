import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../ui/filter_chips.dart';
import '../ui/kind.dart';
import '../ui/plain_field.dart';
import '../ui/rule_text.dart';

/// What came back from a sheet. No answer at all means that the person went back; null in it takes the part away.
typedef Picked<T> = ({T? value});

String _upper(String s) => '${s[0].toUpperCase()}${s.substring(1)}';

/// A sheet of one question: a title, what is to choose, and at the end what takes it away.
class PartSheet extends StatelessWidget {
  const PartSheet({super.key, required this.title, this.text, required this.children, this.onAway});
  final String title;
  final String? text;
  final List<Widget> children;
  final VoidCallback? onAway;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Text(title, style: YfType.heading.copyWith(color: context.yf.ink)),
      if (text != null) Text(text!, style: YfType.body.copyWith(color: context.yf.inkSoft)),
      ...children,
      if (onAway != null) YfQuietButton(label: 'Leave this out', icon: Ph.x, onTap: onAway),
    ],
  );
}

/// Asks for a line of words. Null when it is empty.
class WordsForm extends StatefulWidget {
  const WordsForm({
    super.key,
    required this.label,
    this.start = '',
    this.button = 'Use it',
    required this.onDone,
    this.check,
  });
  final String label;
  final String start;
  final String button;
  final void Function(String text) onDone;

  /// What is wrong with it, or null.
  final String? Function(String text)? check;

  @override
  State<WordsForm> createState() => _WordsFormState();
}

class _WordsFormState extends State<WordsForm> {
  late final _text = TextEditingController(text: widget.start);
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final t = _text.text.trim();
    final problem = t.isEmpty ? 'Write something first' : widget.check?.call(t);
    if (problem != null) return setState(() => _problem = problem);
    widget.onDone(t);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      PlainField(
        controller: _text,
        label: widget.label,
        error: _problem,
        autofocus: true,
        keyboard: TextInputType.text,
        onSubmitted: _done,
      ),
      YfPrimaryButton(label: widget.button, icon: Ph.check, onTap: _done),
    ],
  );
}

/// What arrives. Gives `kind`, `ext` or `shot`, or nothing of them for anything.
Future<Map<String, Object?>?> pickWhat(BuildContext context, Map<String, Object?> now) =>
    showYfSheet<Map<String, Object?>>(context, builder: (_) => _WhatSheet(now));

class _WhatSheet extends StatefulWidget {
  const _WhatSheet(this.now);
  final Map<String, Object?> now;

  @override
  State<_WhatSheet> createState() => _WhatSheetState();
}

class _WhatSheetState extends State<_WhatSheet> {
  late final Set<String> _kinds = switch (widget.now['kind']) {
    final List<Object?> l => {for (final x in l) str(x)},
    final String s when s.isNotEmpty && s != 'any' => {s},
    _ => {},
  };
  bool _ending = false;

  void _give(Map<String, Object?> w) => Navigator.of(context).pop(w);

  @override
  Widget build(BuildContext context) {
    final ext = str(widget.now['ext']);
    return PartSheet(
      title: 'When what arrives?',
      children: [
        FilterChips(scroll: false, [
          Filter(
            'Anything',
            on:
                _kinds.isEmpty &&
                ext.isEmpty &&
                widget.now['shot'] != true &&
                widget.now.isNotEmpty,
            onTap: () => _give({'kind': 'any'}),
          ),
          Filter(
            'A screenshot',
            icon: Ph.deviceMobile,
            on: widget.now['shot'] == true,
            onTap: () => _give({'shot': true}),
          ),
          Filter('A PDF', icon: Ph.filePdf, on: ext == 'pdf', onTap: () => _give({'ext': 'pdf'})),
          Filter(
            'Another ending',
            icon: Ph.file,
            on: _ending || ext.isNotEmpty && ext != 'pdf',
            onTap: () => setState(() => _ending = !_ending),
          ),
        ]),
        if (_ending)
          WordsForm(
            label: 'The ending, like zip or mp3',
            start: ext == 'pdf' ? '' : ext,
            check: (t) => RegExp(r'^\.?[A-Za-z0-9]{1,8}$').hasMatch(t)
                ? null
                : 'Only the letters after the dot, like zip',
            onDone: (t) => _give({'ext': t.replaceFirst('.', '').toLowerCase()}),
          )
        else ...[
          Text('Or one or more of these', style: YfType.body.copyWith(color: context.yf.inkSoft)),
          FilterChips(scroll: false, [
            for (final k in ruleKinds)
              Filter(
                _upper(nameOfKind(k)),
                icon: iconOfKind(k),
                on: _kinds.contains(k),
                onTap: () => setState(() => _kinds.contains(k) ? _kinds.remove(k) : _kinds.add(k)),
              ),
          ]),
          YfPrimaryButton(
            label: 'Use these',
            icon: Ph.check,
            onTap: _kinds.isEmpty
                ? null
                : () => _give({
                    'kind': _kinds.length == 1 ? _kinds.single : [..._kinds],
                  }),
          ),
        ],
      ],
    );
  }
}

/// What else can be asked of a thing, with its icon and what it means.
const _fields = {
  'device': (Ph.devices, 'From one device'),
  'name': (Ph.textAa, 'With a name'),
  'larger': (Ph.arrowsOut, 'Larger than'),
  'site': (Ph.globe, 'From a site'),
  'fact': (Ph.magnifyingGlass, 'With something found in it'),
  'collection': (Ph.stack, 'In a collection'),
};

Iterable<String> fieldsLeft(Set<String> has) => _fields.keys.where((f) => !has.contains(f));

/// Which other condition to add.
Future<String?> pickField(BuildContext context, Set<String> has) => showYfSheet<String>(
  context,
  builder: (context) => PartSheet(
    title: 'And only if it is',
    children: [
      for (final f in fieldsLeft(has))
        YfRow(
          icon: _fields[f]!.$1,
          title: _fields[f]!.$2,
          onTap: () => Navigator.of(context).pop(f),
        ),
    ],
  ),
);

/// One condition, by its name.
Future<Picked<Object>?> pickCondition(
  BuildContext context,
  String field,
  Object? now,
  RuleNames names,
) => showYfSheet<Picked<Object>>(
  context,
  builder: (context) {
    void give(Object? v) => Navigator.of(context).pop((value: v));
    final away = now == null ? null : () => give(null);
    return switch (field) {
      'name' => PartSheet(
        title: 'With which word in its name?',
        onAway: away,
        children: [WordsForm(label: 'Like invoice', start: str(now), onDone: give)],
      ),
      'site' => PartSheet(
        title: 'From which site?',
        onAway: away,
        children: [
          WordsForm(
            label: 'Like instagram.com',
            start: str(now),
            check: (t) => siteOf(t) == null ? 'An address looks like instagram.com' : null,
            onDone: (t) => give(siteOf(t)),
          ),
        ],
      ),
      'larger' => PartSheet(
        title: 'Larger than what?',
        onAway: away,
        children: [_SizeForm(start: whole(now), onDone: give)],
      ),
      'device' => PartSheet(
        title: 'From which device?',
        onAway: away,
        children: [
          for (final d in names.all)
            YfRow(
              icon: iconOfDevice(d.kind, home: d.home),
              title: d.name,
              detail: d.id == names.me.id ? 'This one' : null,
              trailing: d.id == now ? Icon(Ph.check, size: 20, color: context.yf.accent) : null,
              onTap: () => give(d.id),
            ),
        ],
      ),
      'collection' => PartSheet(
        title: 'In which collection?',
        text: 'It runs when a thing is put there by you, not by another rule.',
        onAway: away,
        children: [CollectionChips(names: names, now: str(now), onPick: give)],
      ),
      _ => PartSheet(
        title: 'With what in it?',
        text: 'yfme finds these in pictures, pages and what is said.',
        onAway: away,
        children: [
          YfChips<String>(
            inCard: true,
            value: str(now),
            choices: [for (final e in ruleFacts.entries) YfChoice(e.key, _upper(e.value))],
            onChanged: give,
          ),
        ],
      ),
    };
  },
);

/// `instagram.com` for anything a person writes or pastes, or null.
String? siteOf(String text) {
  final t = text.trim().toLowerCase();
  final u = Uri.tryParse(t.contains('://') ? t : 'https://$t');
  final host = (u?.host ?? '').replaceFirst(RegExp('^www[.]'), '');
  return RegExp(r'^[^\s.]+(\.[^\s.]+)+$').hasMatch(host) ? host : null;
}

class CollectionChips extends StatelessWidget {
  const CollectionChips({super.key, required this.names, required this.now, required this.onPick});
  final RuleNames names;
  final String now;
  final void Function(String id) onPick;

  @override
  Widget build(BuildContext context) => names.collections.isEmpty
      ? Text(
          'There is no collection yet. Make one under Collections.',
          style: YfType.body.copyWith(color: context.yf.ink),
        )
      : YfChips<String>(
          inCard: true,
          value: now,
          choices: [
            for (final e in names.collections.entries) YfChoice(e.key, str(e.value['name'])),
          ],
          onChanged: onPick,
        );
}

class _SizeForm extends StatefulWidget {
  const _SizeForm({required this.start, required this.onDone});
  final int start;
  final void Function(int bytes) onDone;

  @override
  State<_SizeForm> createState() => _SizeFormState();
}

class _SizeFormState extends State<_SizeForm> {
  static const _mb = 1024 * 1024;

  @override
  Widget build(BuildContext context) {
    final mb = widget.start / _mb;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        YfChips<int>(
          inCard: true,
          value: widget.start,
          choices: const [
            YfChoice(5 * _mb, '5 MB'),
            YfChoice(10 * _mb, '10 MB'),
            YfChoice(50 * _mb, '50 MB'),
            YfChoice(200 * _mb, '200 MB'),
            YfChoice(1024 * _mb, '1 GB'),
          ],
          onChanged: widget.onDone,
        ),
        WordsForm(
          label: 'Another size, in MB',
          start: widget.start == 0 ? '' : '${mb == mb.roundToDouble() ? mb.round() : mb}',
          check: (t) => (_number(t) ?? 0) > 0 ? null : 'A number, like 25',
          onDone: (t) => widget.onDone((_number(t)! * _mb).round()),
        ),
      ],
    );
  }

  static double? _number(String t) =>
      double.tryParse(t.toLowerCase().replaceAll('mb', '').replaceAll(',', '.').trim());
}
