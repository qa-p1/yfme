import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/amounts.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import '../ui/wide_page.dart';

/// What is on its way, how fast, and what stopped.
class TransfersPage extends ConsumerWidget {
  const TransfersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.now((s) => s);
    final going = [
      for (final t in s.transfers)
        if (t.state != TransferState.done) t,
    ];
    final done = [
      for (final t in s.transfers)
        if (t.state == TransferState.done) t,
    ];
    final can = going.any(
      (t) => t.state == TransferState.moving || t.state == TransferState.waiting,
    );
    final low = whole(s.settings['low_battery']);
    return SidesPage(
      title: 'Moving now',
      actions: [
        if (s.paused || can)
          YfIconButton(
            icon: s.paused ? Ph.play : Ph.pause,
            label: s.paused ? 'Go on with all' : 'Pause all',
            onTap: () => ref.run(PauseMove(paused: !s.paused)),
          ),
      ],
      first: [
        _Speed(state: s, going: going),
        for (final t in going) _Going(key: ValueKey(t.id), t: t),
      ],
      second: [
        if (done.isNotEmpty) ...[
          const YfSection('Done today'),
          YfCard.rows([for (final t in done) _Done(t: t)]),
        ],
        YfCard.rows([
          YfSwitchRow(
            icon: Ph.wifiHigh,
            title: 'Big things on Wi-Fi only',
            detail: 'Over ${sizeText(whole(s.settings['big_from']))}',
            value: s.on('big_on_wifi'),
            onChanged: (v) => ref.run(Setting('big_on_wifi', v)),
          ),
          YfSwitchRow(
            icon: Ph.batteryCharging,
            title: 'Pause when battery is low',
            detail: 'Under $low%',
            value: s.on('pause_low_battery'),
            onChanged: (v) => ref.run(Setting('pause_low_battery', v)),
          ),
        ], gap: 6),
        Text(
          'Lost Wi-Fi or closed the app? It carries on from where it stopped.',
          style: YfType.caption.copyWith(color: context.yf.inkSoft),
        ),
      ],
    );
  }
}

/// How fast it is here, and which way it goes.
class _Speed extends StatelessWidget {
  const _Speed({required this.state, required this.going});
  final CoreState state;
  final List<Transfer> going;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final moving = [
      for (final t in going)
        if (t.state == TransferState.moving) t,
    ];
    // What two other devices do between them is not this one's speed.
    final me = state.me.id;
    bool here(Transfer t) => t.to == null || t.from == null || t.to == me || t.from == me;
    final own = moving.where(here).toList();
    final speed = own.fold(0, (n, t) => n + t.speed);
    final size = own.fold(0, (n, t) => n + t.size);
    final ways = {for (final t in own) t.way};
    final (title, text) = state.paused
        ? ('Paused', 'Nothing moves until you go on')
        : speed > 0
        ? (
            '${sizeText(speed)}/s',
            ways.contains(LinkWay.relay)
                ? 'Through a sealed relay, which is slower'
                : ways.contains(LinkWay.direct)
                ? 'Straight to the other device, over the internet'
                : 'Straight over Wi-Fi, not through the internet',
          )
        : own.isNotEmpty
        ? ('Starting', 'It moves in a moment')
        : moving.isNotEmpty
        ? ('Quiet here', 'Two of your other devices are busy')
        : going.isEmpty
        ? ('All quiet', 'Everything is where it belongs')
        : ('Waiting', 'It goes on by itself');
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.xl),
      progress: size == 0 || state.paused ? null : own.fold(0, (n, t) => n + t.done) / size,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: YfSpace.blocks,
        children: [
          Text(title, style: YfType.display.copyWith(color: p.ink)),
          Text(text, style: YfType.body.copyWith(color: p.inkSoft)),
        ],
      ),
    );
  }
}

/// A link being saved, not a file between two devices.
bool _isSave(Transfer t) => t.saves;

/// The icon of the thing behind a transfer.
IconData _icon(WidgetRef ref, Transfer t) {
  final thing = ref.watch(thingProvider(t.thing)).value;
  if (thing == null) return t.files > 1 ? Ph.folder : Ph.file;
  final host = thing.link?.host ?? '';
  if (thing.kind == 'reel' && host.isNotEmpty) return iconOfHost(host);
  return iconOfKind(thing.kind);
}

/// A line with its button at the end, or below it where the button would push the words out.
class _WithButton extends StatelessWidget {
  const _WithButton({required this.button, required this.children});
  final Widget button;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = box.maxWidth * 100 / MediaQuery.textScalerOf(context).scale(100);
      if (button is! YfQuietButton || room >= 270) {
        return Row(spacing: YfSpace.m, children: [...children, button]);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.s,
        children: [
          Row(spacing: YfSpace.m, children: children),
          Align(alignment: AlignmentDirectional.centerEnd, child: button),
        ],
      );
    },
  );
}

class _Going extends ConsumerWidget {
  const _Going({super.key, required this.t});
  final Transfer t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final moving = t.state == TransferState.moving;
    final paused = t.state == TransferState.paused;
    final part = moving || paused ? t.part : null;
    final failed = t.state == TransferState.failed;
    final name = t.title.isEmpty ? 'Something hidden' : t.title;
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.blocks),
      progress: part,
      active: moving,
      child: _WithButton(
        button: _button(context, ref),
        children: [
          YfBadge(_icon(ref, t), size: 44, color: part == null ? null : p.surface),
          Expanded(
            child: YfPress(
              onTap: () => context.push('/thing/${t.thing}'),
              radius: YfRadii.badge,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: YfSize.minTap),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 2,
                  children: [
                    Text(
                      failed && _isSave(t) ? '$name didn’t save' : name,
                      style: YfType.strong.copyWith(color: p.ink),
                    ),
                    Text(_text(ref), style: YfType.caption.copyWith(color: p.inkSoft)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _button(BuildContext context, WidgetRef ref) {
    Widget say(String label, IconData icon, VoidCallback onTap) =>
        YfQuietButton(label: label, icon: icon, expand: false, onTap: onTap);
    // A site gives all of it or nothing: there is nothing to pause.
    if (_isSave(t) && t.state != TransferState.failed) return const SizedBox.shrink();
    return switch (t.state) {
      TransferState.failed when t.why == 'needs_sign_in' => say(
        'Sign in',
        Ph.key,
        () => context.push('/sites'),
      ),
      TransferState.failed when t.why == 'disk_full' => say(
        'Free space',
        Ph.broom,
        () => context.push('/storage'),
      ),
      TransferState.failed => say('Try again', Ph.arrowClockwise, () => ref.run(RetryMove(t.id))),
      TransferState.waiting when t.why == 'wifi' || t.why == 'relay' || t.why == 'battery' => say(
        t.why == 'relay' ? 'Send it anyway' : 'Now',
        Ph.play,
        () => ref.run(SendAnyway(t.id)),
      ),
      TransferState.paused => YfIconButton(
        icon: Ph.play,
        label: 'Go on',
        onTap: () => ref.run(PauseMove(id: t.id, paused: false)),
      ),
      _ => YfIconButton(
        icon: Ph.pause,
        label: 'Pause',
        onTap: () => ref.run(PauseMove(id: t.id)),
      ),
    };
  }

  String _text(WidgetRef ref) {
    String name(String? id) => ref.now((s) => id == null || id == s.me.id ? '' : s.nameOf(id));
    final (to, from) = (name(t.to), name(t.from));
    if (_isSave(t) && t.state == TransferState.moving) {
      return t.size > 0 ? '${sayPart(t.part)} of ${sizeText(t.size)}' : 'Saving it';
    }
    final size = sizeText(t.size);
    final where = to.isNotEmpty
        ? '$size to $to'
        : from.isNotEmpty
        ? '$size from $from'
        : size;
    final other = to.isNotEmpty ? to : from;
    switch (t.state) {
      case TransferState.moving:
        final left = t.left;
        return left == null ? where : '$where, ${sayLeft(left)} left';
      case TransferState.paused:
        return '$where, paused at ${(t.part * 100).round().clamp(0, 99)}%';
      case TransferState.waiting:
        return switch (t.why) {
          'wifi' => 'Waiting for Wi-Fi',
          'battery' => 'Waiting for the charger',
          'held' => 'Paused on ${other.isEmpty ? 'the other device' : other}',
          'relay' => 'Waiting for a direct way. The public relay is slow for this.',
          'asleep' =>
            other.isEmpty ? 'Waiting for a device that has it' : 'Waiting for $other to wake',
          _ => 'Waiting for its turn',
        };
      case TransferState.failed:
        return switch (t.why) {
          'needs_sign_in' => 'This one needs you to sign in. The link is safe.',
          final why? => (_isSave(t) ? AppFailure.saving(why) : AppFailure(why)).text,
          _ => const AppFailure('unknown').text,
        };
      case TransferState.done:
        return size;
    }
  }
}

class _Done extends ConsumerWidget {
  const _Done({required this.t});
  final Transfer t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(thingProvider(t.thing)).value?.devices ?? 1;
    final from = ref.now((s) => t.from == null || t.from == s.me.id ? '' : s.nameOf(t.from));
    final to = ref.now((s) => t.to == null || t.to == s.me.id ? '' : s.nameOf(t.to));
    final devices = on > 1 ? ', on $on devices' : '';
    return YfRow(
      icon: Ph.checkCircle,
      title: t.title.isEmpty ? 'Something hidden' : t.title,
      detail: _isSave(t)
          ? 'Saved, ${sizeText(t.size)}'
          : from.isNotEmpty
          ? 'From $from$devices'
          : to.isNotEmpty
          ? 'To $to$devices'
          : '${sizeText(t.size)}$devices',
      trailing: const SizedBox.shrink(),
      onTap: () => context.push('/thing/${t.thing}'),
    );
  }
}
