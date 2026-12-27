import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/amounts.dart';
import '../ui/kind.dart';
import '../ui/wide_page.dart';
import 'clock_note.dart';
import 'pick_thing.dart';
import 'space.dart';

/// One device: what goes there, what it may use, and the way out when it is lost.
class DevicePage extends ConsumerWidget {
  const DevicePage({super.key, required this.device});

  final String device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final d = ref.now((s) => s.device(device));
    final mine = ref.now((s) => s.me.id == device);
    if (d == null) {
      return YfPage(
        title: 'Device',
        children: [
          YfEmpty(
            icon: Ph.deviceMobileSlash,
            title: 'It is not in your chat any more',
            detail: 'Somebody removed it, here or on another device.',
            action: YfQuietButton(
              label: 'My devices',
              onPage: true,
              expand: false,
              onTap: () => context.go('/devices'),
            ),
          ),
        ],
      );
    }
    final what = mine ? 'What comes here' : 'What goes there';
    return SidesPage(
      title: d.name,
      first: [
        _Head(device: d, mine: mine),
        if (ref.now((s) => sayClocks(s.devices, only: mine ? null : d.id)) case final text?)
          ClockNote(text),
        YfSection(what),
        YfCard.rows([
          for (final (icon, title, detail, name) in [
            (
              Ph.clipboardText,
              'Clipboard',
              mine ? 'Copy there, paste here' : 'Copy here, paste there',
              'clip',
            ),
            (Ph.image, 'Photos and reels', null, 'photos'),
            (Ph.file, 'Files of any size', null, 'files'),
            (Ph.bell, 'Reminders', null, 'rings'),
          ])
            YfSwitchRow(
              icon: icon,
              title: title,
              detail: detail,
              value: d.takes(name),
              onChanged: (v) => ref.run(Wants(d.id, name, v)),
            ),
        ], gap: 6),
      ],
      second: [
        const YfSection('Home device'),
        YfCard(
          child: YfSwitchRow(
            icon: Ph.house,
            title: 'Make this the Home device',
            detail:
                'Keeps a full copy and feeds the others while they sleep. Pick one that stays on.',
            value: d.home,
            onChanged: (v) => ref.run(MakeHome(d.id, on: v)),
          ),
        ),
        YfCard.rows([
          YfRow(
            icon: Ph.hardDrives,
            title: 'Space it may use',
            detail: d.keep.limit == 0 ? 'As much as there is' : 'Up to ${sizeText(d.keep.limit)}',
            onTap: () => mine ? context.push('/storage') : showSpace(context, d.id),
          ),
          YfRow(
            icon: Ph.pencilSimple,
            title: 'Rename',
            trailing: const SizedBox.shrink(),
            onTap: () => _rename(context, ref, d),
          ),
        ]),
        if (!mine) ...[
          const SizedBox(height: YfSpace.xs),
          if (!d.connected && d.kind == ref.now((s) => s.me.kind))
            YfQuietButton(
              label: 'It is this ${thisIs(d)}, from before',
              icon: Ph.check,
              onTap: () => _same(context, ref, d),
            ),
          YfQuietButton(
            label: 'Lost it? Remove ${d.name}',
            icon: Ph.trash,
            danger: true,
            onTap: () => _remove(context, ref, d),
          ),
          Text(
            'It can’t open anything new, and wipes yfme when it next goes online.',
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
        ],
      ],
    );
  }

  /// yfme was deleted and installed again before it knew how to stay the same device.
  Future<void> _same(BuildContext context, WidgetRef ref, Device d) async {
    if (await ref.run(SameDevice(d.id)) == null || !context.mounted) return;
    showYfToast(context, 'The two are one now');
    context.go('/devices');
  }

  Future<void> _rename(BuildContext context, WidgetRef ref, Device d) async {
    final name = await showYfSheet<String>(context, builder: (_) => _Rename(name: d.name));
    if (name != null && name != d.name && context.mounted) await ref.run(RenameDevice(d.id, name));
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, Device d) async {
    final sure = await showYfSheet<bool>(context, builder: (_) => _Sure(name: d.name));
    if (sure != true || !context.mounted) return;
    final done = await ref.run(RemoveDevice(d.id));
    if (done == null || !context.mounted) return;
    showYfToast(context, '${d.name} is removed');
    context.go('/devices');
  }
}

class _Head extends ConsumerWidget {
  const _Head({required this.device, required this.mine});
  final Device device;
  final bool mine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final d = device;
    return YfCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.l,
        children: [
          Row(
            spacing: YfSpace.blocks,
            children: [
              YfBadge(iconOfDevice(d.kind, home: d.home), size: 64, filled: true),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: YfSpace.xs,
                  children: [
                    Text(d.name, style: YfType.heading.copyWith(color: p.ink)),
                    Text(_state(d), style: YfType.body.copyWith(color: p.inkSoft)),
                  ],
                ),
              ),
            ],
          ),
          if (!mine)
            Row(
              spacing: YfSpace.cards,
              children: [
                Expanded(
                  child: YfQuietButton(
                    label: 'Open on it',
                    icon: Ph.monitorArrowUp,
                    onTap: () => _open(context, ref),
                  ),
                ),
                Expanded(
                  child: YfQuietButton(
                    label: 'Ring it',
                    icon: Ph.bellRinging,
                    onTap: () => _ring(context, ref),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  String _state(Device d) {
    final kind = kindName(d.kind);
    if (mine) return '$kind, in your hands';
    if (!d.connected) {
      final seen = d.seen;
      return seen == null ? '$kind, not seen yet' : '$kind, seen ${agoText(seen)}';
    }
    return '$kind, ${switch (d.way) {
      LinkWay.relay => 'connected through a sealed relay',
      LinkWay.direct => 'connected over the internet',
      _ => 'connected over Wi-Fi',
    }}';
  }

  bool _awake(BuildContext context) {
    if (device.connected) return true;
    showYfToast(context, '${device.name} is asleep. Wake it first.');
    return false;
  }

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    if (!_awake(context)) return;
    final t = await pickThing(context, 'Open on ${device.name}');
    if (t == null || !context.mounted) return;
    final done = await ref.run(DoOn(device.id, {'t': 'open', 'thing': t.id}));
    if (done != null && context.mounted) showYfToast(context, 'It opens on ${device.name}');
  }

  Future<void> _ring(BuildContext context, WidgetRef ref) async {
    if (!_awake(context)) return;
    final done = await ref.run(DoOn(device.id, const {'t': 'ring'}));
    if (done != null && context.mounted) showYfToast(context, '${device.name} rings now');
  }
}

class _Rename extends StatefulWidget {
  const _Rename({required this.name});
  final String name;

  @override
  State<_Rename> createState() => _RenameState();
}

class _RenameState extends State<_Rename> {
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final name = _name.text.trim();
    void done() {
      final now = _name.text.trim();
      if (now.isNotEmpty) Navigator.of(context).pop(now);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('What is it called?', style: YfType.heading.copyWith(color: p.ink)),
        TextField(
          controller: _name,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          style: YfType.body.copyWith(color: p.ink),
          decoration: const InputDecoration(hintText: 'A name', counterText: ''),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => done(),
        ),
        YfPrimaryButton(label: 'Rename', icon: Ph.check, onTap: name.isEmpty ? null : done),
      ],
    );
  }
}

/// Asks once, and says which one.
class _Sure extends StatelessWidget {
  const _Sure({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Remove $name?', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          'It leaves your chat at once. When it next goes online, yfme wipes everything on it. What only '
          '$name has is lost with it.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        YfQuietButton(
          label: 'Remove $name',
          icon: Ph.trash,
          danger: true,
          onTap: () => Navigator.of(context).pop(true),
        ),
        YfQuietButton(label: 'Keep it', onTap: () => Navigator.of(context).pop(false)),
      ],
    );
  }
}
