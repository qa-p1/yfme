import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'amounts.dart';

/// Which of the two models hears what is said. What yfme does with the words is the same with both.
class EarChoice extends StatelessWidget {
  const EarChoice({
    super.key,
    required this.large,
    required this.small,
    required this.better,
    required this.onChanged,
  });

  final bool large;

  /// The jobs `speech` and `ear`.
  final JobState small;
  final JobState better;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      YfSegmented(
        values: const [false, true],
        labels: ['Small, ${sizeText(small.size)}', 'Large, ${sizeText(better.size)}'],
        value: large,
        onChanged: onChanged,
      ),
      Text(
        large
            ? 'Understands you also when you mumble, talk fast, or when it is loud. Best downloaded on Wi-Fi. '
                  'Until it is here, the small one works.'
            : 'Here in a moment and takes little room. Speak clearly, in a quiet place. You can change to the large '
                  'one in Settings.',
        style: YfType.body.copyWith(color: context.yf.inkSoft),
      ),
    ],
  );
}
