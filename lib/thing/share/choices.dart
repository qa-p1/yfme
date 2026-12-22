import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../core/live.dart';
import '../../ui/collection_look.dart';
import '../../ui/plain_field.dart';
import '../../ui/say.dart';
import '../../ui/when_field.dart';

/// The collections something can go in, the one used last first.
class PutIn extends ConsumerWidget {
  const PutIn({super.key, required this.chosen, required this.onTurn});
  final Set<String> chosen;
  final ValueChanged<String> onTurn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final all = listOf(
      ref.watch(askProvider(const Ask('collections'))).value?['collections'],
      object,
    );
    // The newest thing that is in one. It holds on every device, also after yfme was closed.
    final last = ref
        .watch(pageProvider(const Query()))
        .things
        .where((t) => t.collections.isNotEmpty)
        .firstOrNull
        ?.collections;
    final sorted = [
      ...all.where((c) => last?.contains(c['id']) ?? false),
      ...all.where((c) => !(last?.contains(c['id']) ?? false)),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        spacing: YfSpace.s,
        children: [
          for (final c in sorted)
            _Chip(
              icon: collectionIcon(str(c['icon'])),
              label: str(c['name']),
              on: chosen.contains(c['id']),
              onTap: () => onTurn(str(c['id'])),
            ),
          _Chip(
            icon: Ph.plus,
            label: 'New',
            onTap: () async {
              final id = await showYfSheet<String>(context, builder: (_) => const _NewSheet());
              if (id != null) onTurn(id);
            },
            color: p.surface,
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.on = false,
    this.color,
  });
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final fg = on ? p.onAccent : p.ink;
    return YfPress(
      onTap: onTap,
      radius: YfRadii.chip,
      selected: on,
      color: on ? p.accent : color ?? p.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: YfSize.chip),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: Row(
            spacing: 7,
            children: [
              Icon(icon, size: 18, color: fg),
              Text(label, style: YfType.strong.copyWith(color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A new collection by its name. Its colour and icon can be chosen on its own page.
class _NewSheet extends ConsumerStatefulWidget {
  const _NewSheet();

  @override
  ConsumerState<_NewSheet> createState() => _NewSheetState();
}

class _NewSheetState extends ConsumerState<_NewSheet> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final done = await ref.run(
      SaveCollection({'name': name, 'icon': 'stack', 'color': YfSwatch.plum.name}),
    );
    if (done != null && mounted) Navigator.of(context).pop(str(done['value']));
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Text('New collection', style: YfType.heading.copyWith(color: context.yf.ink)),
      PlainField(controller: _name, label: 'Name', autofocus: true, onSubmitted: _make),
      YfPrimaryButton(label: 'Make it', icon: Ph.plus, onTap: _make),
    ],
  );
}

/// A time that stands in the note, as the core reads it.
final whenInProvider = FutureProvider.autoDispose.family<DateTime?, String>((ref, note) async {
  if (note.trim().isEmpty) return null;
  final core = ref.watch(coreProvider);
  // "For Sunday. Buy basil." holds its time in one of its sentences.
  for (final part in [...note.split(RegExp(r'[.!?\n]+\s*')), note]) {
    if (part.trim().isEmpty) continue;
    final at = momentOr(object((await core.ask(Ask('when', {'text': part})))['when'])['at']);
    if (at != null && at.isAfter(Clock.now())) return at;
  }
  return null;
}, retry: (_, _) => null);

/// "Remind me". A time that stands in the note is offered; without one the switch asks for it.
class RemindRow extends ConsumerWidget {
  const RemindRow({
    super.key,
    required this.note,
    required this.name,
    required this.remind,
    required this.onChanged,
  });
  final String note;
  final String name;
  final Remind? remind;
  final ValueChanged<Remind?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = ref.watch(whenInProvider(note)).value;
    final at = remind?.at ?? found;
    Future<void> pick() async {
      final got = await showYfSheet<Remind>(
        context,
        builder: (_) => _WhenSheet(remind?.at == null ? '' : sayWhen(remind!.at!), name),
      );
      if (got != null) onChanged(got);
    }

    return YfSwitchRow(
      icon: Ph.bell,
      title: 'Remind me',
      detail: at == null ? 'Not set' : _say(at),
      value: remind != null,
      onChanged: (on) {
        if (!on) return onChanged(null);
        found == null ? pick().ignore() : onChanged(Remind(at: found, text: name));
      },
    );
  }

  /// `Sunday at 11:00`.
  static String _say(DateTime at) => sayWhen(at).replaceFirst(', ', ' at ');
}

class _WhenSheet extends ConsumerStatefulWidget {
  const _WhenSheet(this.was, this.name);
  final String was;
  final String name;

  @override
  ConsumerState<_WhenSheet> createState() => _WhenSheetState();
}

class _WhenSheetState extends ConsumerState<_WhenSheet> {
  late final _text = TextEditingController(text: widget.was);
  Understood _now = const Understood();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final at = _now.at;
    final good = at != null && at.isAfter(Clock.now());
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        WhenField(
          controller: _text,
          autofocus: true,
          hint: 'on Sunday at eleven',
          read: (text) async =>
              (await ref.read(coreProvider).ask(Ask('when', {'text': text})))['when'],
          onRead: (x) => mounted ? setState(() => _now = x) : null,
          title: good ? sayWhen(at) : 'When?',
          line: good
              ? widget.name
              : at != null
              ? 'That is over already.'
              : 'Write a day or a time.',
        ),
        YfPrimaryButton(
          label: 'Remind me then',
          icon: Ph.check,
          onTap: good
              ? () =>
                    Navigator.of(context).pop(Remind(at: at, every: _now.every, text: widget.name))
              : null,
        ),
      ],
    );
  }
}

/// "On all devices", or only one of them.
class ToRow extends ConsumerWidget {
  const ToRow({super.key, required this.to, required this.size, required this.onChanged});

  /// Null is all.
  final String? to;
  final int? size;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (me, all) = ref.now((s) => (s.me, [...s.devices]));
    // With one device there is nothing to choose.
    if (all.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.s,
      children: [
        YfSwitchRow(
          icon: Ph.devices,
          title: 'On all devices',
          detail: to != null
              ? 'Only on the one you pick'
              : size == null
              ? 'The size shows when it is known'
              : sayBytes(size!),
          value: to == null,
          onChanged: (on) => onChanged(on ? null : me.id),
        ),
        if (to != null)
          YfChips<String>(
            inCard: true,
            choices: [YfChoice(me.id, 'Only here'), for (final d in all) YfChoice(d.id, d.name)],
            value: to,
            onChanged: onChanged,
          ),
      ],
    );
  }
}
