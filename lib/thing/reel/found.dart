import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../core/live.dart';
import '../../system/open_file.dart';
import '../../ui/say.dart';
import '../shopping.dart';

/// What was found in a video, by what it is.
enum FoundKind { recipe, places, other }

/// The facts of a thing that a tab can show: a recipe, places, or anything else worth reading.
Map<FoundKind, List<Fact>> foundIn(Thing t) {
  final out = <FoundKind, List<Fact>>{};
  for (final f in t.facts) {
    final kind = switch (f.f) {
      'ingredient' || 'step' => FoundKind.recipe,
      'place' => FoundKind.places,
      _ => FoundKind.other,
    };
    (out[kind] ??= []).add(f);
  }
  return out;
}

String nameOfFound(FoundKind k) => switch (k) {
  FoundKind.recipe => 'Recipe',
  FoundKind.places => 'Places',
  FoundKind.other => 'Found',
};

/// One of the tabs: ingredients to tick off, steps and places to go to.
class FoundCard extends ConsumerWidget {
  const FoundCard(this.t, this.kind, this.facts, {super.key, required this.onSeek});
  final Thing t;
  final FoundKind kind;
  final List<Fact> facts;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final items = [
      for (final f in facts)
        if (f.f == 'ingredient') f.v,
    ];
    final fields = {for (final (field, line) in tickLines(items.join('\n'))) line: field};
    final steps = facts.where((f) => f.f == 'step').toList();
    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: YfSpace.xs),
            child: Text('Found in the video', style: YfType.caption.copyWith(color: p.inkSoft)),
          ),
          for (final i in items)
            _Ingredient(
              i,
              done: t.yes(fields[i.trim()] ?? ''),
              onTap: () {
                final field = fields[i.trim()];
                if (field != null) {
                  ref.run(SetField(t.id, field, t.yes(field) ? null : true)).ignore();
                }
              },
            ),
          for (final (n, s) in steps.indexed)
            _Line('${n + 1}.', s.v, at: s.ms, onTap: s.ms == null ? null : () => _go(s.ms!)),
          for (final f in facts)
            if (kind == FoundKind.places)
              _Line(
                '',
                f.v,
                icon: Ph.mapPin,
                at: f.ms,
                onTap: () => _map(context, ref, f.v).ignore(),
              )
            else if (kind == FoundKind.other)
              _Line(
                '',
                '${nameOfFact(f.f)}: ${f.v}',
                icon: Ph.tag,
                at: f.ms,
                onTap: f.ms == null ? null : () => _go(f.ms!),
              ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: YfSpace.s),
            YfQuietButton(
              label: 'Add to shopping',
              icon: Ph.plus,
              onTap: () => _shop(context, ref, items, fields).ignore(),
            ),
          ],
        ],
      ),
    );
  }

  void _go(int ms) => onSeek(Duration(milliseconds: ms));

  /// What is ticked is in the house already. With everything ticked, all of it is meant.
  Future<void> _shop(
    BuildContext context,
    WidgetRef ref,
    List<String> items,
    Map<String, String> fields,
  ) async {
    final open = items.where((i) => !t.yes(fields[i.trim()] ?? '')).toList();
    try {
      final done = await addToShopping(ref.read(coreProvider), open.isEmpty ? items : open);
      if (!context.mounted) return;
      showYfToast(
        context,
        done.came == 0 ? 'It is all on Shopping already' : 'Added ${done.came} to Shopping',
        action: 'Open',
        onAction: () => context.push('/thing/${done.list}').ignore(),
      );
    } on Object catch (e) {
      if (context.mounted) showFailure(context, e);
    }
  }

  Future<void> _map(BuildContext context, WidgetRef ref, String place) async {
    try {
      await ref
          .read(fileOpenerProvider)
          .link(Uri.https('www.openstreetmap.org', '/search', {'query': place}));
    } on Object catch (e) {
      if (context.mounted) showFailure(context, e);
    }
  }
}

/// What a fact is called.
String nameOfFact(String f) => switch (f) {
  'date' => 'Date',
  'total' => 'Total',
  'shop' => 'Shop',
  'warranty' => 'Warranty, months',
  'seat' => 'Seat',
  'code' => 'Code',
  'train' => 'Train',
  'product' => 'Product',
  _ => f.isEmpty ? 'Found' : f[0].toUpperCase() + f.substring(1),
};

class _Ingredient extends StatelessWidget {
  const _Ingredient(this.text, {required this.done, required this.onTap});
  final String text;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Semantics(
      checked: done,
      child: YfPress(
        onTap: onTap,
        radius: YfRadii.pill,
        haptic: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: YfSize.minTap),
          child: Row(
            spacing: YfSpace.cards,
            children: [
              Icon(
                done ? PhFill.checkCircle : Ph.circle,
                size: 22,
                color: done ? p.accent : p.inkSoft,
              ),
              Expanded(
                child: Text(text, style: YfType.body.copyWith(color: p.ink)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.sign, this.text, {this.icon, this.at, this.onTap});
  final String sign;
  final String text;
  final IconData? icon;
  final int? at;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfPress(
      onTap: onTap,
      radius: YfRadii.pill,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: YfSize.minTap),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            spacing: YfSpace.cards,
            children: [
              if (icon != null)
                Icon(icon, size: 22, color: p.accent)
              else
                Text(sign, style: YfType.strong.copyWith(color: p.accentText)),
              Expanded(
                child: Text(text, style: YfType.body.copyWith(color: p.ink)),
              ),
              if (at != null)
                Text(sayLength(at!), style: YfType.numberSmall.copyWith(color: p.inkSoft)),
            ],
          ),
        ),
      ),
    );
  }
}
