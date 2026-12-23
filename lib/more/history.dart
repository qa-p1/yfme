import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/button_row.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import '../ui/waiting.dart';
import 'versions.dart';

/// What was removed, with the days it has left, and the older versions of what changed.
class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key, this.thing});

  /// Whose older versions show at once.
  final String? thing;

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  late bool _versions = widget.thing != null;

  @override
  void initState() {
    super.initState();
    final id = widget.thing;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showVersions(context, id);
    });
  }

  @override
  Widget build(BuildContext context) => YfPage(
    title: _versions ? 'Older versions' : 'Removed',
    children: [
      YfSegmented<bool>(
        values: const [false, true],
        labels: const ['Removed', 'Older versions'],
        value: _versions,
        onChanged: (v) => setState(() => _versions = v),
      ),
      Text(
        _versions
            ? 'Every time you change something, the one before is kept.'
            : 'Kept for 30 days, then gone from every device.',
        style: YfType.body.copyWith(color: context.yf.inkSoft),
      ),
      if (_versions) const _Versions() else const _Removed(),
    ],
  );
}

/// Whole days until it goes for good.
int daysLeft(Thing t) {
  final gone = whole(t.f['removed']) + const Duration(days: 30).inMilliseconds;
  final left = gone - Clock.now().millisecondsSinceEpoch;
  return left <= 0 ? 0 : (left / Duration.millisecondsPerDay).ceil();
}

class _Removed extends ConsumerWidget {
  const _Removed();

  static const _q = Query(removed: true);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(pageProvider(_q));
    final all = page.things;
    if (page.problem != null && all.isEmpty) {
      return YfEmpty(
        icon: Ph.warning,
        title: 'It could not be read',
        detail: page.problem!.text,
        action: YfQuietButton(
          label: 'Try again',
          onPage: true,
          expand: false,
          onTap: () => ref.read(pageProvider(_q).notifier).again(),
        ),
      );
    }
    if (!page.ready) return const Waiting();
    if (page.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: YfSpace.xxl),
        child: YfEmpty(
          icon: Ph.trash,
          title: 'Nothing was removed',
          detail: 'What you remove waits here for 30 days.',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        if (all.isNotEmpty)
          YfCard.rows([
            for (final t in all)
              ButtonRow(
                key: ValueKey(t.id),
                icon: iconOfKind(t.kind),
                title: t.name.isEmpty ? 'Without a name' : t.name,
                detail: switch (daysLeft(t)) {
                  0 => 'Goes today',
                  final n => '${sayCount(n, 'day')} left',
                },
                button: YfQuietButton(
                  label: 'Bring back',
                  expand: false,
                  onTap: () => ref.run(BringBack([t.id])),
                ),
              ),
          ], gap: YfSpace.cards),
        if (page.ready && !page.end)
          YfQuietButton(
            label: page.loading ? 'Reading' : 'Show more',
            onPage: true,
            onTap: page.loading ? null : () => ref.read(pageProvider(_q).notifier).more(),
          ),
        if (all.isNotEmpty)
          YfQuietButton(
            label: 'Empty now',
            icon: Ph.trash,
            danger: true,
            onTap: () => _empty(context, ref),
          ),
      ],
    );
  }

  Future<void> _empty(BuildContext context, WidgetRef ref) async {
    final n = ref.read(coreProvider).now.counts.removed;
    final sure = await showYfSheet<bool>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Text(
            n == 1 ? 'Remove it for good?' : 'Remove ${sayNumber(n)} things for good?',
            style: YfType.heading.copyWith(color: context.yf.ink),
          ),
          Text(
            'They go from every device now, and nobody can bring them back.',
            style: YfType.body.copyWith(color: context.yf.inkSoft),
          ),
          YfQuietButton(
            label: 'Remove for good',
            icon: Ph.trash,
            danger: true,
            onTap: () => Navigator.of(context).pop(true),
          ),
          YfQuietButton(label: 'Keep them', onTap: () => Navigator.of(context).pop(false)),
        ],
      ),
    );
    if (sure == true && context.mounted) await ref.run(const EmptyRemoved());
  }
}

class _Versions extends ConsumerWidget {
  const _Versions();

  static const _ask = Ask('versioned');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(askProvider(_ask));
    if (answer.hasError) {
      return YfEmpty(
        icon: Ph.warning,
        title: 'They could not be read',
        detail: failureOf(answer.error!).text,
        action: YfQuietButton(
          label: 'Try again',
          onPage: true,
          expand: false,
          onTap: () => ref.invalidate(askProvider(_ask)),
        ),
      );
    }
    final all = listOf(answer.value?['things'], object);
    if (answer.hasValue && all.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: YfSpace.xxl),
        child: YfEmpty(
          icon: Ph.clockCounterClockwise,
          title: 'Nothing changed yet',
          detail: 'Notes, and files in folders that send themselves, keep what they were before.',
        ),
      );
    }
    if (all.isEmpty) return const SizedBox.shrink();
    return YfCard.rows([
      for (final x in all)
        _Changed(id: str(x['thing']), count: whole(x['count']), last: momentOr(x['last'])),
    ], gap: YfSpace.cards);
  }
}

class _Changed extends ConsumerWidget {
  const _Changed({required this.id, required this.count, required this.last});
  final String id;
  final int count;
  final DateTime? last;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(thingProvider(id)).value;
    if (t == null) return const SizedBox.shrink();
    final at = last;
    return ButtonRow(
      icon: t.kind == 'file' && const {'doc', 'docx', 'odt', 'rtf', 'txt'}.contains(t.main?.ext)
          ? Ph.fileDoc
          : iconOfKind(t.kind),
      title: t.name,
      detail:
          '${sayCount(count, 'version')}${at != null && daysAgo(at) < 2 ? ', last one ${sayAgo(at)}' : ''}',
      button: YfQuietButton(label: 'See', expand: false, onTap: () => showVersions(context, id)),
    );
  }
}
