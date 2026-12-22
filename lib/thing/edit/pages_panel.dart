import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../system/pdf_book.dart';
import 'frame.dart';

/// The pages of a PDF side by side. Hold one to move it. The one that is shown can be moved and taken out by buttons.
class PagesPanel extends StatelessWidget {
  const PagesPanel({
    super.key,
    required this.book,
    required this.order,
    required this.at,
    required this.onGo,
    required this.onOrder,
  });
  final PdfBook book;

  /// Old numbers of the pages, in their new order.
  final List<int> order;
  final int at;
  final ValueChanged<int> onGo;
  final ValueChanged<List<int>> onOrder;

  void _move(int from, int to) {
    final next = [...order];
    next.insert(to, next.removeAt(from));
    onOrder(next);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        const PanelText('Hold a page and move it'),
        SizedBox(
          height: 112,
          child: ReorderableListView.builder(
            scrollDirection: Axis.horizontal,
            buildDefaultDragHandles: false,
            proxyDecorator: (child, _, _) => child,
            itemCount: order.length,
            onReorderItem: _move,
            itemBuilder: (context, i) {
              final page = order[i];
              return ReorderableDelayedDragStartListener(
                key: ValueKey(page),
                index: i,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: YfSpace.s),
                  child: YfPress(
                    onTap: () => onGo(i),
                    label: 'Page ${i + 1}',
                    selected: i == at,
                    radius: YfRadii.pill,
                    child: Container(
                      height: 112,
                      width: (112 * book.shape(page)).clamp(48, 160),
                      clipBehavior: Clip.antiAlias,
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(YfRadii.pill),
                        border: Border.all(
                          color: i == at ? p.accent : p.line,
                          width: i == at ? 4 : 1,
                        ),
                      ),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(YfRadii.pill)),
                      child: IgnorePointer(child: book.view(page)),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            YfIconButton(
              icon: Ph.arrowLeft,
              label: 'One place forward',
              onTap: at > 0 ? () => _move(at, at - 1) : null,
            ),
            Flexible(
              child: YfQuietButton(
                label: 'Take page ${at + 1} out',
                icon: Ph.trash,
                expand: false,
                onTap: order.length < 2 ? null : () => onOrder([...order]..removeAt(at)),
              ),
            ),
            YfIconButton(
              icon: Ph.arrowRight,
              label: 'One place back',
              onTap: at < order.length - 1 ? () => _move(at, at + 1) : null,
            ),
          ],
        ),
      ],
    );
  }
}
