import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/unlock.dart';
import '../ui/kind.dart';
import '../ui/long_page.dart';
import '../ui/say.dart';
import 'settings_sheets.dart';
import 'unlock_view.dart';

/// What only its person may see. Nothing of it shows before it is opened, and it locks when it is left.
class HiddenPage extends ConsumerStatefulWidget {
  const HiddenPage({super.key});

  @override
  ConsumerState<HiddenPage> createState() => _HiddenPageState();
}

class _HiddenPageState extends ConsumerState<HiddenPage> {
  late final Locker _locker = ref.read(lockerProvider.notifier);
  late final Secrets _secrets = ref.read(secretsProvider.notifier);
  late final AppLifecycleListener _life;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    // It may still be open from hiding something. Whoever comes here is asked anyway.
    _locker.close().ignore();
    _life = AppLifecycleListener(onHide: _lock);
  }

  @override
  void dispose() {
    _life.dispose();
    if (_open) {
      _locker.close().ignore();
      // Not while the page is being taken down.
      Future.microtask(() => _secrets.remove(this)).ignore();
    }
    super.dispose();
  }

  void _opened() {
    _secrets.add(this);
    setState(() => _open = true);
  }

  void _lock() {
    if (!_open || _locker.asking) return;
    _locker.close().ignore();
    _secrets.remove(this);
    // A hidden thing that is open lies above this page.
    final here = ModalRoute.of(context);
    if (here != null && !here.isCurrent) {
      Navigator.of(context).popUntil((r) => r == here);
    }
    setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final pin = ref.now((s) => s.lock.pin);
    if (!pin) return const _NoPin();
    if (_open) return _Things(onLock: _lock);
    return Scaffold(
      body: SafeArea(
        child: UnlockView(
          top: const YfTopBar(title: 'Hidden'),
          text: 'Hidden things don’t show in the chat, in search or in widgets.',
          onOpen: _opened,
          cards: const [LockCard()],
        ),
      ),
    );
  }
}

/// Lock all of yfme, and blur it among the open apps.
class LockCard extends ConsumerWidget {
  const LockCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.now((s) => s.on('lock'));
    final after = lockAfterText(ref.now((s) => s.settings['lock_after']));
    return YfCard.rows([
      YfSwitchRow(
        icon: Ph.lockKey,
        title: 'Lock all of yfme too',
        detail: '${after[0].toUpperCase()}${after.substring(1)}',
        value: lock,
        onChanged: (v) => ref.run(Setting('lock', v)),
      ),
      if (ref.now((s) => !s.me.computer))
        YfSwitchRow(
          icon: Ph.eyeSlash,
          title: 'Blur it in the app switcher',
          value: ref.now((s) => s.on('blur')),
          onChanged: (v) => ref.run(Setting('blur', v)),
        ),
    ], gap: 6);
  }
}

/// Without a PIN there is nothing to lock with.
class _NoPin extends StatelessWidget {
  const _NoPin();

  @override
  Widget build(BuildContext context) => YfPage(
    title: 'Hidden',
    bottom: YfPrimaryButton(
      label: 'Choose a PIN',
      icon: Ph.password,
      onTap: () => askNewPin(context),
    ),
    children: const [
      Padding(
        padding: EdgeInsets.symmetric(vertical: 72),
        child: YfEmpty(
          icon: Ph.eyeSlash,
          title: 'A place only you can open',
          detail:
              'Hidden things don’t show in the chat, in search or in widgets, and are sealed on every device. '
              'Choose a PIN first. Your fingerprint or face can open it after that.',
        ),
      ),
    ],
  );
}

class _Things extends ConsumerWidget {
  const _Things({required this.onLock});
  final VoidCallback onLock;

  static const _q = Query(hidden: true);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(pageProvider(_q));
    final all = page.things;
    return LongPage(
      title: 'Hidden',
      actions: [YfIconButton(icon: Ph.lockKey, label: 'Lock', onTap: onLock)],
      onMore: () => ref.read(pageProvider(_q).notifier).more(),
      head: [
        if (all.isNotEmpty)
          Text(
            'Only here, and sealed on every device. It locks when you leave.',
            style: YfType.body.copyWith(color: context.yf.inkSoft),
          ),
      ],
      slivers: [
        if (page.problem != null && all.isEmpty)
          SliverToBoxAdapter(
            child: ListNote(
              icon: Ph.warning,
              title: 'It could not be read',
              detail: page.problem!.text,
              action: 'Try again',
              onAction: () => ref.read(pageProvider(_q).notifier).again(),
            ),
          )
        else if (page.isEmpty)
          const SliverToBoxAdapter(
            child: ListNote(
              icon: Ph.eyeSlash,
              title: 'Nothing is hidden',
              detail: 'Hold a thing in the chat and choose “Hide”, or hide what you drop next.',
            ),
          )
        else if (!page.ready)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(YfSpace.xxl),
              child: Center(child: CircularProgressIndicator()),
            ),
          )
        else
          RowsCard(count: all.length, row: (_, i) => _HiddenRow(all[i])),
      ],
      foot: const [LockCard(), _ChangePin()],
    );
  }
}

class _ChangePin extends StatelessWidget {
  const _ChangePin();

  @override
  Widget build(BuildContext context) => YfQuietButton(
    label: 'Change my PIN',
    icon: Ph.password,
    onPage: true,
    onTap: () async {
      if (await askNewPin(context) && context.mounted) showYfToast(context, 'Your PIN is changed');
    },
  );
}

class _HiddenRow extends ConsumerWidget {
  const _HiddenRow(this.t);
  final Thing t;

  @override
  Widget build(BuildContext context, WidgetRef ref) => YfRow(
    icon: iconOfKind(t.kind),
    title: t.name.isEmpty ? 'Without a name' : t.name,
    detail: [
      sayDate(t.at),
      if (t.size > 0) sayBytes(t.size),
      if (!t.isHere && t.size > 0) 'not here',
    ].join(', '),
    trailing: YfIconButton(
      icon: Ph.dotsThree,
      label: 'What to do with ${t.name}',
      onTap: () => _ask(context, ref),
    ),
    onTap: () => context.push('/thing/${t.id}'),
  );

  Future<void> _ask(BuildContext context, WidgetRef ref) => showYfSheet<void>(
    context,
    builder: (sheet) {
      void go(Command c, String say) {
        Navigator.of(sheet).pop();
        ref.run(c).then((done) {
          if (done != null && context.mounted) showYfToast(context, say);
        }).ignore();
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.cards,
        children: [
          Text(
            t.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: YfType.heading.copyWith(color: sheet.yf.ink),
          ),
          YfQuietButton(
            label: 'Show it in the chat again',
            icon: Ph.eye,
            onTap: () => go(Show([t.id]), 'It is in the chat again'),
          ),
          YfQuietButton(
            label: 'Remove',
            icon: Ph.trash,
            danger: true,
            onTap: () => go(Remove([t.id]), 'Removed. It stays for 30 days.'),
          ),
        ],
      );
    },
  );
}
