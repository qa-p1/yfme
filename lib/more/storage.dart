import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/amounts.dart';
import '../ui/button_row.dart';
import '../ui/say.dart';
import '../ui/slider_row.dart';
import '../ui/space_bar.dart';
import '../ui/wide_page.dart';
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
    return SidesPage(
      title: 'Space',
      first: [_Used(answer: a, here: here)],
      second: [
        YfSection('Keep on this $here'),
        _KeepHere(me: me, all: whole(a['all']), free: whole(a['disk_free'])),
        YfCard.rows([
          if (could == 0)
            const YfRow(
              icon: Ph.broom,
              title: 'Nothing to free',
              detail: 'All that is here is the only sure copy, or small',
            )
          else
            ButtonRow(
              icon: Ph.broom,
              title: 'Free ${sizeText(could)}',
              detail: 'They stay on your other devices',
              button: YfQuietButton(
                label: 'Free up',
                expand: false,
                onTap: () => _free(context, ref),
              ),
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
      ],
      last: [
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
    final used = whole(answer['used']);
    final parts = spaceParts(answer, p);
    final says = partsText([for (final (_, n, _) in parts) n]);
    final all = whole(answer['all']);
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
          SpaceBar(storage: answer),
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

  /// Close together where a photo or a film makes the difference, far apart above.
  static const _sizes = [10, 25, 50, 100, 250, 500, 1024, 2048, 5120, 10240, 20480];
  static int _step(int bytes) {
    final n = _sizes.indexWhere((s) => s * _mb >= bytes);
    return n < 0 ? _sizes.length - 1 : n;
  }

  /// While the slider is being moved.
  double? _upTo;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final me = widget.me;
    final keep = me.keep.copyWith(upTo: _upTo == null ? null : _sizes[_upTo!.round()] * _mb);
    final (bold, below) = keepText(keep);
    final needs = widget.all - me.bytes;
    final room = keep.mode == KeepMode.all && widget.all > 0 && needs > widget.free;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        YfSegmented(
          values: KeepMode.values,
          labels: const ['By size', 'Recent', 'All'],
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
            child: SliderRow(
              label: 'Up to',
              value: _upTo ?? _step(keep.upTo).toDouble(),
              max: _sizes.length - 1,
              steps: _sizes.length,
              say: (v) => sizeText(
                _upTo == null && v == _step(keep.upTo) ? keep.upTo : _sizes[v.round()] * _mb,
              ),
              onChanged: (v) => setState(() => _upTo = v),
              onChangeEnd: (v) async {
                await ref.run(SetKeep(me.id, me.keep.copyWith(upTo: _sizes[v.round()] * _mb)));
                if (mounted) setState(() => _upTo = null);
              },
            ),
          ),
      ],
    );
  }
}
