import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/save_again.dart';
import '../system/sound.dart';
import '../ui/thing_card.dart';
import 'picked.dart';

/// One thing of the chat, whatever its kind, with everything that can be done with it in place: play a voice note, tick a
/// line, stop a file on its way, try again what failed.
class ChatThing extends ConsumerWidget {
  const ChatThing(this.thing, {super.key, this.short = false, this.onOpen});

  final Thing thing;

  /// Lower pictures, for the wide layouts.
  final bool short;

  /// Opens it. Without it the page of the thing.
  final ValueChanged<Thing>? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = thing;
    final devices = ref.now((s) => CardDevices([...s.all]));
    final transfer = ref.now((s) => transferOf(s, t.id));
    final picked = ref.watch(pickedProvider);
    final voice = t.kind == 'voice' || t.kind == 'sound';
    final from = str(t.f['of']);

    void open() {
      if (picked.isNotEmpty) return ref.read(pickedProvider.notifier).turn(t.id);
      final own = onOpen;
      own == null ? context.push('/thing/${t.id}').ignore() : own(t);
    }

    final actions = CardActions(
      open: open,
      hold: () => context.push('/hold/${{...picked, t.id}.join(',')}').ignore(),
      tick: (field, on) => ref.run(SetField(t.id, field, on ? true : null)).ignore(),
      pause: (m, stop) => ref.run(PauseMove(id: m.id, paused: stop)).ignore(),
      play: voice && t.main != null ? () => playSound(ref, t) : null,
      copy: () => copyThing(context, ref, t.id).ignore(),
      again: transfer != null && transfer.state == TransferState.failed && !transfer.isSaving
          ? () => ref.run(RetryMove(transfer.id)).ignore()
          : t.saveState == 'failed'
          ? () => saveAgain(ref, t)
          : null,
    );
    Widget card({double played = 0, bool playing = false}) => ThingCard(
      t,
      devices: devices,
      on: actions,
      transfer: transfer,
      problem: _problem(context, transfer),
      origin: from.isEmpty ? '' : ref.watch(thingProvider(from)).value?.kind ?? '',
      wave: voice && t.main != null ? _bars(ref) : const [],
      played: played,
      playing: playing,
      short: short,
      selected: picked.isEmpty ? null : picked.contains(t.id),
    );
    if (!voice) return card();
    return ValueListenableBuilder(
      valueListenable: ref.watch(soundProvider).now,
      builder: (_, now, _) {
        final its = now.thing == t.id;
        final ms = t.main?.ms ?? 0;
        return card(
          played: its && now.length > Duration.zero
              ? now.part
              : (ms == 0 ? 0 : whole(t.f['played']) / ms),
          playing: its && now.playing,
        );
      },
    );
  }

  List<double> _bars(WidgetRef ref) {
    final wave = ref.watch(askProvider(Ask('wave', {'thing': thing.id, 'bars': 26}))).value;
    final bars = listOf(wave?['bars'], real);
    // Until it was read, and where it cannot be, a quiet line.
    return bars.isEmpty ? List.filled(26, .12) : bars;
  }

  CardProblem? _problem(BuildContext context, Transfer? transfer) {
    final code = thing.saveState == 'failed'
        ? thing.saveCode
        : transfer?.state == TransferState.failed
        ? transfer!.why ?? 'unknown'
        : '';
    if (code.isEmpty && thing.saveState != 'failed') return null;
    final f = AppFailure(code);
    final to = f.fixRoute;
    return CardProblem(
      f.text,
      fix: f.fix,
      onFix: to == null ? null : () => context.push(to).ignore(),
    );
  }
}

/// What moves of a thing, to this device or from it. What two others send each other shows on Transfers.
Transfer? transferOf(CoreState s, String thing) {
  bool mine(String? id) => id == null || id == s.me.id;
  final all = s.transfers.where(
    (t) => t.thing == thing && t.state != TransferState.done && (mine(t.to) || mine(t.from)),
  );
  // What comes here matters more than what goes out.
  return all.where((t) => mine(t.to)).firstOrNull ?? all.firstOrNull;
}

extension on Transfer {
  /// Not a file between devices but a link being saved.
  bool get isSaving => id.startsWith('save/');
}

/// Plays a voice note or a song where it was stopped, or stops it and remembers the place.
void playSound(WidgetRef ref, Thing t) {
  final player = ref.read(soundProvider);
  final main = t.main!;
  final now = player.now.value;
  if (now.thing == t.id && now.playing) {
    player.pause().ignore();
    ref.run(SetField(t.id, 'played', now.at.inMilliseconds)).ignore();
    return;
  }
  final at = Duration(milliseconds: whole(t.f['played']));
  final near = at.inMilliseconds >= (main.ms ?? 0) - 500;
  player
      .toggle(
        t.id,
        ref.read(coreProvider).file(main.root, main.name),
        from: near ? Duration.zero : at,
      )
      .ignore();
}

/// Tries once more to save what is behind a link.
void saveAgain(WidgetRef ref, Thing t) {
  final url = t.link?.url ?? '';
  if (url.isNotEmpty) ref.read(saveAgainProvider)(t.id, url).ignore();
}
