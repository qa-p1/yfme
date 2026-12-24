import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/night.dart';
import '../ui/no_thing.dart';
import '../ui/waiting.dart';
import 'contact.dart';
import 'draw.dart';
import 'file.dart';
import 'link.dart';
import 'note.dart';
import 'photo.dart';
import 'reel.dart';
import 'voice.dart';

/// Reads a thing and shows the page for its kind.
class ThingPage extends ConsumerStatefulWidget {
  const ThingPage({super.key, required this.thing, this.ms});

  final String thing;

  /// Where a video or a voice note begins to play.
  final int? ms;

  @override
  ConsumerState<ThingPage> createState() => _ThingPageState();
}

class _ThingPageState extends ConsumerState<ThingPage> {
  String _told = '';

  /// "Never opened" in searches and on Days hangs on this. Once is enough.
  void _opened(Thing t) {
    if (_told == t.id || t.yes('opened')) return;
    _told = t.id;
    final core = ref.read(coreProvider);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => core.run(SetField(t.id, 'opened', Clock.now().millisecondsSinceEpoch)).ignore(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(thingProvider(widget.thing));
    // While it is read, and when it changes, the page before stays.
    if (!t.hasValue && !t.hasError) return const YfPage(title: '', children: [Waiting()]);
    final got = t.value;
    if (got == null) {
      return YfPage(
        title: '',
        children: [
          NoThing(
            problem: t.hasError ? failureOf(t.error!).text : null,
            onAgain: () => ref.invalidate(thingProvider(widget.thing)),
            onRemoved: () => context.push('/history').ignore(),
          ),
        ],
      );
    }
    _opened(got);
    return pageFor(got, ms: widget.ms);
  }
}

/// A kind that this version does not know, from a newer yfme, shows as a file.
Widget pageFor(Thing t, {int? ms}) => switch (t.kind) {
  'reel' || 'video' => Night(
    child: ReelPage(thing: t.id, ms: ms),
  ),
  'photo' => Night(child: PhotoPage(thing: t.id)),
  'voice' || 'sound' => Night(
    child: VoicePage(thing: t.id, ms: ms),
  ),
  'link' => LinkPage(thing: t.id),
  'contact' => ContactPage(thing: t.id),
  'drawing' => DrawPage(thing: t.id),
  'text' ||
  'note' ||
  'list' ||
  'code' ||
  'sum' ||
  'event' ||
  'place' ||
  'clip' => NotePage(thing: t.id),
  _ => FilePage(thing: t.id),
};
