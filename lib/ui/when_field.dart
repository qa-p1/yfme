import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';

/// What the core read out of a sentence.
@immutable
class Understood {
  const Understood({this.text = '', this.at, this.every, this.timed = false});

  factory Understood.fromJson(Object? j, String written) {
    final m = object(j);
    return m.isEmpty
        ? Understood(text: written.trim())
        : Understood(
            text: str(m['text']),
            at: momentOr(m['at']),
            every: m['every'] as String?,
            timed: yes(m['timed']),
          );
  }

  /// The words without the time.
  final String text;
  final DateTime? at;
  final String? every;

  /// Whether a time of the day was written, not only a day.
  final bool timed;
}

/// Write it as you would say it, and see below what was understood.
class WhenField extends StatefulWidget {
  const WhenField({
    super.key,
    required this.controller,
    required this.read,
    required this.onRead,
    required this.title,
    required this.line,
    this.icon = Ph.bell,
    this.hint = 'dentist tomorrow at half nine',
    this.autofocus = false,
    this.onTap,
  });

  final TextEditingController controller;

  /// Asks the core what a sentence means: `ask(Ask('when', {'text': …}))`.
  final Future<Object?> Function(String text) read;

  /// After every letter, and once at the start.
  final ValueChanged<Understood> onRead;

  /// What the card below says: what it is, and when.
  final String title;
  final String line;
  final IconData icon;
  final String hint;
  final bool autofocus;

  /// The card below was tapped: pick the time by hand.
  final VoidCallback? onTap;

  @override
  State<WhenField> createState() => _WhenFieldState();
}

class _WhenFieldState extends State<WhenField> {
  String? _last;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_read);
    // Whoever listens may not change while the page is being built.
    scheduleMicrotask(_read);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    if (!mounted) return;
    final text = widget.controller.text;
    if (text == _last) return;
    _last = text;
    Object? answer;
    try {
      answer = text.trim().isEmpty ? null : await widget.read(text);
    } on Object {
      // Then it has no time, and the person can pick one.
    }
    // An answer to what stood there before is of no use.
    if (mounted && widget.controller.text == text) {
      widget.onRead(Understood.fromJson(answer, text));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final big = YfType.headline.copyWith(color: p.ink);
    final card = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: YfSpace.m,
      children: [
        YfBadge(widget.icon, size: 56, filled: true),
        Text(widget.title, style: YfType.display.copyWith(color: p.ink)),
        Text(widget.line, style: YfType.body.copyWith(color: p.inkSoft)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        YfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.m,
            children: [
              Text('Just write it', style: YfType.caption.copyWith(color: p.inkSoft)),
              Semantics(
                label: 'What, and when',
                child: TextField(
                  controller: widget.controller,
                  autofocus: widget.autofocus,
                  minLines: 1,
                  maxLines: 4,
                  style: big,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    hintText: widget.hint,
                    hintMaxLines: 2,
                    hintStyle: big.copyWith(color: p.inkSoft),
                    filled: false,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
            ],
          ),
        ),
        Icon(Ph.arrowDown, size: 20, color: p.accent),
        Semantics(
          liveRegion: true,
          child: YfCard(
            padding: const EdgeInsets.all(22),
            onTap: widget.onTap,
            child: SizedBox(width: double.infinity, child: card),
          ),
        ),
      ],
    );
  }
}
