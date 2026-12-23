import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// A page with a list that can be very long: a title, some blocks, then slivers that build only what is seen. Near the
/// end it asks for more.
class LongPage extends StatelessWidget {
  const LongPage({
    super.key,
    this.title,
    this.actions = const [],
    this.top,
    this.head = const [],
    required this.slivers,
    this.foot = const [],
    this.gap = YfSpace.m,
    this.most = double.infinity,
    this.onMore,
  });

  /// Null when [top] stands in its place.
  final String? title;
  final List<Widget> actions;
  final Widget? top;

  /// Blocks above the list. A [Bleed] in it goes to the edges of the screen.
  final List<Widget> head;
  final List<Widget> slivers;

  /// Blocks below the list, once all of it is there.
  final List<Widget> foot;

  /// Between two blocks above the list.
  final double gap;

  /// The widest it gets on a computer, where it begins beside the sidebar. A list of pictures may take all.
  final double most;
  final VoidCallback? onMore;

  /// How far everything stands from the edges.
  static EdgeInsets edge(BuildContext context) => context.yfWide
      ? const EdgeInsets.fromLTRB(YfSpace.l + 2, YfSpace.xxl - 4, YfSpace.xxl - 2, YfSpace.xxl)
      : const EdgeInsets.fromLTRB(YfSpace.xl, YfSpace.xl + 2, YfSpace.xl, YfSpace.xxl);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, box) {
          final own = edge(context);
          final wide = context.yfWide;
          final over = (box.maxWidth - (wide ? most : YfSize.pageMax)).clamp(0, double.infinity);
          final pad = EdgeInsets.only(
            left: own.left + (wide ? 0 : over / 2),
            right: own.right + (wide ? over : over / 2),
          );
          Widget block(Widget w) => switch (w) {
            Bleed(:final child) => child,
            _ => Padding(padding: pad, child: w),
          };
          final head = [
            ?top ?? (title == null ? null : YfTopBar(title: title!, actions: actions)),
            ...this.head,
          ];
          return NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.depth == 0 && n.metrics.extentAfter < 800) onMore?.call();
              return false;
            },
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (n) {
                // The first page may not fill a large screen.
                if (n.depth == 0 && n.metrics.extentAfter < 200) {
                  WidgetsBinding.instance.addPostFrameCallback((_) => onMore?.call());
                }
                return false;
              },
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.only(top: own.top),
                    sliver: SliverList.list(
                      children: [
                        for (final (i, w) in head.indexed) ...[
                          if (i > 0) SizedBox(height: gap),
                          block(w),
                        ],
                        SizedBox(height: gap),
                      ],
                    ),
                  ),
                  for (final s in slivers) SliverPadding(padding: pad, sliver: s),
                  SliverPadding(
                    padding: pad.copyWith(
                      bottom: own.bottom + MediaQuery.paddingOf(context).bottom,
                    ),
                    sliver: SliverList.list(
                      children: [
                        for (final w in foot) ...[const SizedBox(height: YfSpace.blocks), w],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// A block that goes to both edges of the screen, like a line of chips.
class Bleed extends StatelessWidget {
  const Bleed({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Says that a list is empty, or could not be read.
class ListNote extends StatelessWidget {
  const ListNote({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String detail;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48),
    child: YfEmpty(
      icon: icon,
      title: title,
      detail: detail,
      action: action == null
          ? null
          : YfQuietButton(label: action!, expand: false, onPage: true, onTap: onAction),
    ),
  );
}

/// Lines in one card, built only as they are seen. On wide screens they stand in columns.
class RowsCard extends StatelessWidget {
  const RowsCard({super.key, required this.count, required this.row});
  final int count;
  final IndexedWidgetBuilder row;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, box) {
      final columns = (box.crossAxisExtent / 420).floor().clamp(1, 3);
      final lines = (count / columns).ceil();
      return DecoratedSliver(
        decoration: BoxDecoration(
          color: context.yf.surface,
          borderRadius: BorderRadius.circular(YfRadii.card),
        ),
        sliver: SliverPadding(
          padding: const EdgeInsets.all(YfSpace.l),
          sliver: SliverList.separated(
            itemCount: lines,
            separatorBuilder: (_, _) => const SizedBox(height: YfSpace.m),
            itemBuilder: (context, i) => columns == 1
                ? row(context, i)
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: YfSpace.xxl,
                    children: [
                      for (var c = 0; c < columns; c++)
                        Expanded(
                          child: i * columns + c < count
                              ? row(context, i * columns + c)
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
          ),
        ),
      );
    },
  );
}
