import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'rule_text.dart';

/// "When this arrives, do that", on a card: a sign for each half and the sentence below.
class RuleSentence extends StatelessWidget {
  const RuleSentence({
    super.key,
    required this.rule,
    required this.names,
    this.onTap,
    this.onChanged,
  });

  final Rule rule;
  final RuleNames names;
  final VoidCallback? onTap;

  /// Turns it on or off.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final problem = ruleProblem(rule, names);
    final when = ruleWhenText(rule, names);
    return YfCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.s,
        children: [
          Row(
            spacing: YfSpace.s,
            children: [
              ExcludeSemantics(child: YfBadge(ruleWhenIcon(rule, names), size: 42)),
              Icon(Ph.arrowRight, size: 18, color: p.inkFaint),
              ExcludeSemantics(child: YfBadge(ruleThenIcon(rule, names), size: 42, filled: true)),
              const Spacer(),
              Semantics(
                label: when,
                child: YfSwitch(value: rule.on, onChanged: onChanged),
              ),
            ],
          ),
          Text(when, style: YfType.strong.copyWith(color: p.ink)),
          Text(ruleThenText(rule, names), style: YfType.body.copyWith(color: p.inkSoft)),
          if (problem != null)
            Row(
              spacing: YfSpace.s,
              children: [
                Icon(Ph.warning, size: 18, color: p.warn),
                Expanded(
                  child: Text(problem, style: YfType.caption.copyWith(color: p.warn)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The same sentence large, with every part a button that changes it.
class RuleWriter extends StatelessWidget {
  const RuleWriter({
    super.key,
    required this.rule,
    required this.names,
    required this.onWhat,
    required this.onMore,
    required this.onAct,
    required this.onAddMore,
    required this.onAddAct,
  });

  final Rule rule;
  final RuleNames names;

  /// What arrives was tapped.
  final VoidCallback onWhat;

  /// One more condition was tapped, by its name.
  final void Function(String field) onMore;

  /// One thing it does was tapped, by its place.
  final void Function(int i) onAct;
  final VoidCallback? onAddMore;
  final VoidCallback onAddAct;

  @override
  Widget build(BuildContext context) {
    final more = moreText(rule.when, names);
    String low(String s) => '${s[0].toLowerCase()}${s.substring(1)}';
    return Wrap(
      spacing: YfSpace.s,
      runSpacing: YfSpace.s,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const _Word('When'),
        _Part(whatText(rule.when), onTap: onWhat, what: 'what arrives'),
        for (final e in more.entries) _Part(e.value, onTap: () => onMore(e.key), what: 'this'),
        if (onAddMore != null) _Plus('Say it closer', onTap: onAddMore!),
        const _Word('arrives,'),
        for (final (i, a) in rule.then.indexed) ...[
          if (i > 0) const _Word('and'),
          _Part(low(actText(a, names)), onTap: () => onAct(i), what: 'what is done'),
        ],
        rule.then.isEmpty
            ? _Part('do something', onTap: onAddAct, what: 'what is done', empty: true)
            : _Plus('One more thing', onTap: onAddAct),
      ],
    );
  }
}

class _Word extends StatelessWidget {
  const _Word(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: YfType.title.copyWith(color: context.yf.ink));
}

class _Part extends StatelessWidget {
  const _Part(this.text, {required this.onTap, required this.what, this.empty = false});
  final String text;
  final VoidCallback onTap;
  final String what;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Semantics(
      hint: 'Change $what',
      child: YfPress(
        onTap: onTap,
        radius: YfRadii.chip,
        color: empty ? p.raised : p.accentSoft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: YfSize.minTap),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: YfSpace.m, vertical: YfSpace.s),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: YfSpace.xs + 2,
              children: [
                Flexible(
                  child: Text(
                    text,
                    style: YfType.title.copyWith(color: empty ? p.inkSoft : p.accentText),
                  ),
                ),
                Icon(Ph.caretDown, size: 14, color: empty ? p.inkSoft : p.accentText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Plus extends StatelessWidget {
  const _Plus(this.label, {required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      YfIconButton(icon: Ph.plus, label: label, color: context.yf.raised, onTap: onTap);
}
