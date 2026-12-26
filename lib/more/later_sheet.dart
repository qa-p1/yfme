import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../system/next_drop.dart';
import '../ui/say.dart';

/// A note to yourself that nobody can read before its day.
class LaterSheet extends ConsumerStatefulWidget {
  const LaterSheet({super.key, this.text = ''});

  /// What stands there already.
  final String text;

  @override
  ConsumerState<LaterSheet> createState() => _LaterSheetState();
}

class _LaterSheetState extends ConsumerState<LaterSheet> {
  late final _text = TextEditingController(text: widget.text);
  late DateTime _day = DateTime(Clock.now().year + 1);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _keep() async {
    final id = await ref.dropNext(
      Drop(
        kind: 'note',
        title: 'A note to you',
        text: _text.text.trim(),
        more: {'opens': _day.millisecondsSinceEpoch},
      ),
    );
    if (id == null || !mounted) return;
    Navigator.of(context).pop();
    showYfToast(context, 'It opens on ${sayDate(_day, year: true)}');
  }

  Future<void> _pick() async {
    final now = Clock.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final day = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: tomorrow,
      lastDate: DateTime(now.year + 50),
    );
    if (day != null && mounted) setState(() => _day = day);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final now = Clock.now();
    final month = DateTime(now.year, now.month + 1, now.day);
    final year = DateTime(now.year + 1);
    final birthday = DateTime(now.year + 1, now.month, now.day);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('For later', style: YfType.heading.copyWith(color: p.ink)),
        TextField(
          controller: _text,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          style: YfType.body.copyWith(color: p.ink),
          decoration: const InputDecoration(hintText: 'What do you want to tell yourself?'),
          onChanged: (_) => setState(() {}),
        ),
        YfChips<DateTime>(
          inCard: true,
          choices: [
            YfChoice(month, 'In a month'),
            YfChoice(year, 'On New Year'),
            YfChoice(birthday, 'In a year'),
          ],
          value: _day,
          onChanged: (d) => setState(() => _day = d),
        ),
        YfRow(
          icon: Ph.calendar,
          title: 'Opens on ${sayDate(_day, year: true)}',
          detail: 'Until then it is nowhere to be read, not in search either',
          onTap: _pick,
        ),
        YfPrimaryButton(
          label: 'Close it until then',
          icon: Ph.hourglass,
          onTap: _text.text.trim().isEmpty ? null : _keep,
        ),
      ],
    );
  }
}
