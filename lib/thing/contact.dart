import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/codes.dart';
import '../system/maps.dart';
import '../system/open_file.dart';
import '../system/paste.dart';
import '../system/pick.dart';
import '../system/way_there.dart';
import '../ui/qr_card.dart';
import '../ui/tool_tiles.dart';
import 'file_inside.dart';
import 'note/plain.dart' show SavedField;

/// Somebody who was kept: a tap calls, writes, or shows the way.
class ContactPage extends ConsumerWidget {
  const ContactPage({super.key, required this.thing});
  final String thing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(thingProvider(thing)).value;
    if (t == null) return const YfPage(title: '', children: []);
    final p = context.yf;
    final phone = ref.now((s) => s.me.phone);
    final lines = [
      for (final l in t.words.split('\n'))
        if (l.trim().isNotEmpty && l.trim() != t.name) l.trim(),
    ];
    String? first(ReachBy by) => lines.where((l) => reachBy(l) == by).firstOrNull;
    final (number, mail, address) = (
      first(ReachBy.phone),
      first(ReachBy.mail),
      first(ReachBy.address),
    );
    final card = t.mains.isNotEmpty;

    Future<void> go(Uri to) async {
      try {
        await ref.read(fileOpenerProvider).link(to);
      } on Object catch (e) {
        if (context.mounted) showFailure(context, e);
      }
    }

    Future<void> copy(String line) async {
      await ref.read(pasteProvider).put({'text': line});
      if (context.mounted) showYfToast(context, 'Copied');
    }

    Future<void> way(String line) => ref.goTo(context, MapSpot(address: line), way: false);

    void act(String line) => switch (reachBy(line)) {
      ReachBy.phone => go(Uri(scheme: 'tel', path: dialled(line))).ignore(),
      ReachBy.mail => go(Uri(scheme: 'mailto', path: line)).ignore(),
      ReachBy.site => go(
        Uri.parse(line.toLowerCase().startsWith('http') ? line : 'https://$line'),
      ).ignore(),
      ReachBy.address => way(line).ignore(),
    };

    /// Without a card, one is made of what is written, so that a contact written on a computer gets into the phone too.
    Future<void> keep() async {
      if (card) return openThingFile(context, ref, t);
      try {
        final file = await ref
            .read(pickerProvider)
            .write(
              utf8.encode(
                cardOf(t.name, phone: number ?? '', mail: mail ?? '', address: address ?? ''),
              ),
              'vcf',
            );
        await ref.read(fileOpenerProvider).open(file);
      } on Object catch (e) {
        if (context.mounted) showFailure(context, e);
      }
    }

    return YfPage(
      title: '',
      maxWidth: context.yfWide ? 760 : YfSize.pageMax,
      actions: [
        YfIconButton(
          icon: t.pinned ? PhFill.pushPin : Ph.pushPin,
          label: t.pinned ? 'Unpin' : 'Pin',
          iconColor: t.pinned ? p.accent : null,
          onTap: () => ref.run(SetField(t.id, 'pinned', t.pinned ? null : true)).ignore(),
        ),
        YfIconButton(
          icon: Ph.dotsThree,
          label: 'More',
          onTap: () => context.push('/hold/${t.id}').ignore(),
        ),
      ],
      children: [
        SavedField(
          t,
          'title',
          value: t.title,
          style: YfType.display.copyWith(color: p.ink),
          hint: 'A name',
        ),
        if (t.note.trim().isNotEmpty)
          Text(t.note.trim(), style: YfType.body.copyWith(color: p.inkSoft)),
        if (number != null || mail != null || address != null)
          ToolTiles([
            if (number != null) ...[
              Tool(Ph.phone, 'Call', () => act(number)),
              if (phone)
                Tool(
                  Ph.chatCircle,
                  'Message',
                  () => go(Uri(scheme: 'sms', path: dialled(number))).ignore(),
                ),
            ],
            if (mail != null) Tool(Ph.envelopeSimple, 'Mail', () => act(mail)),
            if (address != null)
              Tool(
                Ph.navigationArrow,
                'Way there',
                () => ref.goTo(context, MapSpot(address: address)).ignore(),
              ),
          ]),
        if (lines.isNotEmpty)
          YfCard.rows([
            for (final line in lines)
              YfRow(
                icon: switch (reachBy(line)) {
                  ReachBy.phone => Ph.phone,
                  ReachBy.mail => Ph.envelopeSimple,
                  ReachBy.site => Ph.link,
                  ReachBy.address => Ph.mapPin,
                },
                title: line,
                onTap: () => act(line),
                trailing: YfIconButton(
                  icon: Ph.copy,
                  label: 'Copy $line',
                  onTap: () => copy(line).ignore(),
                ),
              ),
          ], gap: 6),
        if (lines.isEmpty)
          Text('Only the name is known.', style: YfType.body.copyWith(color: p.inkSoft)),
        YfQuietButton(
          label: 'Show a code to scan',
          icon: Ph.qrCode,
          onPage: true,
          onTap: () => showYfSheet<void>(
            context,
            builder: (_) => _CodeSheet(
              t.name,
              // Only what fits into a code that a camera reads easily.
              cardOf(t.name, phone: number ?? '', mail: mail ?? '', address: address ?? ''),
            ),
          ).ignore(),
        ),
        YfPrimaryButton(
          label: 'Save to my contacts',
          icon: Ph.userPlus,
          onTap: () => keep().ignore(),
        ),
      ],
    );
  }
}

class _CodeSheet extends StatelessWidget {
  const _CodeSheet(this.name, this.card);
  final String name;
  final String card;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Text(name, style: YfType.heading.copyWith(color: context.yf.ink)),
      QrCard(data: card, height: 320, label: 'Code with the contact'),
      Text(
        'Point a phone’s camera here to save it there.',
        textAlign: TextAlign.center,
        style: YfType.body.copyWith(color: context.yf.inkSoft),
      ),
    ],
  );
}
