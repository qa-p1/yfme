import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';

/// The parts of yfme in the sidebar, in the order of the pictures.
const _parts = [
  (Ph.chatCircle, 'Everything', '/chat'),
  (Ph.filmStrip, 'Reels and videos', '/library?tab=reels'),
  (Ph.image, 'Photos', '/library?tab=photos'),
  (Ph.file, 'Files', '/library?tab=files'),
  (Ph.link, 'Links', '/library?tab=links'),
  (Ph.clipboardText, 'Clipboard', '/clipboard'),
  (Ph.bell, 'Remember', '/remember'),
  (Ph.stack, 'Collections', '/collections'),
  (Ph.lightning, 'Rules', '/rules'),
];

/// The computer's frame: the sidebar with every part, how much is in it, and the devices. Narrower than 860, and on a
/// tablet, it shows only the page.
class DeskFrame extends ConsumerStatefulWidget {
  const DeskFrame({super.key, required this.at, required this.child});

  /// The address of the page inside.
  final Uri at;
  final Widget child;

  @override
  ConsumerState<DeskFrame> createState() => _DeskFrameState();
}

class _DeskFrameState extends ConsumerState<DeskFrame> {
  /// Holds the sidebar, to find its first and last button.
  final _side = FocusNode(debugLabel: 'sidebar', canRequestFocus: false, skipTraversal: true);

  @override
  void dispose() {
    _side.dispose();
    super.dispose();
  }

  Iterable<FocusNode> get _buttons => _side.traversalDescendants;

  /// Tab. A page with nothing to press would keep the keys for ever, so then the sidebar gets them.
  void _next() {
    final was = FocusManager.instance.primaryFocus;
    if (was == null || !was.nextFocus()) _buttons.firstOrNull?.requestFocus();
  }

  /// Shift Tab. From the top of a page it goes to the sidebar, and not around to the end of a list that has none.
  void _previous() {
    final was = FocusManager.instance.primaryFocus;
    final at = was?.context;
    if (was == null || at == null) return;
    final first =
        was is FocusScopeNode ||
        FocusTraversalGroup.of(at).findFirstFocus(was, ignoreCurrentFocus: true) == was;
    if (first && !_side.hasFocus && _buttons.isNotEmpty) return _buttons.last.requestFocus();
    was.previousFocus();
  }

  @override
  Widget build(BuildContext context) {
    final Widget child = widget.child;
    // Tablets have the menu behind the chat's button, and their whole width for the page.
    if (!ref.now((s) => s.me.computer)) {
      return Material(type: MaterialType.transparency, child: child);
    }
    return CallbackShortcuts(
      bindings: {
        for (final (ctrl, meta) in const [(true, false), (false, true)])
          SingleActivator(LogicalKeyboardKey.keyK, control: ctrl, meta: meta): () {
            if (widget.at.path != '/search') context.push('/search').ignore();
          },
        const SingleActivator(LogicalKeyboardKey.escape): _back,
      },
      child: Actions(
        actions: {
          NextFocusIntent: CallbackAction<NextFocusIntent>(onInvoke: (_) => _next()),
          PreviousFocusIntent: CallbackAction<PreviousFocusIntent>(onInvoke: (_) => _previous()),
        },
        child: _frame(context),
      ),
    );
  }

  /// Closes what lies on top: a sheet, what is open beside the chat, or a page that was opened from another one.
  static void _back() {
    final at = FocusManager.instance.primaryFocus?.context;
    if (at != null) Navigator.maybeOf(at)?.maybePop().ignore();
  }

  Widget _frame(BuildContext context) {
    final wide = context.yfWide;
    final moving = wide && ref.now((s) => s.moving);
    // The name in the sidebar stands outside of any page's Scaffold, and text needs a Material.
    return Material(
      type: MaterialType.transparency,
      child: YfShell(
        name: 'yfme',
        live: moving,
        // The kit's own items have no place for a number, so the footer holds the whole sidebar below the name.
        items: const [],
        index: -1,
        onSelect: (_) {},
        footer: wide
            ? Focus(
                focusNode: _side,
                child: DeskSidebar(at: widget.at),
              )
            : null,
        child: widget.child,
      ),
    );
  }
}

/// Every part of yfme with its number, the devices, and Settings.
class DeskSidebar extends ConsumerWidget {
  const DeskSidebar({super.key, required this.at});
  final Uri at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.now((s) => s.counts);
    final numbers = [
      counts.things,
      counts.of('reel') + counts.of('video'),
      counts.of('photo'),
      counts.of('file') + counts.of('folder'),
      counts.of('link'),
      0,
      counts.reminders,
      0,
      0,
    ];
    // What is left of the height below the name, so that the devices stand at the bottom.
    final room = MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).vertical - 122;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: max(0, room)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            spacing: YfSpace.xs,
            children: [
              for (final (i, (icon, label, to)) in _parts.indexed)
                _Item(
                  icon: icon,
                  label: label,
                  count: numbers[i],
                  selected: _isAt(Uri.parse(to)),
                  onTap: () => context.go(to),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: YfSpace.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: YfSpace.xs,
              children: [
                const _Devices(),
                _Item(
                  icon: Ph.gearSix,
                  label: 'Settings',
                  selected: _isAt(Uri.parse('/settings')),
                  onTap: () => context.go('/settings'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// A page below a part, like one collection, belongs to it.
  bool _isAt(Uri part) {
    final mine = part.pathSegments.first;
    if (at.pathSegments.isEmpty || at.pathSegments.first != mine) return false;
    return mine != 'library' ||
        (at.queryParameters['tab'] ?? 'reels') == part.queryParameters['tab'];
  }
}

class _Item extends StatelessWidget {
  const _Item({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count = 0,
  });

  final IconData icon;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final fg = selected ? p.onAccent : p.ink;
    // With large letters the name needs the whole line. The page itself says the number too.
    final room = MediaQuery.textScalerOf(context).scale(100) <= 115;
    return YfPress(
      onTap: onTap,
      radius: YfRadii.chip,
      selected: selected,
      color: selected ? p.accent : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: YfSpace.m + 2, vertical: YfSpace.m),
        child: Row(
          // Tight, so that "Reels and videos" and its number fit on one line.
          spacing: YfSpace.xs,
          children: [
            Icon(icon, size: 21, color: fg),
            const SizedBox(width: YfSpace.xs),
            Expanded(
              child: Text(label, style: YfType.strong.copyWith(color: fg)),
            ),
            if (count > 0 && room)
              Text(
                MaterialLocalizations.of(context).formatDecimal(count),
                style: YfType.caption.copyWith(color: fg.withValues(alpha: .85)),
              ),
          ],
        ),
      ),
    );
  }
}

/// The other devices, and whether they are there.
class _Devices extends ConsumerWidget {
  const _Devices();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final others = ref.now((s) => s.devices);
    final n = others.length + 1;
    return YfCard(
      onTap: () => context.go('/devices'),
      padding: const EdgeInsets.fromLTRB(14, YfSpace.m, 14, YfSpace.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.s,
        children: [
          Text(
            n == 1 ? 'Only this device' : '$n devices',
            style: YfType.strong.copyWith(color: p.ink),
          ),
          for (final d in others.take(6))
            Semantics(
              label: d.connected ? '${d.name}, connected' : '${d.name}, asleep',
              excludeSemantics: true,
              child: Row(
                spacing: YfSpace.s,
                children: [
                  Icon(_iconOf(d), size: 18, color: p.inkSoft),
                  Expanded(
                    child: Text(
                      d.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.caption.copyWith(color: p.inkSoft),
                    ),
                  ),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: d.connected ? p.accent : p.line,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static IconData _iconOf(Device d) => d.phone
      ? Ph.deviceMobile
      : d.home
      ? Ph.hardDrives
      : d.computer
      ? Ph.monitor
      : Ph.deviceTablet;
}
