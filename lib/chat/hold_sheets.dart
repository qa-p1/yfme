import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/paste.dart';
import '../ui/collection_look.dart';
import '../ui/kind.dart';
import '../ui/languages.dart';
import '../ui/plain_field.dart';
import '../ui/say.dart';
import '../ui/where_it_is.dart';

// The sheets behind the rows of Hold.

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text, style: YfType.heading.copyWith(color: context.yf.ink)),
  );
}

Widget _column(List<Widget> children) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  spacing: YfSpace.m,
  children: children,
);

/// Every device it can be opened on. One that sleeps says so.
class OpenOnSheet extends ConsumerWidget {
  const OpenOnSheet({super.key, required this.thing});
  final Thing thing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.now((s) => s.devices).where((d) => d.hasScreen);
    return _column([
      const _Title('Open it on'),
      for (final d in devices)
        YfRow(
          icon: iconOfDevice(d.kind),
          title: d.name,
          detail: d.connected ? 'Connected' : 'Asleep',
          onTap: () async {
            final ms = whole(thing.f['played']);
            final done = await ref.run(
              DoOn(d.id, {'t': 'open', 'thing': thing.id, if (ms > 0) 'ms': ms}),
            );
            if (done == null || !context.mounted) return;
            Navigator.of(context).pop();
            showYfToast(context, 'It is open on ${d.name}');
          },
        ),
    ]);
  }
}

/// Prints a thing on a computer, this one or another. What is not there yet is fetched first.
Future<void> printOn(BuildContext context, WidgetRef ref, Thing t, Device d) async {
  final here = ref.read(coreProvider).now.me.id == d.id;
  if (here && t.mains.isNotEmpty && !t.isHere) {
    if (await ref.run(Get(t.id)) != null && context.mounted) {
      showYfToast(context, 'It comes here first. Print it as soon as it is here.');
    }
    return;
  }
  final done = await ref.run(here ? PrintThing(t.id) : DoOn(d.id, {'t': 'print', 'thing': t.id}));
  if (done != null && context.mounted) {
    showYfToast(context, here ? 'It goes to the printer' : '${d.name} prints it');
  }
}

class PrintSheet extends ConsumerWidget {
  const PrintSheet({super.key, required this.thing, required this.on});
  final Thing thing;
  final List<Device> on;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.now((s) => s.me.id);
    return _column([
      const _Title('Print it on'),
      for (final d in on)
        YfRow(
          icon: iconOfDevice(d.kind),
          title: d.name,
          detail: d.id == me
              ? 'This computer'
              : d.connected
              ? 'Connected'
              : 'Asleep',
          onTap: () async {
            await printOn(context, ref, thing, d);
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
    ]);
  }
}

/// The collections, with those it is in ticked. A new one can be made on the way.
class CollectSheet extends ConsumerStatefulWidget {
  const CollectSheet({super.key, required this.things});
  final List<String> things;

  @override
  ConsumerState<CollectSheet> createState() => _CollectSheetState();
}

class _CollectSheetState extends ConsumerState<CollectSheet> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _put(String id, bool on) async {
    for (final t in widget.things) {
      if (await ref.run(SetField(t, 'in/$id', on ? true : null)) == null) return;
    }
  }

  Future<void> _new() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final made = await ref.run(
      SaveCollection({'name': name, 'color': YfSwatch.plum.name, 'icon': 'stack'}),
    );
    if (made == null || !mounted) return;
    _name.clear();
    await _put(str(made['value']), true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final all = listOf(
      ref.watch(askProvider(const Ask('collections'))).value?['collections'],
      object,
    );
    final things = [for (final id in widget.things) ref.watch(thingProvider(id)).value].nonNulls;
    return _column([
      const _Title('Put it in a collection'),
      for (final c in all)
        () {
          final id = str(c['id']);
          final swatch = collectionSwatch(str(c['color']));
          final on = things.isNotEmpty && things.every((t) => t.collections.contains(id));
          return Semantics(
            checked: on,
            child: YfPress(
              onTap: () => _put(id, !on),
              radius: YfRadii.badge,
              haptic: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  spacing: YfSpace.m,
                  children: [
                    Container(
                      width: YfSize.badge,
                      height: YfSize.badge,
                      decoration: BoxDecoration(
                        color: swatch.color,
                        borderRadius: BorderRadius.circular(YfRadii.badge),
                      ),
                      child: Icon(collectionIcon(str(c['icon'])), size: 20, color: swatch.on),
                    ),
                    Expanded(
                      child: Text(str(c['name']), style: YfType.strong.copyWith(color: p.ink)),
                    ),
                    Icon(
                      on ? PhFill.checkCircle : Ph.circle,
                      size: 24,
                      color: on ? p.accent : p.inkSoft,
                    ),
                  ],
                ),
              ),
            ),
          );
        }(),
      _AddLine(controller: _name, label: 'New collection', onAdd: _new),
      YfPrimaryButton(label: 'Done', onTap: () => Navigator.of(context).pop()),
    ]);
  }
}

class _AddLine extends StatelessWidget {
  const _AddLine({required this.controller, required this.label, required this.onAdd});
  final TextEditingController controller;
  final String label;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Row(
    spacing: YfSpace.s,
    children: [
      Expanded(
        child: PlainField(controller: controller, label: label, onSubmitted: onAdd),
      ),
      YfIconButton(icon: Ph.plus, label: 'Add', filled: true, size: 48, onTap: onAdd),
    ],
  );
}

/// Its tags, and the ones used before.
class TagSheet extends ConsumerStatefulWidget {
  const TagSheet({super.key, required this.things});
  final List<String> things;

  @override
  ConsumerState<TagSheet> createState() => _TagSheetState();
}

class _TagSheetState extends ConsumerState<TagSheet> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _put(String tag, bool on) async {
    for (final t in widget.things) {
      if (await ref.run(SetField(t, 'tag/$tag', on ? true : null)) == null) return;
    }
  }

  void _add() {
    // A tag is one word or a few, without the signs that part fields.
    final tag = _name.text.trim().toLowerCase().replaceAll(RegExp(r'[#/,]+'), ' ').trim();
    if (tag.isEmpty) return;
    _name.clear();
    _put(tag, true).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final used = object(ref.watch(askProvider(const Ask('tags'))).value?['tags']);
    final things = [for (final id in widget.things) ref.watch(thingProvider(id)).value].nonNulls;
    final its = things.isEmpty
        ? <String>{}
        : things.map((t) => t.tags).reduce((a, b) => a.intersection(b));
    final all = {...its, ...used.keys}.take(30);
    return _column([
      const _Title('Tags'),
      if (all.isEmpty)
        Text(
          'Give it a word that you would look for.',
          style: YfType.body.copyWith(color: p.inkSoft),
        )
      else
        Wrap(
          spacing: YfSpace.s,
          runSpacing: YfSpace.s,
          children: [
            for (final tag in all)
              YfPress(
                onTap: () => _put(tag, !its.contains(tag)),
                radius: YfRadii.chip,
                selected: its.contains(tag),
                color: its.contains(tag) ? p.accent : p.raised,
                child: Container(
                  constraints: const BoxConstraints(minHeight: YfSize.chip),
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          tag,
                          style: YfType.strong.copyWith(
                            color: its.contains(tag) ? p.onAccent : p.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      _AddLine(controller: _name, label: 'New tag', onAdd: _add),
      YfPrimaryButton(label: 'Done', onTap: () => Navigator.of(context).pop()),
    ]);
  }
}

/// The devices, and how much of it each has.
class WhereSheet extends ConsumerWidget {
  const WhereSheet({super.key, required this.thing});
  final String thing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final where = ref.watch(askProvider(Ask('where', {'thing': thing})));
    final (devices, transfers) = ref.now(
      (s) => ([...s.all], [...s.transfers.where((t) => t.thing == thing)]),
    );
    final got = where.value;
    return _column([
      const _Title('Where it is'),
      if (got != null)
        WhereItIs(
          where: got,
          devices: devices,
          transfers: transfers,
          onGet: () => ref.run(Get(thing)).ignore(),
          onSend: (d) => sendTo(context, ref, thing, d),
        )
      else if (where.hasError)
        Text(failureOf(where.error!).text, style: YfType.body.copyWith(color: context.yf.inkSoft)),
    ]);
  }
}

/// Asks another device to fetch a thing.
Future<void> sendTo(BuildContext context, WidgetRef ref, String thing, Device d) async {
  final done = await ref.run(DoOn(d.id, {'t': 'get', 'thing': thing}));
  if (done != null && context.mounted) showYfToast(context, '${d.name} gets it now');
}

/// When it goes by itself.
class UntilSheet extends ConsumerWidget {
  const UntilSheet({super.key, required this.things, this.now});
  final List<String> things;

  /// When it goes as things are.
  final DateTime? now;

  static const _spans = [
    ('In an hour', Duration(hours: 1)),
    ('In a day', Duration(days: 1)),
    ('In a week', Duration(days: 7)),
    ('In a month', Duration(days: 30)),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> set(DateTime? at) async {
      for (final id in things) {
        final done = await ref.run(SetField(id, 'until', at?.millisecondsSinceEpoch));
        if (done == null) return;
      }
      if (!context.mounted) return;
      Navigator.of(context).pop();
      showYfToast(context, at == null ? 'It stays' : 'It goes ${sayWhen(at)}');
    }

    return _column([
      const _Title('Remove it by itself'),
      Text(
        now == null
            ? 'It goes from all your devices then, and is not kept in the Recycle bin.'
            : 'It goes ${sayWhen(now!)}.',
        style: YfType.body.copyWith(color: context.yf.inkSoft),
      ),
      for (final (label, span) in _spans)
        YfQuietButton(label: label, onTap: () => set(Clock.now().add(span))),
      if (now != null) YfQuietButton(label: 'Keep it', icon: Ph.check, onTap: () => set(null)),
    ]);
  }
}

/// The words of a thing in another language, on this device.
class TranslateSheet extends ConsumerStatefulWidget {
  const TranslateSheet({super.key, required this.text});
  final String text;

  @override
  ConsumerState<TranslateSheet> createState() => _TranslateSheetState();
}

class _TranslateSheetState extends ConsumerState<TranslateSheet> {
  String? _to;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final to = _to;
    final languages = ref.watch(askProvider(const Ask('languages'))).value?['languages'];
    final all = [for (final l in listOf(languages, (x) => x)) str(l is List ? l.first : l)];
    final done = to == null
        ? null
        : ref.watch(askProvider(Ask('translate', {'text': widget.text, 'from': '', 'to': to})));
    final got = done?.value;
    final needs = listOf(got?['needs'], str);
    final jobs = ref.now((s) => [for (final n in needs) s.job(n)]);
    final getting = jobs.any((j) => j.getting);
    final text = str(got?['text']);
    // The download came: the same question has an answer now.
    if (needs.isNotEmpty && jobs.every((j) => j.on && j.ready && j.size > 0)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.invalidate(
            askProvider(Ask('translate', {'text': widget.text, 'from': '', 'to': to})),
          );
        }
      });
    }
    return _column([
      const _Title('Translate'),
      YfChips<String>(
        inCard: true,
        choices: [for (final l in all) YfChoice(l, languageName(l))],
        value: to,
        onChanged: (l) => setState(() => _to = l),
      ),
      if (done?.hasError ?? false)
        Text(failureOf(done!.error!).text, style: YfType.body.copyWith(color: p.inkSoft))
      else if (needs.isNotEmpty) ...[
        Text(
          'This language needs a download of ${sayBytes(whole(got?['size']))}, once. '
          'Then it works on this device without internet.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        YfPrimaryButton(
          label: getting ? 'Getting it' : 'Get the language',
          icon: Ph.downloadSimple,
          busy: getting,
          trailing: getting
              ? sayPart(jobs.map((j) => j.part).reduce((a, b) => a + b) / jobs.length)
              : null,
          onTap: () async {
            for (final n in needs) {
              if (await ref.run(JobOn(n)) == null) return;
            }
          },
        ),
      ] else if (text.isNotEmpty) ...[
        SelectableText(text, style: YfType.body.copyWith(color: p.ink)),
        YfQuietButton(
          label: 'Copy',
          icon: Ph.copy,
          onTap: () async {
            await ref.read(pasteProvider).put({'text': text});
            if (context.mounted) showYfToast(context, 'Copied');
          },
        ),
      ] else if (done?.isLoading ?? false)
        Text('Translating', style: YfType.body.copyWith(color: p.inkSoft)),
    ]);
  }
}
