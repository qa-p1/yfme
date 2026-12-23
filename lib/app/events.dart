import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/windows.dart';
import '../ui/night.dart';
import 'lock.dart';
import 'ring_page.dart';

/// Does what the core asks for on any page: a short message, a thing that another device opens here, a ring, the question
/// before two chats become one.
class CoreEvents extends ConsumerStatefulWidget {
  const CoreEvents({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<CoreEvents> createState() => _CoreEventsState();
}

class _CoreEventsState extends ConsumerState<CoreEvents> {
  StreamSubscription<CoreEvent>? _sub;
  bool _ringing = false;

  @override
  void initState() {
    super.initState();
    _sub = ref.read(coreProvider).events.listen(_on);
  }

  @override
  void dispose() {
    _sub?.cancel().ignore();
    super.dispose();
  }

  void _on(CoreEvent e) {
    // The page in front, below the navigator: sheets and pages need one above them.
    final page = widget.router.routerDelegate.navigatorKey.currentContext;
    if (!mounted || page == null) return;
    // The small windows of a computer hear the same. Only yfme's own does it.
    if (ref.read(smallWindowProvider) != null && e is! Toast) return;
    switch (e) {
      case Toast(:final text):
        showYfToast(context, text);
      case OpenThing(:final thing, :final ms):
        widget.router.push(
          Uri(
            pathSegments: ['', 'thing', thing],
            queryParameters: ms == null ? null : {'ms': '$ms'},
          ).toString(),
        );
      case RingRequest(:final from):
        _ring(page, from).ignore();
      // None of these was watched by anybody: at night, or because another device asked.
      case Printed(:final from, :final problem):
        showYfToast(
          context,
          problem == null
              ? 'Printed for $from'
              : problem == 'not_supported'
              ? 'It could not be printed for $from. This computer found no printer that takes it.'
              : 'It could not be printed for $from. ${AppFailure(problem).text}',
        );
      case BackedUp(:final problem?) when problem != 'stopped':
        showYfToast(
          context,
          'The backup did not work. ${AppFailure(problem).text}',
          action: 'Look',
          onAction: () => widget.router.push('/backup').ignore(),
        );
      case PairAsk():
        _ask(page, e).ignore();
      default:
        // The saver, notifications and the windows of a computer listen for the others themselves.
        break;
    }
  }

  Future<void> _ring(BuildContext page, String from) async {
    if (_ringing) return;
    _ringing = true;
    final loud = ref.read(loudProvider.notifier)..set(true);
    await Navigator.of(page, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => Night(child: RingPage(from: from)),
      ),
    );
    _ringing = false;
    if (mounted) loud.set(false);
  }

  Future<void> _ask(BuildContext page, PairAsk e) async {
    final together = await showYfSheet<bool>(page, builder: (_) => TogetherSheet(ask: e));
    if (mounted) await ref.run(AnswerJoin(together ?? false));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// "Put both chats together?" Closing it means no.
class TogetherSheet extends StatelessWidget {
  const TogetherSheet({super.key, required this.ask});
  final PairAsk ask;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    String things(int n) =>
        n == 1 ? '1 thing' : '${MaterialLocalizations.of(context).formatDecimal(n)} things';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Put both chats together?', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          '${ask.name} has ${things(ask.theirs)}, this device has ${things(ask.ours)}. '
          'Together they are one chat on both. Nothing is lost.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        YfPrimaryButton(
          label: 'Put them together',
          icon: Ph.stack,
          onTap: () => Navigator.of(context).pop(true),
        ),
        YfQuietButton(label: 'Not now', onTap: () => Navigator.of(context).pop(false)),
      ],
    );
  }
}
