import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// In place of a thing that was removed, or that could not be read.
class NoThing extends StatelessWidget {
  const NoThing({super.key, this.problem, required this.onAgain, required this.onRemoved});

  /// Why it could not be read. Null: it is gone.
  final String? problem;
  final VoidCallback onAgain;
  final VoidCallback onRemoved;

  @override
  Widget build(BuildContext context) => YfEmpty(
    icon: problem == null ? Ph.trash : Ph.warning,
    title: problem == null ? 'It is not there any more' : 'It could not be read',
    detail: problem ?? 'It may lie in the Recycle bin, where things stay for 30 days.',
    action: YfQuietButton(
      label: problem == null ? 'Look in the bin' : 'Try again',
      onPage: true,
      expand: false,
      onTap: problem == null ? onRemoved : onAgain,
    ),
  );
}
