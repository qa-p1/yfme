import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' show basename;
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/camera_roll.dart';
import '../system/links.dart';
import '../system/nearby.dart';
import '../system/notify.dart';
import '../system/phone_extras.dart';
import '../system/share_in.dart';
import '../system/unlock.dart';
import '../system/windows.dart';

/// Everything that comes into yfme from outside its pages: links, the icon's actions, and what the phone's own parts tell.
class WaysIn extends ConsumerStatefulWidget {
  const WaysIn({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<WaysIn> createState() => _WaysInState();
}

class _WaysInState extends ConsumerState<WaysIn> {
  final _subs = <StreamSubscription<Object?>>[];
  AppLifecycleListener? _front;
  late final CoreApi _core = ref.read(coreProvider);

  @override
  void initState() {
    super.initState();
    if (ref.read(smallWindowProvider) != null) return;
    final phone = ref.read(phoneExtrasProvider);
    if (phone.can) {
      _subs.add(
        followPhone(
          phone,
          _core,
          open: _open,
          next: () => ref.read(pasteOrderProvider.notifier).next(),
        ),
      );
    }
    ref.read(notifyProvider)?.onOpen = (thing) => _open('/thing/$thing');
    final links = ref.read(linksInProvider);
    if (links != null) {
      // After the first page is there, which a sheet needs below it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _subs
          ..add(links.links.listen((l) => _link(l).ignore()))
          ..add(links.actions.listen(_open));
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _blur(_core.now.on('blur'));
      _shared();
      // Phones only: finding other devices, and new photos of the albums that were chosen.
      ref.read(nearbyProvider)?.start();
      ref.read(cameraRollProvider)?.start();
    });
    _subs.add(_core.events.listen(_on));
    _subs.add(_core.states.map((s) => s.on('blur')).distinct().skip(1).listen(_blur));
  }

  /// What other apps share, and the files yfme was started with, open the page that asks where they should go.
  void _shared() {
    final share = ref.read(shareInProvider);
    void show([Shared? _]) {
      if (mounted && share.now.value != null && _core.now.setUp) _open('/share');
    }

    _subs
      ..add(share.came.listen(show))
      // Shared before yfme was set up: it waits until it is.
      ..add(_core.states.map((s) => s.setUp).distinct().skip(1).listen((on) => on ? show() : null));
    _front = AppLifecycleListener(onResume: () => share.look().ignore());
    show();
    _take(ref.read(givenProvider));
  }

  void _take(List<String> paths) {
    if (paths.isEmpty) return;
    ref
        .read(shareInProvider)
        .offer(
          Shared([
            for (final p in paths)
              SharedItem(path: p, name: basename(p), folder: FileSystemEntity.isDirectorySync(p)),
          ]),
        );
  }

  /// A second start handed over what it was given.
  void _on(CoreEvent e) {
    switch (e) {
      case OpenLink(:final link):
        if (Uri.tryParse(link) case final to?) _link(to).ignore();
      case OpenFiles(:final paths):
        _take(paths);
      default:
        break;
    }
  }

  @override
  void dispose() {
    _front?.dispose();
    for (final s in _subs) {
      s.cancel().ignore();
    }
    super.dispose();
  }

  void _blur(bool on) {
    final secrets = ref.read(secretsProvider.notifier);
    on ? secrets.add('blur') : secrets.remove('blur');
  }

  void _open(String address) {
    ref.read(deskWindowsProvider)?.showMain();
    final to = Uri.parse(address).path;
    // The chat stays below, so that Back leads there and not out of yfme.
    to == '/chat' ? widget.router.go(address) : widget.router.push(address).ignore();
  }

  Future<void> _link(Uri link) async {
    final way = WayIn.of(link);
    final page = widget.router.routerDelegate.navigatorKey.currentContext;
    if (way == null || page == null || !page.mounted) return;
    ref.read(deskWindowsProvider)?.showMain();
    switch (way) {
      case PageWay(:final address):
        if (_core.now.setUp) _open(address);
      case PairWay(:final link, :final name):
        // Whoever makes such a link would get everything dropped here from then on.
        final sure = await showYfSheet<bool>(
          page,
          builder: (_) => LinkSheet(
            icon: Ph.devices,
            title: name.isEmpty ? 'Join this chat?' : 'Join the chat on “$name”?',
            text: 'Only go on if that is your own device. It will see everything you keep in yfme from now on.',
            yes: 'It is mine, join',
          ),
        );
        if (sure != true || !mounted) return;
        if (await ref.run(Join(link)) == null || !mounted) return;
        showYfToast(context, 'Your devices are one chat now');
      case GiftWay(:final link):
        final sure = await showYfSheet<bool>(
          page,
          builder: (_) => const LinkSheet(
            icon: Ph.gift,
            title: 'Keep what a friend gives you?',
            text: 'It comes straight from their yfme into your chat. They see nothing of yours.',
            yes: 'Keep it',
          ),
        );
        if (sure != true || !mounted) return;
        final got = await ref.run(TakeGift(link));
        final id = str(got?['value']);
        if (got == null || !mounted) return;
        showYfToast(context, 'It is in your chat');
        if (id.isNotEmpty) _open('/thing/$id');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A link wants something that needs a yes.
class LinkSheet extends StatelessWidget {
  const LinkSheet({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    required this.yes,
  });

  final IconData icon;
  final String title;
  final String text;
  final String yes;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Align(alignment: AlignmentDirectional.centerStart, child: YfBadge(icon)),
        Text(title, style: YfType.heading.copyWith(color: p.ink)),
        Text(text, style: YfType.body.copyWith(color: p.inkSoft)),
        YfPrimaryButton(label: yes, onTap: () => Navigator.of(context).pop(true)),
        YfQuietButton(label: 'Not now', onTap: () => Navigator.of(context).pop(false)),
      ],
    );
  }
}
