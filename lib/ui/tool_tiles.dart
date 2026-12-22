import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// One thing to do with what is open.
@immutable
class Tool {
  const Tool(this.icon, this.label, this.onTap, {this.busy = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// It is being done. The tile waits.
  final bool busy;
}

/// What can be done with an open thing, as tiles side by side. With large text they stand in two lines.
class ToolTiles extends StatelessWidget {
  const ToolTiles(this.tools, {super.key});
  final List<Tool> tools;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.25;
    final columns = large && tools.length > 2 ? 2 : tools.length;
    return Column(
      spacing: YfSpace.s,
      children: [
        for (var row = 0; row < tools.length; row += columns)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: YfSpace.s,
              children: [
                for (final tool in tools.skip(row).take(columns))
                  Expanded(
                    child: YfPress(
                      onTap: tool.busy ? null : tool.onTap,
                      radius: YfRadii.primary,
                      color: p.surface,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 76),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: YfSpace.cards,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: 7,
                            children: [
                              SizedBox.square(
                                dimension: 24,
                                child: tool.busy
                                    ? CircularProgressIndicator(strokeWidth: 2.5, color: p.accent)
                                    : Icon(tool.icon, size: 24, color: p.ink),
                              ),
                              Text(
                                tool.label,
                                textAlign: TextAlign.center,
                                style: YfType.small.copyWith(color: p.ink),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
