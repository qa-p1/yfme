import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart' show DragToMoveArea;
import 'package:yf_kit/yf_kit.dart';

import '../core/live.dart';
import '../system/windows.dart';

/// The chat, small, over any app. The router gives it the chat's own list and box.
class PopupPage extends ConsumerWidget {
  const PopupPage({super.key, required this.things, required this.box});

  final Widget things;
  final Widget box;

  static const size = Size(390, 576);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = ref.watch(smallWindowProvider);
    final moving = ref.now((s) => s.moving);
    void close() {
      if (window != null) return window.hide().ignore();
      context.canPop() ? context.pop() : context.go('/chat');
    }

    void open(String address) =>
        window != null ? window.open(address).ignore() : context.go(address);

    final name = Align(
      alignment: AlignmentDirectional.centerStart,
      child: SizedBox(
        height: YfSize.minTap,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: YfWordmark('yfme', size: 20, live: moving),
        ),
      ),
    );
    final chat = Padding(
      padding: const EdgeInsets.all(YfSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Row(
            children: [
              Expanded(child: window == null ? name : DragToMoveArea(child: name)),
              YfIconButton(icon: Ph.magnifyingGlass, label: 'Search', onTap: () => open('/search')),
              YfIconButton(
                icon: Ph.arrowsOutSimple,
                label: 'Open yfme',
                onTap: () => open('/chat'),
              ),
              // Its window has no frame, so the way to close it by mouse is here.
              if (window != null) YfIconButton(icon: Ph.x, label: 'Close', onTap: close),
            ],
          ),
          Expanded(
            child: Semantics(
              label: 'Your chat',
              container: true,
              explicitChildNodes: true,
              child: things,
            ),
          ),
          box,
        ],
      ),
    );
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): close},
      child: Scaffold(
        body: window != null
            ? chat
            : SafeArea(
                child: LayoutBuilder(
                  builder: (context, space) => Align(
                    alignment: space.maxWidth < YfSize.wide
                        ? Alignment.center
                        : Alignment.bottomRight,
                    child: Padding(
                      padding: space.maxWidth < YfSize.wide
                          ? EdgeInsets.zero
                          : const EdgeInsets.only(right: YfSpace.xxl, bottom: 96),
                      child: ConstrainedBox(constraints: BoxConstraints.loose(size), child: chat),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
