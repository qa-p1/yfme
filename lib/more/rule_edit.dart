import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/kind.dart';
import '../ui/rule_sentence.dart';
import '../ui/say.dart';
import 'rule_act_sheet.dart';
import 'rule_when_sheet.dart';
import 'rules.dart';

/// Opens a rule to change it, or a new one.
Future<void> editRule(BuildContext context, Rule? rule) => Navigator.of(context).push(
  context.yfWide || context.yfCalm
      ? PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => RuleEditPage(rule: rule),
          transitionDuration: Duration.zero,
        )
      : MaterialPageRoute<void>(builder: (_) => RuleEditPage(rule: rule)),
);

/// One rule as a sentence whose parts are tapped to change them.
class RuleEditPage extends ConsumerStatefulWidget {
  const RuleEditPage({super.key, this.rule});
  final Rule? rule;

  @override
  ConsumerState<RuleEditPage> createState() => _RuleEditPageState();
}

class _RuleEditPageState extends ConsumerState<RuleEditPage> {
  late Rule _rule = widget.rule ?? const Rule(on: true);
  Map<String, Object?>? _tried;
  bool _busy = false;

  void _set({Map<String, Object?>? when, List<Map<String, Object?>>? then}) => setState(() {
    _rule = _rule.copyWith(when: when, then: then);
    _tried = null;
  });

  bool get _whole => _rule.when.isNotEmpty && _rule.then.isNotEmpty;
  bool get _changed =>
      widget.rule == null ? _rule.when.isNotEmpty || _rule.then.isNotEmpty : _rule != widget.rule;

  Future<void> _what() async {
    final w = await pickWhat(context, _rule.when);
    if (w == null) return;
    _set(
      when: {
        for (final e in _rule.when.entries)
          if (!const {'kind', 'ext', 'shot'}.contains(e.key)) e.key: e.value,
        ...w,
      },
    );
  }

  Future<void> _more(String field) async {
    final v = await pickCondition(context, field, _rule.when[field], ruleNames(ref));
    if (v == null) return;
    _set(
      when: {..._rule.when}
        ..[field] = v.value
        ..removeWhere((_, x) => x == null),
    );
  }

  Future<void> _addMore() async {
    final field = await pickField(context, {..._rule.when.keys});
    if (field != null && mounted) await _more(field);
  }

  Future<void> _act(int? i) async {
    final a = await pickAct(context, i == null ? null : _rule.then[i], ruleNames(ref));
    if (a == null) return;
    final all = [..._rule.then];
    final now = a.value;
    if (i == null) {
      if (now != null) all.add(now);
    } else if (now == null) {
      all.removeAt(i);
    } else {
      all[i] = now;
    }
    _set(then: all);
  }

  Future<void> _try() async {
    setState(() => _busy = true);
    try {
      final r = await ref.read(coreProvider).ask(Ask('rules_try', {'rule': _rule.toJson()}));
      if (mounted) setState(() => _tried = r);
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _keep() async {
    if (await ref.run(SaveRule(_rule)) == null || !mounted) return;
    showYfToast(context, 'The rule works from now on');
    Navigator.of(context).pop();
  }

  Future<void> _remove() async {
    if (await ref.run(RemoveRule(_rule.id)) != null && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final names = ruleNames(ref);
    final old = widget.rule;
    return YfPage(
      title: old == null ? 'New rule' : 'Rule',
      bottom: YfPrimaryButton(
        label: old == null ? 'Start this rule' : 'Keep the change',
        icon: Ph.check,
        onTap: _whole && _changed ? _keep : null,
      ),
      children: [
        YfCard(
          padding: const EdgeInsets.all(YfSpace.xl),
          child: RuleWriter(
            rule: _rule,
            names: names,
            onWhat: _what,
            onMore: _more,
            onAct: _act,
            onAddAct: () => _act(null),
            onAddMore: fieldsLeft({..._rule.when.keys}).isEmpty ? null : _addMore,
          ),
        ),
        Text(
          _whole
              ? 'It runs once for each thing that arrives from now on.'
              : 'Tap a part to choose it.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        if (old != null)
          YfCard(
            child: YfRow(icon: Ph.lightning, title: ranText(old.ran)),
          ),
        YfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.m,
            children: [
              const YfRow(
                icon: Ph.magnifyingGlass,
                title: 'Try it',
                detail: 'Shows what it would have caught. Nothing is changed.',
              ),
              if (_tried == null)
                YfQuietButton(
                  label: _busy ? 'Looking' : 'Try it on the last 50 things',
                  onTap: _rule.when.isEmpty || _busy ? null : _try,
                )
              else
                _Tried(_tried!),
            ],
          ),
        ),
        if (old != null)
          YfQuietButton(label: 'Remove this rule', icon: Ph.trash, danger: true, onTap: _remove),
      ],
    );
  }
}

class _Tried extends StatelessWidget {
  const _Tried(this.answer);
  final Map<String, Object?> answer;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final all = listOf(answer['things'], object);
    final of = whole(answer['of']);
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.s,
        children: [
          Text(
            all.isEmpty
                ? 'None of the last ${sayCount(of, 'thing')}. It may still be right for the next one.'
                : '${sayNumber(all.length)} of the last ${sayCount(of, 'thing')}',
            style: YfType.strong.copyWith(color: p.ink),
          ),
          for (final t in all.take(8))
            Row(
              spacing: YfSpace.s,
              children: [
                Icon(iconOfKind(str(t['kind'])), size: 18, color: p.inkSoft),
                Expanded(
                  child: Text(
                    str(t['name']).isEmpty ? 'Without a name' : str(t['name']),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.body.copyWith(color: p.ink),
                  ),
                ),
                Text(sayAgo(moment(t['at'])), style: YfType.caption.copyWith(color: p.inkSoft)),
              ],
            ),
          if (all.length > 8)
            Text(
              'And ${sayNumber(all.length - 8)} more',
              style: YfType.caption.copyWith(color: p.inkSoft),
            ),
        ],
      ),
    );
  }
}
