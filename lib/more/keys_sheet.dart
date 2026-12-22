import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';

/// What the shortcuts of a computer do, by the names the core has for them.
const shortcutNames = {
  'popup': 'Open the chat',
  'picker': 'Paste anything',
  'shot': 'Screenshot to yfme',
};

/// The person's shortcuts. One they switched off is empty.
Map<String, String> shortcutsOf(CoreState s) => {
  for (final e in object(s.settings['shortcuts']).entries) e.key: str(e.value),
};

/// `Ctrl+Shift+V` as it stands on the keys.
String sayKeys(String keys) => keys.isEmpty ? 'None' : keys.replaceAll('+', ' ');

/// A key by the name the core reads, or null when it cannot be part of a shortcut.
String? keyName(LogicalKeyboardKey k, PhysicalKeyboardKey at) {
  final l = k.keyLabel;
  if (RegExp(r'^F([1-9]|1[0-9]|2[0-4])$').hasMatch(l)) return l;
  // With Shift a digit has another label, so the place of the key counts.
  final place = RegExp(r'^(?:Key ([A-Z])|Digit ([0-9]))$').firstMatch(at.debugName ?? '');
  if (RegExp(r'^[A-Za-z0-9]$').hasMatch(l)) return l.toUpperCase();
  if (place != null) return place[1] ?? place[2];
  return k == LogicalKeyboardKey.space ? 'Space' : null;
}

/// What is held down with [key], in the order people write it. Null without Ctrl, Alt or Cmd: a plain letter would be
/// taken from every other program.
String? keysOf(String key, HardwareKeyboard held, {required bool mac}) {
  final fKey = key.length > 1 && key.startsWith('F');
  if (!held.isControlPressed && !held.isAltPressed && !held.isMetaPressed && !fKey) return null;
  return [
    if (held.isControlPressed) 'Ctrl',
    if (held.isMetaPressed) mac ? 'Cmd' : 'Super',
    if (held.isAltPressed) 'Alt',
    if (held.isShiftPressed) 'Shift',
    key,
  ].join('+');
}

/// Changes one shortcut by pressing the new one.
Future<void> changeKeys(BuildContext context, String name) =>
    showYfSheet<void>(context, builder: (_) => KeysSheet(name: name));

class KeysSheet extends ConsumerStatefulWidget {
  const KeysSheet({super.key, required this.name});
  final String name;

  @override
  ConsumerState<KeysSheet> createState() => _KeysSheetState();
}

class _KeysSheetState extends ConsumerState<KeysSheet> {
  final _focus = FocusNode();
  String? _pressed;
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || _busy) return KeyEventResult.ignored;
    // These lead out of the sheet or to its buttons.
    if (e.logicalKey == LogicalKeyboardKey.escape || e.logicalKey == LogicalKeyboardKey.tab) {
      return KeyEventResult.ignored;
    }
    final key = keyName(e.logicalKey, e.physicalKey);
    if (key == null) return KeyEventResult.handled;
    final mac = ref.read(coreProvider).now.me.kind == DeviceKind.macos;
    final keys = keysOf(key, HardwareKeyboard.instance, mac: mac);
    final all = shortcutsOf(ref.read(coreProvider).now);
    final other = all.entries.where((x) => x.key != widget.name && x.value == keys).firstOrNull;
    setState(() {
      _pressed = other == null ? keys : null;
      _problem = keys == null
          ? 'Hold ${mac ? 'Cmd, Ctrl' : 'Ctrl'} or Alt as well'
          : other != null
          ? '${sayKeys(keys)} is “${shortcutNames[other.key]}” already'
          : null;
    });
    return KeyEventResult.handled;
  }

  Future<void> _use(String keys) async {
    final before = shortcutsOf(ref.read(coreProvider).now);
    setState(() => _busy = true);
    final set = await ref.run(Setting('shortcuts', {...before, widget.name: keys}));
    final answer = set == null ? null : await ref.run(const SetShortcuts());
    final bad = object(answer?['bad'])[widget.name];
    if (set != null && bad != null) {
      // The one that worked comes back.
      await ref.run(Setting('shortcuts', before));
      await ref.run(const SetShortcuts());
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (bad == null) return;
      _pressed = null;
      _problem = bad == 'taken'
          ? 'Another program uses ${sayKeys(keys)}. Try other keys.'
          : '${sayKeys(keys)} does not work here. Try other keys.';
    });
    if (answer == null || bad != null) return;
    Navigator.of(context).pop();
    if (keys.isNotEmpty && answer['works'] == false) {
      showYfToast(
        context,
        'Kept. This desktop gives no keys to programs, so set “yfme open ${widget.name}” in its own settings.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final now = ref.now((s) => shortcutsOf(s)[widget.name] ?? '');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(
          shortcutNames[widget.name] ?? widget.name,
          style: YfType.heading.copyWith(color: p.ink),
        ),
        Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _key,
          child: ListenableBuilder(
            listenable: _focus,
            builder: (context, _) => YfPress(
              label: 'Press the new keys. Now ${sayKeys(_pressed ?? now)}',
              radius: YfRadii.card,
              color: p.raised,
              onTap: _focus.requestFocus,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 112),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: YfSpace.s,
                  children: [
                    Text(
                      sayKeys(_pressed ?? now),
                      textAlign: TextAlign.center,
                      style: YfType.headline.copyWith(
                        color: _pressed == null ? p.inkSoft : p.accentText,
                      ),
                    ),
                    Text(
                      _focus.hasFocus ? 'Press the new keys' : 'Tap here, then press the new keys',
                      textAlign: TextAlign.center,
                      style: YfType.caption.copyWith(color: p.inkSoft),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_problem != null)
          Semantics(
            liveRegion: true,
            child: Text(_problem!, style: YfType.body.copyWith(color: p.warn)),
          ),
        YfPrimaryButton(
          label: 'Use these keys',
          busy: _busy,
          onTap: _pressed == null || _pressed == now ? null : () => _use(_pressed!),
        ),
        if (now.isNotEmpty)
          YfQuietButton(label: 'No shortcut', onTap: _busy ? null : () => _use('')),
      ],
    );
  }
}

/// The keys of a shortcut. A press changes them.
class KeyPill extends ConsumerWidget {
  const KeyPill(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final keys = sayKeys(ref.now((s) => shortcutsOf(s)[name] ?? ''));
    return YfPress(
      label: 'Change the keys, now $keys',
      radius: YfRadii.pill,
      onTap: () => changeKeys(context, name),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: YfSize.minTap, minWidth: YfSize.minTap),
        child: Center(
          widthFactor: 1,
          child: ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: p.raised,
                borderRadius: BorderRadius.circular(YfRadii.pill),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: YfSpace.xs),
                child: Text(keys, style: YfType.small.copyWith(color: p.ink)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
