import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/say.dart';
import 'photo_view.dart';

/// The lines that a total or a warranty was read from. They are marked without being asked for.
List<Mark> marksOf(Thing t, List<Mark> all) {
  final total = t.fact('total');
  final months = int.tryParse(t.fact('warranty') ?? '') ?? 0;
  String plain(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');
  // The same amount often stands beside the thing that was bought. The total is the last one.
  final sum = total == null
      ? null
      : all.where((m) => plain(m.text).endsWith(plain(total))).lastOrNull;
  final long = months == 0
      ? null
      : all
            .where(
              (m) => {'$months', if (months % 12 == 0) '${months ~/ 12}'}.contains(plain(m.text)),
            )
            .lastOrNull;
  return [?sum, if (long != sum) ?long];
}

/// What was read from a picture: the shop and the day, the total and the warranty, a seat, a code.
class PhotoFacts extends StatelessWidget {
  const PhotoFacts(this.t, {super.key});
  final Thing t;

  static bool any(Thing t) => const {
    'shop', 'date', 'total', 'warranty', 'seat', 'train', 'code', //
  }.any((f) => t.fact(f) != null);

  /// `2 year warranty`, `18 month warranty`.
  static String? _warranty(Thing t) {
    final months = int.tryParse(t.fact('warranty') ?? '') ?? 0;
    if (months <= 0) return null;
    return months % 12 == 0 ? '${months ~/ 12} year warranty' : '$months month warranty';
  }

  @override
  Widget build(BuildContext context) {
    final at = DateTime.tryParse(t.fact('date') ?? '');
    final day = at == null ? null : sayDate(at, year: true);
    final (shop, total, seat, train, code) = (
      t.fact('shop'),
      t.fact('total'),
      t.fact('seat'),
      t.fact('train'),
      t.fact('code'),
    );
    final long = _warranty(t);
    final rows = [
      if (shop != null)
        YfRow(icon: Ph.storefront, title: shop, detail: day)
      else if (day != null)
        YfRow(icon: Ph.calendarDots, title: day),
      if (total != null)
        YfRow(icon: Ph.currencyCircleDollar, title: total, detail: long)
      else if (long != null)
        YfRow(icon: Ph.shieldCheck, title: long),
      if (seat != null || train != null)
        YfRow(
          icon: Ph.ticket,
          title: train ?? 'Seat $seat',
          detail: train != null && seat != null ? 'Seat $seat' : null,
        ),
      if (code != null) YfRow(icon: Ph.password, title: code),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.s,
        children: [
          Text('Read from the photo', style: YfType.caption.copyWith(color: context.yf.inkSoft)),
          ...rows,
        ],
      ),
    );
  }
}

/// Reminds a month before the warranty of what was bought ends.
class WarrantyRow extends ConsumerWidget {
  const WarrantyRow(this.t, {super.key});
  final Thing t;

  static bool may(Thing t) => t.fact('warranty') != null && t.fact('date') != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final months = int.tryParse(t.fact('warranty') ?? '') ?? 0;
    final bought = t.fact('date');
    if (months <= 0 || bought == null) return const SizedBox.shrink();
    final ends = DateTime.tryParse(
      str(
        ref
            .watch(askProvider(Ask('warranty', {'bought': bought, 'months': months})))
            .value?['ends'],
      ),
    );
    if (ends == null) return const SizedBox.shrink();
    final now = Clock.now();
    final month = DateTime(ends.year, ends.month - 1, ends.day, 9);
    // In its last month a day before still helps.
    final warn = month.isAfter(now) ? month : DateTime(ends.year, ends.month, ends.day - 1, 9);
    if (!warn.isAfter(now)) return const SizedBox.shrink();
    final remind = t.yes('remind_done') ? null : t.remind;
    final own = remind?.at;
    final on =
        own != null && own.year == warn.year && own.month == warn.month && own.day == warn.day;

    Future<void> turn(bool to) async {
      if (!to) return ref.run(SetField(t.id, 'remind', null)).ignore();
      if (remind != null) {
        // A thing has one reminder. The one a person set is not written over.
        showYfToast(
          context,
          'It has a reminder already',
          action: 'Look at it',
          onAction: () => context.push('/remind?thing=${t.id}').ignore(),
        );
        return;
      }
      final what = t.fact('shop') ?? t.name;
      await ref.run(
        SetFields(t.id, {
          'remind': Remind(at: warn, text: 'The warranty from $what ends').toJson(),
          'remind_done': null,
        }),
      );
    }

    return YfCard(
      padding: const EdgeInsets.all(YfSpace.blocks),
      child: YfSwitchRow(
        icon: Ph.shieldCheck,
        title: 'Warn me before the warranty ends',
        detail: sayDate(on ? own : warn, year: true),
        value: on,
        onChanged: (to) => turn(to).ignore(),
      ),
    );
  }
}
