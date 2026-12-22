import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// A page beside the computer's sidebar: a headline, its buttons, and blocks as wide as there is room.
class WidePage extends StatelessWidget {
  const WidePage({
    super.key,
    required this.title,
    this.actions = const [],
    this.maxWidth = 1280,
    required this.children,
  });

  final String title;
  final List<Widget> actions;
  final double maxWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(YfSpace.xl, 24, 26, YfSpace.xxl),
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: YfSpace.blocks,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: YfSize.quiet),
                  child: Row(
                    spacing: YfSpace.cards,
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            title,
                            style: YfType.headline.copyWith(color: context.yf.ink),
                          ),
                        ),
                      ),
                      ...actions,
                    ],
                  ),
                ),
                ...children,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The loud button of a computer page, as wide as its words.
class LoudButton extends StatelessWidget {
  const LoudButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final fg = onTap == null ? p.inkSoft : p.onAccent;
    return YfPress(
      onTap: onTap,
      radius: YfRadii.quiet,
      color: onTap == null ? p.line : p.accent,
      haptic: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: YfSize.quiet),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: YfSpace.l, vertical: YfSpace.s),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: YfSpace.s,
            children: [
              if (icon != null) Icon(icon, size: 18, color: fg),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: YfType.strong.copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cards side by side, as many as fit at [least] width, all equally wide and each as high as it needs.
class CardGrid extends StatelessWidget {
  const CardGrid({
    super.key,
    required this.children,
    this.least = 300,
    this.gap = YfSpace.blocks,
    this.most = 4,
  });

  final List<Widget> children;
  final double least;
  final double gap;
  final int most;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final n = ((box.maxWidth + gap) / (least + gap)).floor().clamp(1, most);
      final rows = [
        for (var i = 0; i < children.length; i += n)
          children.sublist(i, i + n > children.length ? children.length : i + n),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: [
          for (final row in rows)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: gap,
              children: [
                for (var i = 0; i < n; i++)
                  Expanded(child: i < row.length ? row[i] : const SizedBox.shrink()),
              ],
            ),
        ],
      );
    },
  );
}
