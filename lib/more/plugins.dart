import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/pick.dart';
import '../system/plugin_keys.dart';
import '../ui/amounts.dart';
import '../ui/button_row.dart';
import '../ui/plain_field.dart';
import '../ui/say.dart';
import 'backup.dart';

const _ask = Ask('plugins');

/// Icons a plugin can name in its `plugin.json`. Any other shows as a piece of a puzzle.
const _icons = {
  'export': Ph.export,
  'printer': Ph.printer,
  'megaphone': Ph.megaphone,
  'textAa': Ph.textAa,
  'translate': Ph.translate,
  'calendar': Ph.calendar,
  'envelope': Ph.envelope,
  'globe': Ph.globe,
  'image': Ph.image,
  'note': Ph.note,
  'link': Ph.link,
  'code': Ph.code,
  'terminalWindow': Ph.terminalWindow,
  'magicWand': Ph.magicWand,
  'paperPlaneTilt': Ph.paperPlaneTilt,
};

IconData _iconOf(Map<String, Object?> info) => _icons[info['icon']] ?? Ph.puzzlePiece;

/// Small programs that add buttons and steps.
class PluginsRow extends ConsumerWidget {
  const PluginsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = listOf(ref.watch(askProvider(_ask)).value?['plugins'], object);
    final names = [for (final p in all) str(object(p['info'])['name'])];
    return YfRow(
      icon: Ph.puzzlePiece,
      title: 'Plugins',
      detail: context.yfWide || names.isEmpty
          ? 'Small programs that add buttons'
          : [
              for (final (i, n) in names.take(2).indexed) i == 0 ? n : n.toLowerCase(),
              if (names.length > 2) '${names.length - 2} more',
            ].join(', '),
      onTap: () =>
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PluginsPage())),
    );
  }
}

class PluginsPage extends ConsumerWidget {
  const PluginsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final answer = ref.watch(askProvider(_ask));
    final all = listOf(answer.value?['plugins'], object);
    final computer = ref.now((s) => s.me.computer);
    return YfPage(
      title: 'Plugins',
      children: [
        Text(
          'Small programs that add buttons to a thing and steps to a rule. Each can do only what you allow.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        if (answer.hasError && !answer.hasValue)
          YfEmpty(
            icon: Ph.warning,
            title: 'They could not be read',
            detail: failureOf(answer.error!).text,
            action: YfQuietButton(
              label: 'Try again',
              expand: false,
              onPage: true,
              onTap: () => ref.invalidate(askProvider(_ask)),
            ),
          )
        else if (!answer.hasValue)
          const Center(child: CircularProgressIndicator())
        else if (all.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: YfSpace.xxl),
            child: YfEmpty(
              icon: Ph.puzzlePiece,
              title: 'No plugins yet',
              detail: 'There is no store. You add one from a folder or a zip that you trust.',
            ),
          )
        else
          YfCard.rows([for (final x in all) _PluginRow(x)], gap: YfSpace.m),
        if (computer)
          YfQuietButton(
            label: 'Add from a folder',
            icon: Ph.folderOpen,
            onPage: true,
            onTap: () async {
              final path = await pickFolder(
                context,
                ref,
                'yfme copies the plugin from the folder you pick.',
              );
              if (path != null && context.mounted) await _add(context, ref, path);
            },
          ),
        YfQuietButton(
          label: 'Add from a zip',
          icon: Ph.fileZip,
          onPage: true,
          onTap: () async {
            try {
              final path = (await ref.read(pickerProvider).files()).firstOrNull?.path;
              if (path != null && context.mounted) await _add(context, ref, path);
            } on Object catch (e) {
              if (context.mounted) showFailure(context, e);
            }
          },
        ),
      ],
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref, String path) async {
    final Map<String, Object?> info;
    try {
      info = await ref.read(coreProvider).run(AddPlugin(path));
    } on Object catch (e) {
      if (!context.mounted) return;
      return failureOf(e).code == 'not_supported'
          ? showYfToast(context, 'That is no plugin. One has a file “plugin.json” in it.')
          : showFailure(context, e);
    }
    ref.invalidate(askProvider(_ask));
    if (context.mounted) await allowPlugin(context, ref, info);
  }
}

/// A permission as a person reads it. The words stand in `docs/plugins.md`.
(IconData, String) permissionText(String p) {
  final (kind, what) = switch (p.indexOf(':')) {
    -1 => (p, ''),
    final n => (p.substring(0, n), p.substring(n + 1)),
  };
  return switch (kind) {
    'files' => (Ph.file, 'Read the files of the thing you use it on'),
    'net' => (Ph.globe, 'Send to and read from $what'),
    'run' => (Ph.terminalWindow, 'Run the program “$what” on this computer'),
    'print' => (Ph.printer, 'Print'),
    'secret' => (Ph.key, 'Use your “$what”, which it asks you for'),
    _ => (Ph.question, p),
  };
}

/// Shows what a plugin wants and asks. Then asks for its keys.
Future<void> allowPlugin(BuildContext context, WidgetRef ref, Map<String, Object?> info) async {
  final id = str(info['id']);
  final wants = listOf(info['permissions'], str);
  final yesDo = await showYfSheet<bool>(
    context,
    builder: (context) {
      final p = context.yf;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: YfBadge(_iconOf(info), size: 56),
          ),
          Text(
            wants.isEmpty ? 'Use ${str(info['name'])}?' : '${str(info['name'])} wants to',
            style: YfType.heading.copyWith(color: p.ink),
          ),
          if (wants.isEmpty)
            Text(
              'It wants nothing but the words of the thing you use it on.',
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
          for (final w in wants) YfRow(icon: permissionText(w).$1, title: permissionText(w).$2),
          Text(
            'Hidden things are never given to a plugin.',
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
          YfPrimaryButton(
            label: wants.isEmpty ? 'Use it' : 'Allow it',
            icon: Ph.check,
            onTap: () => Navigator.of(context).pop(true),
          ),
          YfQuietButton(label: 'Not now', onTap: () => Navigator.of(context).pop(false)),
        ],
      );
    },
  );
  if (yesDo != true || !context.mounted) return;
  if (await ref.run(AllowPlugin(id, wants)) == null) return;
  for (final w in wants.where((w) => w.startsWith('secret:'))) {
    if (!context.mounted) return;
    await askKey(context, id, w.substring('secret:'.length));
  }
}

/// Asks for one key of a plugin.
Future<void> askKey(BuildContext context, String plugin, String name) => showYfSheet<void>(
  context,
  builder: (_) => _KeySheet(plugin: plugin, name: name),
);

class _KeySheet extends ConsumerStatefulWidget {
  const _KeySheet({required this.plugin, required this.name});
  final String plugin;
  final String name;

  @override
  ConsumerState<_KeySheet> createState() => _KeySheetState();
}

class _KeySheetState extends ConsumerState<_KeySheet> {
  final _key = TextEditingController();
  String? _problem;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _keep() async {
    final v = _key.text.trim();
    if (v.isEmpty) return setState(() => _problem = 'Paste or write it here');
    try {
      await ref
          .read(pluginKeysProvider)
          .keep(ref.read(coreProvider), widget.plugin, widget.name, v);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      final f = failureOf(e);
      if (!mounted) return;
      setState(
        () => _problem = f.why == 'safe'
            ? 'It works until yfme is closed. The safe of this system did not take it.'
            : f.text,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Its “${widget.name}”', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          'It stays in the safe of this system. No other plugin sees it, and it goes to no other device.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        PlainField(
          controller: _key,
          label: widget.name,
          error: _problem,
          autofocus: true,
          keyboard: TextInputType.visiblePassword,
          onSubmitted: _keep,
        ),
        YfPrimaryButton(label: 'Keep it', icon: Ph.key, onTap: _keep),
      ],
    );
  }
}

class _PluginRow extends ConsumerWidget {
  const _PluginRow(this.plugin);
  final Map<String, Object?> plugin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = object(plugin['info']);
    final id = str(info['id']);
    final asks = listOf(plugin['asks'], str);
    return YfRow(
      icon: _iconOf(info),
      title: str(info['name']),
      detail: plugin['problem'] != null
          ? 'It does not work with this yfme'
          : asks.isNotEmpty
          ? 'Waits until you allow what it wants'
          : str(info['about']),
      trailing: Semantics(
        label: 'Use ${str(info['name'])}',
        child: YfSwitch(
          value: yes(plugin['on']) && asks.isEmpty,
          onChanged: (on) => on && asks.isNotEmpty
              ? allowPlugin(context, ref, info)
              : ref.run(SwitchPlugin(id, on)),
        ),
      ),
      onTap: () => showYfSheet<void>(context, builder: (_) => _PluginSheet(id)),
    );
  }
}

/// What one plugin adds, may do and knows.
class _PluginSheet extends ConsumerStatefulWidget {
  const _PluginSheet(this.id);
  final String id;

  @override
  ConsumerState<_PluginSheet> createState() => _PluginSheetState();
}

class _PluginSheetState extends ConsumerState<_PluginSheet> {
  Set<String> _keys = const {};

  @override
  void initState() {
    super.initState();
    _look().ignore();
  }

  Future<void> _look() async {
    final keys = await ref.read(pluginKeysProvider).namesOf(widget.id);
    if (mounted) setState(() => _keys = keys);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final all = listOf(ref.watch(askProvider(_ask)).value?['plugins'], object);
    final plugin = all.where((x) => object(x['info'])['id'] == widget.id).firstOrNull;
    if (plugin == null) return const SizedBox.shrink();
    final info = object(plugin['info']);
    final wants = listOf(info['permissions'], str);
    final adds = [for (final b in listOf(plugin['buttons'], object)) '“${str(b['label'])}”'];
    final steps = [for (final b in listOf(plugin['steps'], object)) '“${str(b['label'])}”'];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(
          '${str(info['name'])} ${str(info['version'])}',
          style: YfType.heading.copyWith(color: p.ink),
        ),
        Text(
          [
            if (str(info['about']).isNotEmpty) str(info['about']),
            if (adds.isNotEmpty)
              '${sayCount(adds.length, 'button')} on a thing: ${listText(adds)}.',
            if (steps.isNotEmpty) 'In a rule: ${listText(steps)}.',
          ].join(' '),
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        for (final w in wants)
          w.startsWith('secret:')
              ? ButtonRow(
                  icon: Ph.key,
                  title: 'Its “${w.substring(7)}”',
                  detail: _keys.contains(w.substring(7)) ? 'Kept on this device' : 'Not there yet',
                  button: YfQuietButton(
                    label: _keys.contains(w.substring(7)) ? 'Change' : 'Write it',
                    expand: false,
                    onTap: () async {
                      await askKey(context, widget.id, w.substring(7));
                      await _look();
                    },
                  ),
                )
              : YfRow(icon: permissionText(w).$1, title: permissionText(w).$2),
        YfQuietButton(
          label: 'Remove it',
          icon: Ph.trash,
          danger: true,
          onTap: () async {
            if (await ref.run(RemovePlugin(widget.id)) == null) return;
            await ref.read(pluginKeysProvider).forget(widget.id);
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
        Text(
          'Removing it takes its files and its keys away. What it made stays.',
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
      ],
    );
  }
}
