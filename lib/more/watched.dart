import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/albums.dart';
import '../ui/button_row.dart';
import '../ui/filter_chips.dart';
import '../ui/kind.dart';
import '../ui/rule_text.dart';
import '../ui/say.dart';
import 'backup.dart';

const _ask = Ask('watched');

/// Folders whose new files go in the chat by themselves, and the camera of a phone.
class WatchedCard extends ConsumerWidget {
  const WatchedCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(askProvider(_ask));
    final all = listOf(answer.value?['folders'], object);
    final me = ref.now((s) => s.me);
    final names = ref.now((s) => {for (final d in s.all) d.id: d.name});
    if (!answer.hasValue && !answer.hasError) {
      return const YfCard(child: Center(child: CircularProgressIndicator()));
    }
    bool isMine(Map<String, Object?> w) => str(w['device']).isEmpty || w['device'] == me.id;
    final camera = !me.computer && (ref.watch(albumsProvider).can || all.any(isMine));
    if (all.isEmpty && !me.computer && !camera && !answer.hasError) {
      return const YfCard(
        child: YfRow(
          icon: Ph.folder,
          title: 'No folders yet',
          detail: 'Choose them in yfme on a computer',
        ),
      );
    }
    return YfCard.rows([
      if (answer.hasError && !answer.hasValue)
        ButtonRow(
          icon: Ph.warning,
          title: 'The folders could not be read',
          detail: failureOf(answer.error!).text,
          button: YfQuietButton(
            label: 'Try again',
            expand: false,
            onTap: () => ref.invalidate(askProvider(_ask)),
          ),
        ),
      for (final w in all)
        if (me.computer && isMine(w))
          _Mine(folder: w, to: names[w['to']])
        else if (!isMine(w))
          YfRow(
            icon: _iconOf(str(w['path'])),
            title: '${lastOf(str(w['path']))} on ${names[w['device']] ?? 'another device'}',
            detail: yes(w['on']) ? 'New files show up here' : 'Off',
          ),
      if (me.computer)
        YfRow(
          icon: Ph.plus,
          title: 'Add a folder',
          detail: 'What appears in it appears in the chat',
          onTap: () => _add(context, ref),
        )
      else if (camera)
        _Camera(sent: whole(all.where(isMine).firstOrNull?['sent'])),
    ], gap: YfSpace.m);
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final path = await pickFolder(context, ref, 'yfme looks for new files in the folder you pick.');
    if (path == null || !context.mounted) return;
    final now = _setting(ref);
    if (now.any((w) => w['path'] == path)) {
      return showYfToast(context, 'yfme watches this folder already');
    }
    try {
      await ref.read(coreProvider).ask(Ask('may_watch', {'path': path}));
    } on Object catch (e) {
      if (!context.mounted) return;
      return failureOf(e).code == 'refused'
          ? showYfToast(context, 'yfme writes into this folder itself. Pick another one.')
          : showFailure(context, e);
    }
    if (!context.mounted) return;
    await ref.run(
      Setting('watched', [
        ...now,
        {'path': path, 'on': true, 'to': null, 'versions': false},
      ]),
    );
    if (context.mounted) showYfToast(context, 'New files in “${lastOf(path)}” come by themselves');
  }
}

/// The folders as the setting keeps them, without what the core counted.
List<Map<String, Object?>> _setting(WidgetRef ref) => [
  for (final w in listOf(ref.read(askProvider(_ask)).value?['folders'], object))
    {'path': w['path'], 'on': w['on'], 'to': w['to'], 'versions': yes(w['versions'])},
];

Future<void> _change(WidgetRef ref, String path, Map<String, Object?>? to) => ref.run(
  Setting('watched', [
    for (final w in _setting(ref))
      if (w['path'] != path) w else if (to != null) {...w, ...to},
  ]),
);

bool _shots(String name) =>
    RegExp('screenshot|bildschirmfoto|captura|capture', caseSensitive: false).hasMatch(name);

IconData _iconOf(String path) => switch (lastOf(path)) {
  final n when _shots(n) => Ph.monitor,
  'Camera' || 'DCIM' => Ph.camera,
  final n when n.toLowerCase().startsWith('download') => Ph.folderOpen,
  _ => Ph.folder,
};

/// What becomes of the files in it.
String watchedText(Map<String, Object?> w, String? to) => !yes(w['there'])
    ? 'This folder is not there now'
    : yes(w['versions'])
    ? 'Changes go to ${to ?? 'your devices'}, older versions kept'
    : to != null
    ? 'New files go to $to'
    : _shots(lastOf(str(w['path'])))
    ? 'Every one, with its words'
    : 'New files show up in the chat';

class _Mine extends ConsumerWidget {
  const _Mine({required this.folder, required this.to});
  final Map<String, Object?> folder;
  final String? to;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = str(folder['path']);
    final name = lastOf(path);
    return YfRow(
      icon: _iconOf(path),
      title: name,
      detail: watchedText(folder, to),
      trailing: Semantics(
        label: 'Watch $name',
        child: YfSwitch(value: yes(folder['on']), onChanged: (v) => _change(ref, path, {'on': v})),
      ),
      onTap: () => showYfSheet<void>(context, builder: (_) => _FolderSheet(path)),
    );
  }
}

class _FolderSheet extends ConsumerWidget {
  const _FolderSheet(this.path);
  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final all = listOf(ref.watch(askProvider(_ask)).value?['folders'], object);
    final w = all.where((w) => w['path'] == path).firstOrNull ?? const <String, Object?>{};
    final others = ref.now((s) => s.devices);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(lastOf(path), style: YfType.heading.copyWith(color: p.ink)),
        Text(
          '$path\n${sayCount(whole(w['sent']), 'file')} sent so far',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        if (others.isNotEmpty) ...[
          Text('New files go to', style: YfType.strong.copyWith(color: p.ink)),
          YfChips<String>(
            inCard: true,
            value: str(w['to']),
            choices: [
              const YfChoice('', 'Every device'),
              for (final d in others)
                YfChoice(d.id, d.name, icon: iconOfDevice(d.kind, home: d.home)),
            ],
            onChanged: (id) => _change(ref, path, {'to': id.isEmpty ? null : id}),
          ),
        ],
        YfSwitchRow(
          icon: Ph.clockCounterClockwise,
          title: 'Keep older versions',
          detail: 'All of it with its folders, and what a file was before each change',
          value: yes(w['versions']),
          onChanged: (v) => _change(ref, path, {'versions': v}),
        ),
        YfQuietButton(
          label: 'Stop watching it',
          icon: Ph.eyeSlash,
          danger: true,
          onTap: () {
            _change(ref, path, null).ignore();
            Navigator.of(context).pop();
          },
        ),
        Text('What it sent stays in the chat.', style: YfType.caption.copyWith(color: p.inkSoft)),
      ],
    );
  }
}

/// New photos and videos of this phone.
class _Camera extends ConsumerWidget {
  const _Camera({required this.sent});
  final int sent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums = ref.now((s) => listOf(s.settings['albums'], (a) => str(object(a)['name'])));
    return YfRow(
      icon: Ph.camera,
      title: 'Camera on this ${ref.now((s) => s.me.phone) ? 'phone' : 'iPad'}',
      detail: sent > 0
          ? '${sayCount(sent, 'photo')} backed up'
          : albums.isEmpty
          ? 'Off. New photos can come by themselves'
          : 'New ones from ${albums.length > 2 ? '${albums.length} albums' : albums.join(' and ')}',
      onTap: () => showYfSheet<void>(context, builder: (_) => const _AlbumSheet()),
    );
  }
}

class _AlbumSheet extends ConsumerStatefulWidget {
  const _AlbumSheet();

  @override
  ConsumerState<_AlbumSheet> createState() => _AlbumSheetState();
}

class _AlbumSheetState extends ConsumerState<_AlbumSheet> {
  late final Albums _albums = ref.read(albumsProvider);
  List<Album>? _all;
  AppFailure? _problem;
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    _albums.allowed.then((may) {
      if (may && mounted) _list().ignore();
    }).ignore();
  }

  Future<void> _list() async {
    setState(() => (_asked = true, _problem = null));
    try {
      final all = await _albums.list();
      if (mounted) setState(() => _all = all);
    } on Object catch (e) {
      if (mounted) setState(() => _problem = failureOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final now = ref.now((s) => listOf(s.settings['albums'], object));
    final all = _all;
    void turn(Album a) => ref.run(
      Setting('albums', [
        for (final x in now)
          if (x['id'] != a.id) x,
        if (now.every((x) => x['id'] != a.id)) {'id': a.id, 'name': a.name},
      ]),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Photos that send themselves', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          'Pick the albums. Every new photo and video in them goes in the chat once. What you delete on the phone stays '
          'in yfme.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        if (all != null)
          all.isEmpty
              ? Text('There is no album yet.', style: YfType.body.copyWith(color: p.ink))
              : FilterChips(scroll: false, [
                  for (final a in all)
                    Filter(
                      '${a.name}, ${sayNumber(a.count)}',
                      on: now.any((x) => x['id'] == a.id),
                      onTap: () => turn(a),
                    ),
                ])
        else if (_problem != null) ...[
          Text(
            _problem!.code == 'no_permission'
                ? 'yfme has to see all photos, or new ones would never be among them. Allow it in the settings.'
                : _problem!.text,
            style: YfType.body.copyWith(color: p.warn),
          ),
          YfPrimaryButton(
            label: _problem!.code == 'no_permission' ? 'Open the settings' : 'Try again',
            icon: Ph.gearSix,
            onTap: _problem!.code == 'no_permission' ? _albums.openSettings : _list,
          ),
          if (_problem!.code == 'no_permission')
            YfQuietButton(label: 'I allowed it', icon: Ph.check, onTap: _list),
        ] else if (_asked)
          const Center(child: CircularProgressIndicator())
        else ...[
          Text(
            'The phone asks next whether yfme may see your photos. Choose all of them.',
            style: YfType.body.copyWith(color: p.ink),
          ),
          YfPrimaryButton(label: 'Choose albums', icon: Ph.images, onTap: _list),
        ],
      ],
    );
  }
}
