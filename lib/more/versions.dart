import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/open_file.dart';
import '../ui/amounts.dart';
import '../ui/say.dart';
import '../ui/thing_picture.dart';

/// The older versions of one thing: see, compare, bring back.
Future<void> showVersions(BuildContext context, String thing) =>
    showYfSheet<void>(context, builder: (_) => VersionsSheet(thing: thing));

/// The words of a note as they are now, one paragraph in a line, the way `note_text` in `versions.rs` writes an older one.
String noteText(Thing t) {
  final parts =
      [
        for (final e in t.f.entries)
          if (e.key.startsWith('p/') && e.value is Map) (e.key, object(e.value)),
      ]..sort((a, b) {
        final n = str(a.$2['o']).compareTo(str(b.$2['o']));
        return n != 0 ? n : a.$1.compareTo(b.$1);
      });
  if (parts.isEmpty) return t.words;
  return parts
      .map((e) {
        final (p, s) = (e.$2, str(e.$2['s']));
        return switch (p['t']) {
          'h' => '# $s',
          'check' => '- [${p['done'] == true ? 'x' : ' '}] $s',
          'bullet' => '- $s',
          'num' => '1. $s',
          'quote' => '> $s',
          'code' => '```\n$s\n```',
          'img' || 'file' || 'draw' => '[${object(p['file'])['name'] ?? 'file'}]',
          'table' => [
            for (final r in listOf(p['rows'], (r) => listOf(r, str))) '| ${r.join(' | ')} |',
          ].join('\n'),
          _ => s,
        };
      })
      .join('\n');
}

class VersionsSheet extends ConsumerStatefulWidget {
  const VersionsSheet({super.key, required this.thing});
  final String thing;

  @override
  ConsumerState<VersionsSheet> createState() => _VersionsSheetState();
}

class _VersionsSheetState extends ConsumerState<VersionsSheet> {
  /// The one that is open.
  String? _open;

  /// Whether it shows what is different from now, and not all of it.
  bool _compare = true;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final t = ref.watch(thingProvider(widget.thing)).value;
    final answer = ref.watch(askProvider(Ask('versions', {'thing': widget.thing})));
    final all = listOf(answer.value?['versions'], object);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(t?.name ?? 'Older versions', style: YfType.heading.copyWith(color: p.ink)),
        if (answer.hasError)
          Text(failureOf(answer.error!).text, style: YfType.body.copyWith(color: p.warn))
        else if (answer.hasValue && all.isEmpty)
          Text('There is no older version of it.', style: YfType.body.copyWith(color: p.inkSoft)),
        for (final (i, v) in all.indexed) _version(context, t, v, i),
      ],
    );
  }

  Widget _version(BuildContext context, Thing? t, Map<String, Object?> v, int i) {
    final p = context.yf;
    final id = str(v['id']);
    final at = moment(v['at']);
    final by = ref.now((s) => v['by'] == s.me.id ? 'here' : 'on ${s.nameOf(v['by'] as String?)}');
    final text = str(v['text']);
    final files = listOf(v['files'], (f) => FileRef.fromJson(object(f)));
    final size = files.where((f) => f.role == 'main').fold(0, (n, f) => n + f.total);
    final open = _open == id;
    return YfCard(
      color: p.raised,
      padding: const EdgeInsets.all(YfSpace.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.s,
        children: [
          YfPress(
            radius: YfRadii.badge,
            selected: open,
            onTap: () => setState(() => _open = open ? null : id),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: YfSize.minTap),
              child: Row(
                spacing: YfSpace.s,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${sayDay(at)}, ${sayTime(at)}',
                          style: YfType.strong.copyWith(color: p.ink),
                        ),
                        Text(
                          'Changed $by${size > 0 ? ', ${sizeText(size)}' : ''}',
                          style: YfType.caption.copyWith(color: p.inkSoft),
                        ),
                      ],
                    ),
                  ),
                  Icon(open ? Ph.caretUp : Ph.caretDown, size: 16, color: p.inkSoft),
                ],
              ),
            ),
          ),
          if (open) ...[
            if (text.isNotEmpty) ...[
              YfSegmented<bool>(
                values: const [true, false],
                labels: const ['Compared to now', 'All of it'],
                value: _compare,
                onChanged: (c) => setState(() => _compare = c),
              ),
              if (_compare && t != null)
                _Compared(before: text, now: noteText(t))
              else
                SelectableText(text, style: YfType.body.copyWith(color: p.ink)),
            ] else
              for (final f in files.where((f) => f.role == 'main')) ...[
                if (f.mime.startsWith('image/'))
                  ThingPicture(f, kind: 'photo', height: 220, fit: BoxFit.contain),
                Text(
                  t?.main == null || f.total == t!.main!.total
                      ? '${f.name}, ${sizeText(f.total)}'
                      : '${f.name}, ${sizeText(f.total)}. Now it has ${sizeText(t.main!.total)}.',
                  style: YfType.body.copyWith(color: p.inkSoft),
                ),
                // Side by side with the one of now, each in its own app.
                if (!f.tree)
                  Row(
                    spacing: YfSpace.s,
                    children: [
                      Expanded(
                        child: YfQuietButton(
                          label: 'See this one',
                          icon: Ph.eye,
                          onPage: true,
                          onTap: () => _see(f),
                        ),
                      ),
                      if (t?.main != null)
                        Expanded(
                          child: YfQuietButton(
                            label: 'See the one of now',
                            onPage: true,
                            onTap: () => _see(t!.main!),
                          ),
                        ),
                    ],
                  ),
              ],
            YfQuietButton(
              label: 'Bring this one back',
              icon: Ph.arrowCounterClockwise,
              onPage: true,
              onTap: () => _back(id),
            ),
          ],
        ],
      ),
    );
  }

  /// Over yfme's own address, which also brings in what is not on this device.
  Future<void> _see(FileRef f) async {
    try {
      await ref.read(fileOpenerProvider).link(ref.read(coreProvider).file(f.root, f.name));
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  Future<void> _back(String version) async {
    final done = await ref.run(Restore(widget.thing, version));
    if (done == null || !mounted) return;
    showYfToast(context, 'It is back. What stood there until now is kept as a version.');
    setState(() => _open = null);
  }
}

/// Line by line: what is gone since then, and what came.
class _Compared extends ConsumerWidget {
  const _Compared({required this.before, required this.now});
  final String before;
  final String now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final answer = ref.watch(askProvider(Ask('compare', {'a': before, 'b': now}))).value;
    final lines = listOf(
      answer?['lines'],
      (l) => l is List ? l.map(str).toList() : const <String>[],
    );
    if (answer != null && lines.every((l) => l.first == '=')) {
      return Text('The same as now.', style: YfType.body.copyWith(color: p.inkSoft));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 2,
      children: [
        for (final l in lines.where((l) => l.length == 2))
          Container(
            padding: const EdgeInsets.symmetric(horizontal: YfSpace.s, vertical: 3),
            decoration: BoxDecoration(
              color: switch (l.first) {
                '-' => p.warnSoft,
                '+' => p.accentSoft,
                _ => null,
              },
              borderRadius: BorderRadius.circular(YfRadii.pill),
            ),
            child: Semantics(
              label: switch (l.first) {
                '-' => 'Only then: ${l[1]}',
                '+' => 'Only now: ${l[1]}',
                _ => l[1],
              },
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: YfSpace.s,
                children: [
                  // Not told by colour alone.
                  SizedBox(
                    width: 12,
                    child: Text(
                      l.first == '=' ? '' : l.first,
                      style: YfType.strong.copyWith(color: l.first == '-' ? p.warn : p.accentText),
                    ),
                  ),
                  Expanded(
                    child: Text(l[1], style: YfType.body.copyWith(color: p.ink)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
