import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import '../core/live.dart';
import '../system/outside.dart';
import '../ui/amounts.dart';
import '../ui/button_row.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import 'backup.dart';
import 'backup_sheets.dart';
import 'long_work.dart';
import 'phone_copy.dart';

/// Brings a chat back from a disk, with the password or the recovery words.
class RestorePage extends ConsumerStatefulWidget {
  const RestorePage({super.key});

  @override
  ConsumerState<RestorePage> createState() => _RestorePageState();
}

class _RestorePageState extends ConsumerState<RestorePage> {
  static final _work = longWorkProvider('restoring');
  final _password = TextEditingController();
  final _words = TextEditingController();
  String? _folder;
  bool _byWords = false;
  bool _busy = false;
  String? _problem;

  /// The folder is this phone's own, where its copy lies.
  bool _here = false;

  /// From now on yfme saves into it, as an iPhone does it: the files are in yfme as well.
  bool _stays = false;

  /// This phone has a chat from before, and yfme may not read it yet.
  bool _hidden = false;

  /// Whether this is the device that wrote it, where only the person knows. A phone mostly is.
  late bool _same = !ref.read(coreProvider).now.me.computer;

  /// The name of the folder it lies in, where an iPhone wants the person to point at it.
  String? _knew;

  /// What the backup holds, once it opened.
  Map<String, Object?>? _holds;

  /// The words that are no recovery words, by their place.
  List<int> _bad = const [];

  @override
  void initState() {
    super.initState();
    _lookHere().ignore();
  }

  /// Looks for the newest chat of an earlier yfme on this phone, so that nobody has to look for a folder.
  Future<void> _lookHere() async {
    final outside = ref.read(outsideProvider);
    final found = await outside.found();
    final knew = await outside.remembered();
    if (!mounted) return;
    if (knew != null) setState(() => (_hidden = true, _knew = knew));
    if (found.isEmpty) return;
    final core = ref.read(coreProvider);
    var hidden = false;
    (int, String)? best;
    for (final f in found) {
      try {
        final a = await core.ask(Ask('copy_look', {'folder': f}));
        if (yes(a['hidden'])) hidden = true;
        final at = whole(a['at']);
        if (at > 0 && !yes(a['mine']) && at > (best?.$1 ?? 0)) best = (at, f);
      } on Object catch (e) {
        // One that is damaged does not hide the others.
        Log.error('restore: a copy cannot be looked at', e);
      }
    }
    if (!mounted || _folder != null) return;
    if (best == null) return setState(() => _hidden = hidden);
    setState(
      () => (_folder = best!.$2, _here = !outside.picks, _stays = outside.picks, _hidden = false),
    );
    await _openWithout();
  }

  Future<void> _allow() async {
    final at = await askOutside(
      context,
      ref,
      why: ref.read(outsideProvider).picks
          ? 'yfme was installed again, so the iPhone asks once more. Your chat is in the folder “$_knew”. Go there if it is not '
                'open already, and tap Open.'
          : 'yfme reads your chat from the folder Documents.',
    );
    if (at == null || !mounted) return;
    await _lookHere();
    if (mounted && _folder == null) {
      showYfToast(context, 'There is no whole chat in “${outsideName(at.folder)}”.');
    }
  }

  /// A copy of a phone has no password. False when this one has.
  Future<bool> _openWithout() async {
    setState(() => _busy = true);
    try {
      final a = await ref.read(coreProvider).ask(Ask('restore_look', {'folder': _folder}));
      if (mounted) setState(() => _holds = a);
      return true;
    } on Object catch (e) {
      final code = failureOf(e).code;
      if (mounted && code != 'wrong_password') setState(() => _problem = _says(failureOf(e)));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// What lies in this phone's own folder was written by this phone.
  bool get _asks => _holds?['same'] == 'ask' && !_here;

  static String _says(AppFailure f) => switch (f.code) {
    'not_found' => 'There is no yfme backup in this folder. Pick the one that holds “yfme-backup”.',
    _ => f.text,
  };

  @override
  void dispose() {
    _password.dispose();
    _words.dispose();
    super.dispose();
  }

  String? get _p => _byWords ? null : _password.text;
  String? get _w => _byWords ? _words.text.trim().toLowerCase() : null;

  Future<void> _pick() async {
    final outside = ref.read(outsideProvider);
    final to = await pickFolder(context, ref, 'yfme reads your backup from the folder you pick.');
    if (to == null || !mounted) return;
    final own = await outside.found();
    // On an iPhone the chat is saved from then on where it came from. A disk that is unplugged later is no place for that.
    final copy = object((await ref.read(coreProvider).ask(const Ask('backup')))['copy']);
    final stays = outside.picks && !yes(copy['on']) && await outside.adopt(to);
    if (!mounted) return;
    setState(
      () => (
        _folder = to,
        _here = !outside.picks && own.contains(to),
        _stays = stays,
        _holds = null,
        _problem = null,
      ),
    );
    await _openWithout();
  }

  /// Names a wrong word while it is written, but not the one that is still being typed.
  Future<void> _check(String text) async {
    final finished = RegExp(r'^.*\s', dotAll: true).firstMatch(text)?.group(0) ?? '';
    final all = _list(text).length >= 12 ? text : finished;
    final a = await ref.read(coreProvider).ask(Ask('check_words', {'words': all}));
    if (!mounted || _words.text != text) return;
    setState(() {
      _bad = listOf(a['bad'], whole);
      _problem = null;
    });
  }

  static List<String> _list(String text) =>
      text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  Future<void> _open() async {
    setState(() => (_busy = true, _problem = null));
    final core = ref.read(coreProvider);
    try {
      if (_byWords) {
        final a = await core.ask(Ask('check_words', {'words': _w}));
        _bad = listOf(a['bad'], whole);
        final n = _list(_w!).length;
        if (_bad.isNotEmpty) return;
        if (n != 12) {
          _problem = 'There are 12 words. You wrote ${n == 0 ? 'none' : n}.';
          return;
        }
        if (!yes(a['ok'])) {
          _problem = 'Each word is right, but not all of them together. Compare their order with your paper.';
          return;
        }
      }
      _holds = await core.ask(
        Ask('restore_look', {'folder': _folder, 'password': ?_p, 'words': ?_w}),
      );
    } on Object catch (e) {
      final f = failureOf(e);
      _problem = switch (f.code) {
        'wrong_password' => _byWords ? 'These are the words of another backup.' : f.text,
        _ => _says(f),
      };
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final work = ref.watch(_work);
    final folder = _folder;
    return YfPage(
      title: 'Bring a backup back',
      children: [
        if (work.busy)
          _Working(work: work, onStop: ref.read(_work.notifier).stop)
        else if (work.result != null)
          _Back(result: work.result!)
        else ...[
          if (work.stopped || work.problem != null)
            YfCard(
              child: YfRow(
                icon: Ph.warning,
                title: work.stopped ? 'You stopped it' : 'It did not come back',
                detail: work.stopped
                    ? 'What came until then is here. Start again to go on.'
                    : work.problem!.why == 'hidden things here'
                    ? 'Show the hidden things of this device in the chat first. One chat has one key.'
                    : work.problem!.text,
              ),
            ),
          if (_hidden && folder == null)
            YfCard(
              child: ButtonRow(
                icon: Ph.clockCounterClockwise,
                title: 'A chat from before is on this phone',
                detail: _knew == null
                    ? 'Android wants to know first whether yfme may read it'
                    : 'In the folder “$_knew”. The iPhone wants you to point at it once',
                button: YfQuietButton(label: 'Open', expand: false, onTap: _allow),
              ),
            ),
          YfCard(
            child: ButtonRow(
              icon: _here || _stays ? Ph.folderOpen : Ph.hardDrive,
              title: folder == null ? 'The folder with your backup' : '“${folderName(folder)}”',
              detail: folder == null
                  ? 'On this device, or on a disk'
                  : _here || _stays
                  ? 'On this phone, from before'
                  : 'The folder with your backup',
              button: YfQuietButton(
                label: folder == null ? 'Pick' : 'Change',
                expand: false,
                onTap: _pick,
              ),
            ),
          ),
          if (folder != null && _holds == null) _key(context),
          if (_holds != null)
            _Holds(
              holds: _holds!,
              more: ref.now((s) => s.setUp),
              me: ref.now((s) => s.me),
              same: _asks ? _same : null,
              onSame: (v) => setState(() => _same = v),
              onGo: () => ref
                  .read(_work.notifier)
                  .start(
                    RestoreBackup(
                      folder!,
                      password: _p,
                      words: _w,
                      here: _here,
                      stays: _stays,
                      same: _asks ? _same : null,
                    ),
                  ),
            ),
        ],
      ],
    );
  }

  Widget _key(BuildContext context) {
    final p = context.yf;
    final words = _list(_words.text);
    final wrong = [
      for (final i in _bad)
        if (i < words.length) 'Word ${i + 1}, “${words[i]}”, is not one of them.',
    ];
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.blocks,
        children: [
          YfSegmented(
            values: const [false, true],
            labels: const ['Password', 'Recovery words'],
            value: _byWords,
            onChanged: (v) => setState(() => (_byWords = v, _problem = null)),
          ),
          if (_byWords)
            TextField(
              controller: _words,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              enableSuggestions: false,
              autocorrect: false,
              style: YfType.body.copyWith(color: p.ink),
              onChanged: (t) => _check(t).ignore(),
              decoration: InputDecoration(
                labelText: 'All 12 words, with a space between them',
                errorText: wrong.isEmpty ? _problem : wrong.join('\n'),
                errorMaxLines: 6,
              ),
            )
          else
            SecretField(
              key: const ValueKey('password'),
              controller: _password,
              label: 'Password of the backup',
              error: _problem,
              autofocus: true,
              onSubmitted: _open,
            ),
          YfPrimaryButton(label: 'Open it', icon: Ph.lockKeyOpen, busy: _busy, onTap: _open),
        ],
      ),
    );
  }
}

/// What is on the disk, and the button that brings it back.
class _Holds extends StatelessWidget {
  const _Holds({
    required this.holds,
    required this.more,
    required this.me,
    required this.same,
    required this.onSame,
    required this.onGo,
  });
  final Map<String, Object?> holds;
  final Device me;

  /// Whether this is the device it is from. Null where nobody has to be asked.
  final bool? same;
  final ValueChanged<bool> onSame;

  /// There is a chat on this device already.
  final bool more;
  final VoidCallback onGo;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final bytes = whole(holds['bytes']);
    final free = wholeOr(holds['free']);
    final away = whole(holds['away']);
    final fits = free == null || free >= bytes;
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.blocks,
        children: [
          Text(
            '${sayCount(whole(holds['things']), 'thing')}, ${sizeText(bytes)}',
            style: YfType.heading.copyWith(color: p.ink),
          ),
          Text(
            [
              'Made on ${sayDate(moment(holds['at']))} by ${str(holds['device'])}.',
              if (away > 0)
                '${sayCount(away, 'file')} ${away == 1 ? 'was' : 'were'} only on other devices then and not in it.',
              if (more) 'What is on this device stays.',
            ].join(' '),
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
          if (same case final yes?) ...[
            Text('Is this “${str(holds['device'])}”?', style: YfType.strong.copyWith(color: p.ink)),
            YfSegmented(
              values: const [true, false],
              labels: const ['Yes, the same', 'No, another one'],
              value: yes,
              onChanged: onSame,
            ),
            Text(
              yes
                  ? 'It keeps its name, and your other devices know it. Also for a new ${thisIs(me)} in place of the old one.'
                  : 'Both are on the list then. Pair this one with your other devices after it.',
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
          ],
          if (!fits)
            Text(
              'Only ${sizeText(free)} are free here. Make room for ${sizeText(bytes)} first.',
              style: YfType.body.copyWith(color: p.warn),
            ),
          YfPrimaryButton(
            label: 'Bring it all back',
            icon: Ph.clockCounterClockwise,
            onTap: fits ? onGo : null,
          ),
        ],
      ),
    );
  }
}

class _Working extends StatelessWidget {
  const _Working({required this.work, required this.onStop});
  final LongWork work;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.xl),
      progress: work.part ?? 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.blocks,
        children: [
          Text(
            'Coming back, ${sayPart(work.part ?? 0)}',
            style: YfType.heading.copyWith(color: p.ink),
          ),
          Text(
            'Leave the disk connected. Each file is checked as it comes.',
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
          YfQuietButton(label: 'Stop', icon: Ph.stop, onTap: onStop),
        ],
      ),
    );
  }
}

class _Back extends ConsumerWidget {
  const _Back({required this.result});
  final Map<String, Object?> result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final bad = whole(result['damaged']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        YfCard(
          padding: const EdgeInsets.all(YfSpace.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.blocks,
            children: [
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: YfBadge(Ph.check, size: 64, filled: true),
              ),
              Text(
                '${sayCount(whole(result['things']), 'thing')} are back',
                style: YfType.heading.copyWith(color: p.ink),
              ),
              if (yes(result['same']))
                Text(
                  'This is the same device as before, with its name and your settings. Your other devices know it, and '
                  'nothing has to be paired again.',
                  style: YfType.body.copyWith(color: p.inkSoft),
                ),
              Text(
                bad == 0
                    ? 'Each file was checked.'
                    : '${sayCount(bad, 'file')} on the disk ${bad == 1 ? 'is' : 'are'} damaged. '
                          '${bad == 1 ? 'It comes' : 'They come'} from another device if one still has '
                          '${bad == 1 ? 'it' : 'them'}.',
                style: YfType.body.copyWith(color: bad == 0 ? p.inkSoft : p.warn),
              ),
              YfPrimaryButton(
                label: 'Open my chat',
                icon: Ph.chatCircle,
                onTap: () {
                  ref.read(_RestorePageState._work.notifier).clear();
                  context.go('/chat');
                },
              ),
            ],
          ),
        ),
        const OldDevices(),
      ],
    );
  }
}

/// After a restore: are the devices of before still yours? A lost one is taken off the list, so that it cannot come back.
class OldDevices extends ConsumerWidget {
  const OldDevices({super.key});

  /// Those nobody was asked about yet.
  static List<Device> of(WidgetRef ref) => ref.now((s) {
    final all = listOf(s.settings['old_devices'], str);
    return [
      for (final d in s.devices)
        if (all.contains(d.id)) d,
    ];
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = of(ref);
    if (devices.isEmpty) return const SizedBox.shrink();
    Future<void> answer(Device d, {required bool keep}) async {
      if (!keep && await ref.run(RemoveDevice(d.id)) == null) return;
      await ref.run(
        Setting('old_devices', [
          for (final x in devices)
            if (x.id != d.id) x.id,
        ]),
      );
    }

    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Text('Do you still have these?', style: YfType.strong.copyWith(color: context.yf.ink)),
          Text(
            'They belonged to the chat you brought back. Remove what is lost: it can read nothing new after that.',
            style: YfType.body.copyWith(color: context.yf.inkSoft),
          ),
          for (final d in devices) ...[
            YfRow(
              icon: iconOfDevice(d.kind, home: d.home),
              title: d.name,
            ),
            Row(
              spacing: YfSpace.s,
              children: [
                Expanded(
                  child: YfQuietButton(label: 'Keep', onTap: () => answer(d, keep: true)),
                ),
                Expanded(
                  child: YfQuietButton(
                    label: 'Remove',
                    danger: true,
                    onTap: () => answer(d, keep: false),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
