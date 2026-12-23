import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// The kit's slider with its name and number. With large letters these stand above it, because beside it they are cut.
class SliderRow extends StatelessWidget {
  const SliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.min = 0,
    this.max = 100,
    this.unit = '%',
  });

  final String label;
  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double min;
  final double max;
  final String unit;

  /// The kit has room for letters up to this much larger than usual.
  static const _fits = 1.15;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(100) <= 100 * _fits) {
      return YfSliderRow(
        label: label,
        value: value,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
        min: min,
        max: max,
        unit: unit,
      );
    }
    final p = context.yf;
    String say(double v) => '${v.round()}$unit';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Row(
            spacing: YfSpace.m,
            children: [
              Expanded(
                child: Text(label, style: YfType.strong.copyWith(color: p.ink)),
              ),
              Text(say(value), style: YfType.strong.copyWith(color: p.inkSoft)),
            ],
          ),
        ),
        SizedBox(
          height: YfSize.minTap,
          child: Semantics(
            label: label,
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              semanticFormatterCallback: say,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ),
      ],
    );
  }
}
