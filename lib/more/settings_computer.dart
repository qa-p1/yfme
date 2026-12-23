import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/computer.dart';
import '../system/disk_lock.dart';
import '../system/pick.dart';
import '../ui/amounts.dart';
import '../ui/button_row.dart';
import '../ui/say.dart';
import '../ui/space_bar.dart';
import 'keys_sheet.dart';

/// Shortcuts, the file manager's menu, and starting with the computer.
List<Widget> reachRows(BuildContext context, WidgetRef ref) {
  Widget opens(IconData icon, String name, String route) => YfRow(
    icon: icon,
    title: shortcutNames[name]!,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: YfSpace.m,
      children: [
        KeyPill(name),
        Icon(Ph.caretRight, size: 16, color: context.yf.inkFaint),
      ],
    ),
    onTap: () => context.push(route),
  );
  return [
    opens(Ph.keyboard, 'popup', '/popup'),
    opens(Ph.clipboardText, 'picker', '/picker'),
    YfRow(icon: Ph.monitor, title: shortcutNames['shot']!, trailing: const KeyPill('shot')),
    if (ref.now((s) => s.me.kind == DeviceKind.macos) &&
        ref.watch(askProvider(_MayPaste.ask)).value?['may'] == false)
      const _MayPaste(),
    const _RightClick(),
    const _StartsUp(),
  ];
}

/// A Mac lets yfme press keys in other apps only when its person says so. Without it the picker copies, and the paste is theirs.
class _MayPaste extends ConsumerStatefulWidget {
  const _MayPaste();

  static const ask = Ask('may_paste');

  @override
  ConsumerState<_MayPaste> createState() => _MayPasteState();
}

class _MayPasteState extends ConsumerState<_MayPaste> {
  // Back from the settings of the Mac.
  late final _life = AppLifecycleListener(
    onResume: () => ref.invalidate(askProvider(_MayPaste.ask)),
  );

  @override
  void initState() {
    super.initState();
    _life;
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _allow() async {
    try {
      await ref.read(coreProvider).ask(const Ask('may_paste', {'ask': true}));
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
    if (mounted) ref.invalidate(askProvider(_MayPaste.ask));
  }

  @override
  Widget build(BuildContext context) {
    return ButtonRow(
      icon: Ph.clipboardText,
      title: 'Paste into other apps',
      detail: 'Your Mac asks for it under Accessibility',
      button: YfQuietButton(label: 'Allow', expand: false, onTap: () => _allow().ignore()),
    );
  }
}

class _RightClick extends ConsumerStatefulWidget {
  const _RightClick();

  @override
  ConsumerState<_RightClick> createState() => _RightClickState();
}

class _RightClickState extends ConsumerState<_RightClick> {
  late final ComputerWays _computer = ref.read(computerProvider);
  bool? _on;

  @override
  void initState() {
    super.initState();
    _look().ignore();
  }

  Future<void> _look() async {
    final on = await _computer.rightClick;
    if (mounted) setState(() => _on = on);
  }

  Future<void> _turn(bool on) async {
    setState(() => _on = on);
    try {
      await _computer.setRightClick(on: on);
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
    // What is there counts, not what was asked for.
    if (mounted) await _look();
  }

  @override
  Widget build(BuildContext context) => YfSwitchRow(
    icon: Ph.cursorClick,
    title: '“Send to yfme” on right-click',
    detail: _computer.noRightClick ?? 'In your file manager',
    value: _on ?? false,
    onChanged: _on == null || _computer.noRightClick != null ? null : _turn,
  );
}

class _StartsUp extends ConsumerStatefulWidget {
  const _StartsUp();

  @override
  ConsumerState<_StartsUp> createState() => _StartsUpState();
}

class _StartsUpState extends ConsumerState<_StartsUp> {
  late final ComputerWays _computer = ref.read(computerProvider);

  Future<void> _turn(bool on) async {
    try {
      _computer.startUp(on: on);
      await ref.run(Setting('start_with_system', on));
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => YfSwitchRow(
    icon: Ph.power,
    title: 'Start with the computer',
    value: _computer.startsUp,
    onChanged: _turn,
  );
}

/// How full it is, and where the files lie.
class SpaceHere extends ConsumerStatefulWidget {
  const SpaceHere({super.key});

  @override
  ConsumerState<SpaceHere> createState() => _SpaceHereState();
}

class _SpaceHereState extends ConsumerState<SpaceHere> {
  StreamSubscription<CoreEvent>? _events;

  /// How far the files are on their way to another folder.
  double? _moving;

  @override
  void initState() {
    super.initState();
    _events = ref.read(coreProvider).events.listen((e) {
      if (e is LongStep && e.what == 'moving_files' && mounted) {
        setState(() => _moving = e.done >= e.of ? null : e.part);
      }
    });
  }

  @override
  void dispose() {
    _events?.cancel().ignore();
    super.dispose();
  }

  Future<void> _move() async {
    final to = await ref.read(pickerProvider).folder();
    final path = to?.path ?? '';
    if (path.isEmpty || !mounted) return;
    setState(() => _moving = 0);
    final done = await ref.run(Setting('files_dir', path));
    if (!mounted) return;
    setState(() => _moving = null);
    if (done != null) showYfToast(context, 'Your files are there now');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final a = ref.watch(askProvider(const Ask('storage'))).value;
    final limit = ref.now((s) => s.me.keep.limit);
    final dir = ref.now((s) => str(s.settings['files_dir']));
    final moving = _moving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.s,
      children: [
        if (a != null)
          YfPress(
            radius: YfRadii.badge,
            onTap: () => context.push('/storage'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: YfSpace.m,
              children: [
                SpaceBar(storage: a),
                Text(
                  '${sizeText(whole(a['used']))} used, ${limit == 0 ? '${sizeText(whole(a['disk_free']))} free' : 'stop at ${sizeText(limit)}'}',
                  style: YfType.body.copyWith(color: p.inkSoft),
                ),
              ],
            ),
          ),
        ButtonRow(
          icon: Ph.folderOpen,
          title: 'Where files are kept',
          detail: moving != null
              ? 'Moving them, ${sayPart(moving)}'
              : dir.isEmpty
              ? 'In yfme’s own folder'
              : dir,
          button: YfQuietButton(label: 'Move', expand: false, onTap: moving == null ? _move : null),
        ),
      ],
    );
  }
}

/// When the last backup was made, and where. With [button] it can be made from here.
class BackupRow extends ConsumerWidget {
  const BackupRow({super.key, this.button = false});
  final bool button;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(askProvider(const Ask('backup'))).value;
    final running = ref.now((s) => s.backup);
    final folder = str(a?['folder']);
    final name = folder.split(RegExp(r'[/\\]')).where((x) => x.isNotEmpty).lastOrNull ?? folder;
    final at = momentOr(a?['at']);
    final ago = at == null ? '' : sayAgo(at);
    void open() => context.push('/backup');
    // Without a folder, or with its disk away, the page says what is to be done.
    void now() {
      if (folder.isEmpty || a?['there'] != true) return open();
      ref.run(Backup(folder));
    }

    return YfRow(
      icon: Ph.floppyDisk,
      title: 'Backup',
      detail: running != null
          ? 'Backing up, ${sayPart(running.part)}'
          : at == null
          ? 'None yet'
          : '${ago[0].toUpperCase()}${ago.substring(1)}, to “$name”',
      trailing: button
          ? YfQuietButton(label: 'Back up', expand: false, onTap: running == null ? now : null)
          : null,
      onTap: open,
    );
  }
}

/// What an open disk means, and what helps.
Future<void> showDiskLock(BuildContext context) =>
    showYfSheet<void>(context, builder: (_) => const _DiskSheet());

class _DiskSheet extends ConsumerWidget {
  const _DiskSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final lock = ref.watch(diskLockProvider);
    final how = switch (ref.now((s) => s.me.kind)) {
      DeviceKind.windows =>
        'Turn on device encryption or BitLocker in the settings of Windows. It takes a while and goes on beside your '
            'work.',
      DeviceKind.macos => 'Turn on FileVault in the System Settings. It goes on beside your work.',
      _ =>
        'On Linux the disk is encrypted when the system is installed. The installer asks for it.',
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('This disk is not encrypted', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          'Your files and your chat lie on it as they are. Whoever takes the disk out can read them. What is under '
          'Hidden is sealed.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        Text(how, style: YfType.body.copyWith(color: p.ink)),
        if (lock.settings != null)
          YfPrimaryButton(
            label: 'Open the settings',
            icon: Ph.gearSix,
            onTap: () async {
              try {
                await lock.openSettings();
              } on Object catch (e) {
                if (context.mounted) showFailure(context, e);
              }
            },
          ),
        YfQuietButton(label: 'Close', onTap: () => Navigator.of(context).pop()),
      ],
    );
  }
}
