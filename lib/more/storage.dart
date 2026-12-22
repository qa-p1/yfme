import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/amounts.dart';
import '../ui/say.dart';
import 'space.dart';
import 'twice.dart';

/// What yfme uses here, what it keeps by itself, and what may go.
class StoragePage extends ConsumerWidget {
  const StoragePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final answer = ref.watch(askProvider(const Ask('storage')));
    final a = answer.value;
    final me = ref.now((s) => s.me);
    if (a == null) {
      return YfPage(
        title: 'Space',
        children: [
          if (answer.hasError)
            YfEmpty(
              icon: Ph.warning,
              title: 'It could not be counted',
              detail: failureOf(answer.error!).text,
              action: YfQuietButton(
                label: 'Try again',
                expand: false,
                onPage: true,
                onTap: () => ref.invalidate(askProvider(const Ask('storage'))),
              ),
            )
          else
            const Padding(
              padding: EdgeInsets.all(YfSpace.xxl),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      );
    }
    final here = thisIs(me);
    final could = whole(a['could_go']);
    final twice = whole(a['twice']);
    return YfPage(
      title: 'Space',
      children: [
        _Used(answer: a, here: here),
        YfSection('Keep on this $here'),
        _KeepHere(me: me, all: whole(a['all']), free: whole(a['disk_free'])),
        YfCard.rows([
          YfRow(
            icon: Ph.broom,
            title: could == 0 ? 'Nothing to free' : 'Free ${sizeText(could)}',
            detail: could == 0
                ? 'All that is here is the only sure copy, or small'
                : 'They stay on your other devices',
            trailing: could == 0
                ? null
                : YfQuietButton(label: 'Free up', expand: false, onTap: () => _free(context, ref)),
          ),
          if (twice > 0) TwiceRow(count: twice),
          YfRow(
            icon: Ph.gauge,
            title: 'Space it may use',
            detail: me.keep.limit == 0
                ? 'As much as there is, ${sizeText(whole(a['disk_free']))} free'
                : 'Up to ${sizeText(me.keep.limit)}',
            onTap: () => showSpace(context, me.id),
          ),
        ], gap: YfSpace.cards),
        Row(
          spacing: YfSpace.s,
          children: [
            Icon(Ph.shieldCheck, size: 18, color: p.accent),
            Expanded(
              child: Text(
                'yfme never removes the last copy of anything.',
                style: YfType.caption.copyWith(color: p.inkSoft),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _free(BuildContext context, WidgetRef ref) async {
    final got = await ref.run(const FreeUp());
    if (got == null || !context.mounted) return;
    // The things themselves did not change, so the count is not asked again by itself.
    ref.invalidate(askProvider(const Ask('storage')));
    final bytes = whole(got['bytes']);
    final kept = whole(got['kept']);
    showYfToast(
      context,
      bytes == 0
          ? 'Nothing went. No device that is awake is sure to have a copy.'
          : kept > 0
          ? '${sizeText(bytes)} freed. ${sayCount(kept, 'file')} stayed, no sure copy elsewhere.'
          : '${sizeText(bytes)} freed',
    );
  }
}

/// The large number, the bar, and the parts that add up to it.
class _Used extends StatelessWidget {
  const _Used({required this.answer, required this.here});
  final Map<String, Object?> answer;
  final String here;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final kinds = object(answer['kinds']);
    int of(List<String> names) => names.fold(0, (n, k) => n + whole(object(kinds[k])['bytes']));
    final used = whole(answer['used']);
    final films = of(['reel', 'video']);
    final photos = of(['photo', 'scan']);
    final files = of(['file', 'folder']);
    final parts = [
      ('Videos and reels', films, p.accent),
      ('Photos', photos, Color.lerp(p.accent, YfSwatch.apricot.color, .55)!),
      ('Files', files, YfSwatch.plum.color),
      // Voice, pages, words and the chat itself.
      ('The rest', max(0, used - films - photos - files), YfSwatch.apricot.color),
    ];
    final says = partsText([for (final (_, n, _) in parts) n]);
    final free = whole(answer['disk_free']);
    final all = whole(answer['all']);
    // The empty end of the bar is what is free, but never so long that the parts cannot be told apart.
    final rest = min(free, used ~/ 3);
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.blocks,
        children: [
          Text(sizeText(used), style: YfType.display.copyWith(color: p.ink)),
          Text(
            'used on this $here${all > used ? ', of ${sizeText(all)} in your chat' : ''}',
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: SizedBox(
                height: 22,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 3,
                  children: [
                    for (final (n, colour) in [
                      for (final (_, n, c) in parts) (n, c),
                      (rest, p.line),
                    ])
                      if (n > 0)
                        Expanded(
                          flex: max(20, n * 1000 ~/ max(1, used)),
                          child: ColoredBox(color: colour),
                        ),
                  ],
                ),
              ),
            ),
          ),
          for (final (i, (name, _, colour)) in parts.indexed)
            MergeSemantics(
              child: Row(
                spacing: YfSpace.cards,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
                  ),
                  Expanded(
                    child: Text(name, style: YfType.body.copyWith(color: p.ink)),
                  ),
                  Text(says[i], style: YfType.number.copyWith(color: p.ink)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Small things, recent ones, or all.
class _KeepHere extends ConsumerStatefulWidget {
  const _KeepHere({required this.me, required this.all, required this.free});
  final Device me;
  final int all;
  final int free;

  @override
  ConsumerState<_KeepHere> createState() => _KeepHereState();
}

class _KeepHereState extends ConsumerState<_KeepHere> {
  static const _mb = 1024 * 1024;

  /// While the slider is being moved.
  double? _upTo;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final me = widget.me;
    final keep = me.keep.copyWith(upTo: _upTo == null ? null : _upTo!.round() * _mb);
    final (bold, below) = keepText(keep);
    final needs = widget.all - me.bytes;
    final room = keep.mode == KeepMode.all && widget.all > 0 && needs > widget.free;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        YfSegmented(
          values: KeepMode.values,
          labels: const ['Small things', 'Recent', 'All'],
          value: keep.mode,
          onChanged: (m) => ref.run(SetKeep(me.id, me.keep.copyWith(mode: m))),
        ),
        YfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.m,
            children: [
              Text(bold, style: YfType.strong.copyWith(color: p.ink)),
              Text(
                room
                    ? 'Needs ${sizeText(widget.all)}, so it won’t fit on this ${thisIs(me)}.'
                    : below,
                style: YfType.body.copyWith(color: room ? p.warn : p.inkSoft),
              ),
            ],
          ),
        ),
        if (keep.mode == KeepMode.small)
          YfCard(
            child: YfSliderRow(
              label: 'Up to',
              value: keep.upTo / _mb,
              min: 10,
              max: 500,
              unit: ' MB',
              onChanged: (v) => setState(() => _upTo = v),
              onChangeEnd: (v) async {
                await ref.run(SetKeep(me.id, me.keep.copyWith(upTo: v.round() * _mb)));
                if (mounted) setState(() => _upTo = null);
              },
            ),
          ),
      ],
    );
  }
}
