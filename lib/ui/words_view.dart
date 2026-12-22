import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'say.dart';

/// What is said in a sound or a film. The line that is heard now stands out and stays in sight; a tap on another one goes
/// there.
class WordsView extends StatefulWidget {
  const WordsView({
    super.key,
    required this.said,
    required this.at,
    this.onSeek,
    this.times = false,
    this.centred = false,
    this.shrink = false,
  });

  final List<Said> said;

  /// Where it plays. Null when nothing plays, and then all lines look the same.
  final Duration? at;
  final ValueChanged<Duration>? onSeek;

  /// Puts the time before every line.
  final bool times;
  final bool centred;

  /// As high as its lines, inside a page that scrolls.
  final bool shrink;

  @override
  State<WordsView> createState() => _WordsViewState();
}

class _WordsViewState extends State<WordsView> {
  final _scroll = ScrollController();
  final _current = GlobalKey();
  int _shown = -1;

  int get _line {
    final at = widget.at;
    return at == null ? -1 : widget.said.lastIndexWhere((s) => s.ms <= at.inMilliseconds);
  }

  @override
  void initState() {
    super.initState();
    _shown = _line;
  }

  @override
  void didUpdateWidget(WordsView old) {
    super.didUpdateWidget(old);
    final now = _line;
    if (now == _shown) return;
    _shown = now;
    if (now < 0 || widget.shrink) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(now));
  }

  void _follow(int line) {
    if (!mounted || !_scroll.hasClients) return;
    final at = _current.currentContext;
    if (at == null) {
      // Far from what is built. The lines are about the same height, so this comes near it.
      final all = _scroll.position.maxScrollExtent + _scroll.position.viewportDimension;
      _scroll.jumpTo(
        (all * line / widget.said.length).clamp(0, _scroll.position.maxScrollExtent).toDouble(),
      );
      return;
    }
    Scrollable.ensureVisible(
      at,
      alignment: .4,
      duration: context.yfCalm ? Duration.zero : YfMotion.standard,
      curve: YfMotion.curve,
    ).ignore();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    controller: widget.shrink ? null : _scroll,
    shrinkWrap: widget.shrink || widget.centred,
    physics: widget.shrink ? const NeverScrollableScrollPhysics() : null,
    padding: EdgeInsets.zero,
    itemCount: widget.said.length,
    itemBuilder: (context, i) {
      final p = context.yf;
      final s = widget.said[i];
      final (line, on) = (_line, i == _line);
      final style = widget.centred ? YfType.title.weight(430) : YfType.body;
      return Semantics(
        key: on ? _current : null,
        selected: line < 0 ? null : on,
        child: YfPress(
          onTap: widget.onSeek == null ? null : () => widget.onSeek!(Duration(milliseconds: s.ms)),
          radius: YfRadii.pill,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: YfSize.minTap),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisAlignment: widget.centred
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: YfSpace.m,
                children: [
                  if (widget.times)
                    SizedBox(
                      width: MediaQuery.textScalerOf(context).scale(44),
                      child: Text(
                        sayLength(s.ms),
                        style: YfType.numberSmall.copyWith(
                          color: on ? p.accentText : p.inkSoft,
                          height: style.height,
                        ),
                      ),
                    ),
                  Flexible(
                    child: Text(
                      s.text,
                      textAlign: widget.centred ? TextAlign.center : null,
                      style: style.copyWith(color: line < 0 || on ? p.ink : p.inkSoft),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
