import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'say.dart';
import 'sound_wave.dart';

/// What is recorded while the microphone is held, or listened to after a tap on it.
@immutable
class Recording {
  const Recording({
    this.time = Duration.zero,
    this.levels = const [],
    this.away = false,
    this.held = true,
  });
  final Duration time;

  /// The newest sound levels, 0 to 1.
  final List<double> levels;

  /// The finger slid far enough to throw it away.
  final bool away;

  /// A finger holds it, so it can be slid away.
  final bool held;
}

/// The one loud thing in the chat: write and press Enter, paste, hold the microphone, or open all other ways in.
class DropBox extends StatefulWidget {
  const DropBox({
    super.key,
    required this.controller,
    this.focus,
    this.hint = 'Drop anything',
    this.wide = false,
    required this.onDrop,
    this.onAdd,
    this.onPaste,
    this.onCopies,
    this.onVoice,
    this.onHold,
    this.onSlide,
    this.onRelease,
    this.recording,
    this.onContent,
  });

  final TextEditingController controller;
  final FocusNode? focus;
  final String hint;

  /// The computer's box: the arrow is always there, since a mouse has no Enter.
  final bool wide;

  /// Puts the text in the chat. False brings the text back into the box, so that nothing written is lost.
  final Future<bool> Function(String text) onDrop;
  final VoidCallback? onAdd;

  /// Pastes what was copied last, by the button or by the keys. Null hides the button.
  final VoidCallback? onPaste;

  /// Shows everything copied, after a long press on the paste button.
  final VoidCallback? onCopies;

  /// Listens to what shall be done. Another tap ends it.
  final VoidCallback? onVoice;
  final VoidCallback? onHold;

  /// Whether the held finger is far enough to the side to throw the recording away.
  final ValueChanged<bool>? onSlide;
  final VoidCallback? onRelease;
  final Recording? recording;

  /// A picture that the phone's keyboard puts in.
  final ValueChanged<KeyboardInsertedContent>? onContent;

  @override
  State<DropBox> createState() => _DropBoxState();
}

class _DropBoxState extends State<DropBox> {
  late final FocusNode _own = FocusNode();
  FocusNode get _focus => widget.focus ?? _own;

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  Future<void> _drop() async {
    final text = widget.controller.text;
    if (text.trim().isEmpty) return _focus.requestFocus();
    widget.controller.clear();
    HapticFeedback.selectionClick().ignore();
    if (await widget.onDrop(text) || !mounted) return;
    if (widget.controller.text.isEmpty) widget.controller.text = text;
  }

  /// Enter drops, Shift Enter begins a new line. While a keyboard for Japanese or Chinese puts a word together, Enter is
  /// its own.
  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final enter =
        e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!enter || e is KeyUpEvent || widget.controller.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) {
      _insert('\n');
    } else if (e is KeyDownEvent) {
      _drop().ignore();
    }
    return KeyEventResult.handled;
  }

  void _insert(String text) => insertText(widget.controller, text);

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final size = widget.wide ? 48.0 : 46.0;
    return Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(YfRadii.picture),
      ),
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final empty = widget.controller.text.trim().isEmpty;
          final recording = widget.recording;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 2,
            children: [
              if (recording == null)
                YfIconButton(
                  icon: Ph.plus,
                  label: 'Add something',
                  filled: true,
                  size: size,
                  onTap: widget.onAdd,
                ),
              Expanded(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: size),
                  child: recording != null ? _Records(recording) : _field(context),
                ),
              ),
              if (recording == null && widget.onPaste != null)
                _Held(
                  height: size,
                  icon: Ph.clipboardText,
                  label: 'Paste what you copied',
                  hint: widget.onCopies == null ? null : 'Hold for everything you copied',
                  onTap: widget.onPaste,
                  onHold: widget.onCopies,
                ),
              if (widget.onVoice != null && (empty || widget.wide))
                _Held(
                  height: size,
                  icon: Ph.microphone,
                  label: recording != null && !recording.held ? 'Done speaking' : 'Speak to yfme',
                  hint: widget.onHold == null
                      ? null
                      : 'Hold to record a voice note, let go to drop it',
                  on: recording != null,
                  onTap: widget.onVoice,
                  onHold: widget.onHold,
                  onSlide: widget.onSlide,
                  onRelease: widget.onRelease,
                ),
              if (recording == null && (widget.wide || !empty))
                YfIconButton(icon: Ph.arrowUp, label: 'Drop it', size: size, onTap: _drop),
            ],
          );
        },
      ),
    );
  }

  Widget _field(BuildContext context) {
    final p = context.yf;
    final style = YfType.body.copyWith(color: p.ink);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: Focus(
        onKeyEvent: _onKey,
        canRequestFocus: false,
        skipTraversal: true,
        child: Actions(
          actions: {if (widget.onPaste != null) PasteTextIntent: _Paste(widget.onPaste!)},
          child: Semantics(
            label: 'Write something',
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              minLines: 1,
              maxLines: 6,
              // A line break is Shift Enter, or pasted. The phone's own key drops.
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              onEditingComplete: () {},
              onSubmitted: (_) => _drop(),
              style: style,
              cursorColor: p.accent,
              contentInsertionConfiguration: widget.onContent == null
                  ? null
                  : ContentInsertionConfiguration(
                      allowedMimeTypes: const [
                        'image/png',
                        'image/jpeg',
                        'image/gif',
                        'image/webp',
                        'image/heic',
                      ],
                      onContentInserted: widget.onContent!,
                    ),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
                hintText: widget.hint,
                hintMaxLines: 1,
                hintStyle: style.copyWith(color: p.inkSoft),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Puts [text] where the cursor is, in place of what is marked.
void insertText(TextEditingController c, String text) {
  final v = c.value;
  final at = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
  c.value = TextEditingValue(
    text: v.text.replaceRange(at.start, at.end, text),
    selection: TextSelection.collapsed(offset: at.start + text.length),
  );
}

/// The keys for pasting do what the button does, since a field alone takes only text.
class _Paste extends Action<PasteTextIntent> {
  _Paste(this.paste);
  final VoidCallback paste;

  @override
  Object? invoke(PasteTextIntent intent) {
    paste();
    return null;
  }
}

/// A round button that does one thing when tapped and another when held.
class _Held extends StatelessWidget {
  const _Held({
    required this.height,
    required this.icon,
    required this.label,
    this.hint,
    this.on = false,
    this.onTap,
    this.onHold,
    this.onSlide,
    this.onRelease,
  });

  /// Of the box it stands in, so that it is in the middle beside the larger plus.
  final double height;
  final IconData icon;
  final String label;
  final String? hint;
  final bool on;
  final VoidCallback? onTap;
  final VoidCallback? onHold;
  final ValueChanged<bool>? onSlide;
  final VoidCallback? onRelease;

  /// Sooner than a long press elsewhere: nobody holds a microphone by accident.
  static const _after = Duration(milliseconds: 250);
  static const _far = 90.0;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        if (onHold != null)
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(
                  duration: _after,
                  supportedDevices: PointerDeviceKind.values.toSet(),
                ),
                (g) => g
                  ..onLongPressStart = ((_) {
                    HapticFeedback.mediumImpact().ignore();
                    onHold!();
                  })
                  ..onLongPressMoveUpdate = onSlide == null
                      ? null
                      : ((d) => onSlide!(d.offsetFromOrigin.dx < -_far))
                  ..onLongPressEnd = onRelease == null ? null : ((_) => onRelease!())
                  ..onLongPressCancel = null,
              ),
      },
      child: Semantics(
        hint: hint,
        child: YfPress(
          onTap: onTap,
          radius: YfRadii.card,
          label: label,
          color: on ? p.warnSoft : null,
          child: SizedBox(
            width: YfSize.minTap,
            height: height,
            child: Icon(icon, size: 21, color: on ? p.warn : p.ink),
          ),
        ),
      ),
    );
  }
}

/// How long it records, and how to be rid of it.
class _Records extends StatelessWidget {
  const _Records(this.recording);
  final Recording recording;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final r = recording;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: YfSpace.xs),
      child: Row(
        spacing: YfSpace.s,
        children: [
          YfLive(sayLength(r.time.inMilliseconds)),
          Expanded(
            child: r.away
                ? Text(
                    'Let go to throw it away',
                    maxLines: 2,
                    style: YfType.caption.copyWith(color: p.warn),
                  )
                : SoundWave(levels: r.levels),
          ),
          if (r.held && !r.away) ...[
            Icon(Ph.caretLeft, size: 14, color: p.inkSoft),
            Flexible(
              child: Text(
                'Slide away',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: YfType.caption.copyWith(color: p.inkSoft),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
