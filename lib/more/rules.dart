import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/rule_sentence.dart';
import '../ui/rule_text.dart';
import '../ui/say.dart';
import '../ui/wide_page.dart';
import 'command_line.dart';
import 'plugins.dart';
import 'rule_edit.dart';
import 'watched.dart';

const _askRules = Ask('rules');

/// The names a rule needs, kept fresh.
RuleNames ruleNames(WidgetRef ref) {
  final (me, devices) = ref.now((s) => (s.me, s.devices));
  final colls = ref.watch(askProvider(const Ask('collections'))).value?['collections'];
  final plugins = ref.watch(askProvider(const Ask('plugins'))).value?['plugins'];
  return RuleNames(
    me: me,
    devices: devices,
    collections: {for (final c in listOf(colls, object)) str(c['id']): c},
    steps: {
      for (final p in listOf(plugins, object))
        for (final s in listOf(p['steps'], object))
          '${object(p['info'])['id']}/${s['id']}': str(s['label']),
    },
  );
}

/// "When this arrives, do that", the folders that send themselves, plugins and the command line.
class RulesPage extends ConsumerWidget {
  const RulesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(askProvider(_askRules));
    final names = ruleNames(ref);
    final rules = listOf(answer.value?['rules'], (r) => Rule.fromJson(object(r)));
    final cards = [
      for (final r in rules)
        RuleSentence(
          key: ValueKey(r.id),
          rule: r,
          names: names,
          onTap: () => editRule(context, r),
          onChanged: (on) => ref.run(SaveRule(r.copyWith(on: on))),
        ),
    ];
    final Widget? note = answer.hasError && !answer.hasValue
        ? YfEmpty(
            icon: Ph.warning,
            title: 'The rules could not be read',
            detail: failureOf(answer.error!).text,
            action: YfQuietButton(
              label: 'Try again',
              expand: false,
              onPage: true,
              onTap: () => ref.invalidate(askProvider(_askRules)),
            ),
          )
        : !answer.hasValue
        ? const Center(child: CircularProgressIndicator())
        : rules.isEmpty
        ? YfEmpty(
            icon: Ph.lightning,
            title: 'No rules yet',
            detail: 'Like: when a screenshot arrives, remove it after a week.',
            action: YfQuietButton(
              label: 'New rule',
              expand: false,
              onPage: true,
              onTap: () => editRule(context, null),
            ),
          )
        : null;
    final padded = note == null
        ? null
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: YfSpace.xxl),
            child: note,
          );

    if (context.yfWide) {
      return WidePage(
        title: 'Rules',
        actions: [
          LoudButton(label: 'New rule', icon: Ph.plus, onTap: () => editRule(context, null)),
        ],
        children: [
          ?padded,
          if (cards.isNotEmpty) CardGrid(least: 280, children: cards),
          const YfSection('Watched folders'),
          const WatchedCard(),
          const CardGrid(
            least: 280,
            most: 2,
            children: [
              YfCard(child: CommandLineRow()),
              YfCard(child: PluginsRow()),
            ],
          ),
        ],
      );
    }
    return YfPage(
      title: 'Rules',
      actions: [
        YfIconButton(
          icon: Ph.plus,
          label: 'New rule',
          filled: true,
          onTap: () => editRule(context, null),
        ),
      ],
      children: [
        Text('When this arrives, do that.', style: YfType.body.copyWith(color: context.yf.inkSoft)),
        ?padded,
        ...cards,
        const YfSection('Folders that send themselves'),
        const WatchedCard(),
        YfCard.rows(const [PluginsRow(), CommandLineRow()]),
      ],
    );
  }
}

/// How often a rule ran, in words.
String ranText(int n) => switch (n) {
  0 => 'It did not run yet',
  1 => 'It ran once',
  _ => 'It ran ${sayNumber(n)} times',
};
