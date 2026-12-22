import 'package:material_ui/material_ui.dart' hide SearchBar;
import 'package:yf_kit/yf_kit.dart';

/// Where searching begins. Without a [controller] it is one large button that opens the search; with one, the field.
class SearchBar extends StatelessWidget {
  const SearchBar({
    super.key,
    this.hint = 'Search everything',
    this.onTap,
    this.end,
    this.controller,
    this.focus,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.icon = false,
    this.autofocus = true,
  });

  final String hint;
  final VoidCallback? onTap;

  /// What stands at the end of the button: an icon, or the keys that open it.
  final Widget? end;

  final TextEditingController? controller;
  final FocusNode? focus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;

  /// Whether the field begins with a magnifying glass. The button always does.
  final bool icon;
  final bool autofocus;

  static const _height = 52.0;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final glass = Icon(Ph.magnifyingGlass, size: 20, color: p.inkSoft);
    final field = controller;
    if (field == null) {
      return YfPress(
        onTap: onTap,
        color: p.surface,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _height),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: YfSpace.l),
            child: Row(
              spacing: YfSpace.cards,
              children: [
                glass,
                Expanded(
                  child: Text(
                    hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.body.copyWith(color: p.inkSoft),
                  ),
                ),
                ?end,
              ],
            ),
          ),
        ),
      );
    }
    return Container(
      constraints: const BoxConstraints(minHeight: _height),
      padding: const EdgeInsetsDirectional.only(start: YfSpace.blocks, end: YfSpace.xs),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(YfRadii.primary),
        border: Border.all(color: p.accent, width: 2),
      ),
      child: Row(
        spacing: YfSpace.s,
        children: [
          if (icon) glass,
          Expanded(
            child: TextField(
              controller: field,
              focusNode: focus,
              autofocus: autofocus,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              style: YfType.strong.copyWith(color: p.ink),
              cursorColor: p.accent,
              decoration: InputDecoration(
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: hint,
                hintStyle: YfType.body.copyWith(color: p.inkSoft),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: field,
            builder: (_, _) => field.text.isEmpty
                ? const SizedBox(width: YfSize.minTap)
                : YfIconButton(icon: Ph.x, label: 'Clear', onTap: onClear),
          ),
        ],
      ),
    );
  }
}

/// Keys that open something, as on the computer's search: `Ctrl K`.
class KeysPill extends StatelessWidget {
  const KeysPill(this.keys, {super.key});
  final String keys;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: YfPill(keys));
}
