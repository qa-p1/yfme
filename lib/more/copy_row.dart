import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/paste.dart';
import '../system/phone_extras.dart';
import '../ui/amounts.dart';
import '../ui/pictures.dart';

/// What a copy is called in a list.
String copyName(Thing t) {
  switch (t.text('clip')) {
    case 'picture':
      return t.title.isNotEmpty ? t.title : 'Picture';
    case 'files':
      final files = t.mains.toList();
      if (files.isEmpty) return 'Files';
      return files.length == 1
          ? files.first.name
          : '${files.first.name} and ${files.length - 1} more';
    case 'link':
      return t.words.trim().replaceFirst(RegExp(r'^https?://(www\.)?'), '');
    default:
      return t.words.trim().replaceAll(RegExp(r'\s*\n\s*'), ' ');
  }
}

/// Puts what `CopyThing` gave on this device's clipboard, when the core did not do it. Text goes the plain way, pictures and
/// files over the phone's own channel.
Future<bool> putCopy(WidgetRef ref, Map<String, Object?> copy) async {
  final paste = ref.read(pasteProvider);
  final phone = ref.read(phoneExtrasProvider);
  return await paste.put(copy) || await phone.put(copy);
}

/// Copies something again.
Future<void> copyAgain(BuildContext context, WidgetRef ref, String id, {bool plain = false}) async {
  final got = await ref.run(CopyThing(id, plain: plain));
  if (got == null) return;
  final ok = got['put'] == true || await putCopy(ref, object(got['copy']));
  if (context.mounted) {
    showYfToast(
      context,
      ok ? 'Copied' : 'This device did not take it. Open it and share it instead.',
    );
  }
}

/// The small picture of a copy, or the sign of what it is.
class CopyPicture extends StatelessWidget {
  const CopyPicture({super.key, required this.copy});
  final Thing copy;

  static const size = 48.0;

  @override
  Widget build(BuildContext context) {
    final kind = copy.text('clip');
    final file = copy.thumb() ?? copy.main;
    final image = kind != 'picture' || file == null ? null : Pictures.of(context)(file);
    final hex = str(copy.f['colour']);
    if (kind == 'colour' && hex.length == 7) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Color(0xFF000000 | (int.tryParse(hex.substring(1), radix: 16) ?? 0)),
          borderRadius: BorderRadius.circular(YfRadii.badge),
          border: Border.all(color: context.yf.line),
        ),
      );
    }
    final badge = YfBadge(switch (kind) {
      'picture' => Ph.image,
      'files' => copy.mains.any((f) => f.tree) ? Ph.folder : Ph.file,
      'link' => Ph.link,
      'code' => Ph.code,
      _ => _number(copy.words) ? Ph.hash : Ph.textAa,
    }, size: size);
    if (image == null) return badge;
    return ClipRRect(
      borderRadius: BorderRadius.circular(YfRadii.badge),
      child: Image(
        image: image,
        width: size,
        height: size,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => badge,
      ),
    );
  }

  /// A bank number, a phone number, a code: more digits than anything else.
  static bool _number(String text) {
    final bare = text.replaceAll(RegExp(r'[\s+().-]'), '');
    return bare.length > 3 && RegExp(r'\d').allMatches(bare).length > bare.length * .6;
  }
}

/// One copy: what it is, where and when, with its pin and the button that copies it.
class CopyRow extends ConsumerWidget {
  const CopyRow({
    super.key,
    required this.copy,
    required this.onTap,
    required this.onCopy,
    required this.onPin,
    this.place,
  });

  final Thing copy;
  final VoidCallback onTap;
  final VoidCallback onCopy;
  final VoidCallback onPin;

  /// While several are picked: which one this is, or -1. Null when nothing is being picked.
  final int? place;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final by = ref.now((s) => copy.by == s.me.id ? 'This ${thisIs(s.me)}' : s.nameOf(copy.by));
    final where = copy.pinned
        ? copy.note.isEmpty
              ? 'Pinned, $by'
              : 'Pinned, ${copy.note}'
        : '$by, ${agoText(copy.at)}${copy.note.isEmpty ? '' : ', ${copy.note}'}';
    final at = place;
    return YfCard(
      radius: 20,
      padding: const EdgeInsets.all(YfSpace.cards),
      color: at != null && at >= 0 ? p.accentSoft : null,
      child: Row(
        children: [
          Expanded(
            child: YfPress(
              onTap: onTap,
              radius: YfRadii.badge,
              selected: at == null ? null : at >= 0,
              child: Row(
                spacing: YfSpace.s,
                children: [
                  CopyPicture(copy: copy),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      spacing: 2,
                      children: [
                        Text(
                          copyName(copy),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: YfType.strong.copyWith(color: p.ink),
                        ),
                        Text(where, style: YfType.caption.copyWith(color: p.inkSoft)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: YfSpace.s),
          if (at != null)
            SizedBox.square(
              dimension: YfSize.minTap,
              child: Center(
                child: at < 0
                    ? Icon(Ph.circle, size: 24, color: p.inkSoft)
                    : CircleAvatar(
                        radius: 14,
                        backgroundColor: p.accent,
                        child: Text(
                          '${at + 1}',
                          textScaler: TextScaler.noScaling,
                          style: YfType.numberSmall.copyWith(color: p.onAccent),
                        ),
                      ),
              ),
            )
          else ...[
            YfIconButton(
              icon: copy.pinned ? PhFill.pushPin : Ph.pushPin,
              label: copy.pinned ? 'Unpin' : 'Pin',
              iconColor: copy.pinned ? p.accent : null,
              onTap: onPin,
            ),
            const SizedBox(width: YfSpace.s),
            YfIconButton(icon: Ph.copy, label: 'Copy', onTap: onCopy),
          ],
        ],
      ),
    );
  }
}
