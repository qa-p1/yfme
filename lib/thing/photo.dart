import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/passing.dart';
import '../system/paste.dart';
import '../system/plain_picture.dart';
import '../ui/say.dart';
import '../ui/thing_words.dart';
import '../ui/tool_tiles.dart';
import 'photo_facts.dart';
import 'photo_view.dart';

/// A picture with what was read from it. A swipe goes to the next one of the chat, a tap shows it on the whole screen.
class PhotoPage extends ConsumerStatefulWidget {
  const PhotoPage({super.key, required this.thing});

  final String thing;

  @override
  ConsumerState<PhotoPage> createState() => _PhotoPageState();
}

/// A picture of a thing. A thing can have many.
typedef _Shown = ({String thing, String root});

class _PhotoPageState extends ConsumerState<PhotoPage> {
  /// The one on the screen now. Null is the first of [PhotoPage.thing].
  _Shown? _now;
  PageController _pages = PageController();
  int _index = 0;

  bool _whole = false;
  bool _large = false;

  /// Marks all words, not only those that something was read from.
  bool _words = false;
  final _picked = <int>{};
  bool _making = false;

  @override
  void didUpdateWidget(PhotoPage old) {
    super.didUpdateWidget(old);
    if (old.thing != widget.thing) _show(null);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _show(_Shown? at) {
    _now = at;
    _large = false;
    _words = false;
    _picked.clear();
  }

  static List<FileRef> _pictures(Thing t) => [
    for (final f in t.mains)
      if (f.mime.startsWith('image/')) f,
  ];

  /// Every picture of the chat around the one that was opened, newest first, as far as it was read.
  List<(Thing, FileRef)> _around(Thing first) {
    var things = [first];
    if (first.kind == 'photo' && !first.yes('hidden') && !first.yes('removed')) {
      final newer = ref.watch(pageProvider(_newer(first)));
      final older = ref.watch(pageProvider(_older(first)));
      final all = [...newer.things.reversed, ...older.things];
      if (newer.ready && older.ready && all.any((t) => t.id == first.id)) things = all;
    }
    return [
      for (final t in things)
        for (final f in _pictures(t)) (t, f),
    ];
  }

  static Query _newer(Thing t) => Query(kinds: const {'photo'}, since: t.at, sort: 'old');
  static Query _older(Thing t) => Query(kinds: const {'photo'}, until: t.at);

  void _turned(List<(Thing, FileRef)> all, int i, Thing first) {
    final (t, f) = all[i];
    setState(() {
      _index = i;
      _show((thing: t.id, root: f.root));
    });
    if (i < 8) ref.read(pageProvider(_newer(first)).notifier).more().ignore();
    if (i > all.length - 8) ref.read(pageProvider(_older(first)).notifier).more().ignore();
  }

  void _go(int by) => _pages
      .animateToPage(_index + by, duration: YfMotion.standard, curve: YfMotion.curve)
      .ignore();

  Future<void> _copy(Thing t, List<Mark> marks) async {
    final text = _picked.isEmpty
        ? wordsIn(t)
        : [for (final i in _picked.toList()..sort()) marks[i].text].join('\n');
    await ref.read(pasteProvider).put({'text': text});
    if (mounted) {
      showYfToast(
        context,
        _picked.isEmpty ? 'All the text is copied' : 'Copied ${sayCount(_picked.length, 'line')}',
      );
    }
  }

  /// The photos as files that the core reads, in their order.
  Future<List<String>> _plain(CoreApi core, Thing t) async {
    final passing = ref.read(passingProvider);
    final all = <String>[];
    for (final f in t.mains) {
      final at = core.file(f.root, f.name);
      all.add(
        await ref.read(plainPictureProvider)(at, f) ??
            await passing.write(await passing.read(at), f.name),
      );
    }
    return all;
  }

  Future<void> _pdf(Thing t) async {
    setState(() => _making = true);
    try {
      final core = ref.read(coreProvider);
      final made = await core.ask(
        Ask('pdf', {
          'do': 'from_pictures',
          if (t.mains.any(PlainPicture.needs)) 'paths': await _plain(core, t) else 'things': [t.id],
        }),
      );
      if (!mounted) return;
      final name = t.title.isEmpty ? t.name.replaceFirst(RegExp(r'\.\w+$'), '') : t.title;
      final id = await ref.drop(
        Drop(
          hidden: t.yes('hidden'),
          files: [DropFile(path: str(made['path']), name: '$name.pdf', take: true)],
        ),
      );
      if (id == null || !mounted) return;
      showYfToast(
        context,
        'The PDF is in your chat',
        action: 'Open',
        onAction: () => context.push('/thing/$id').ignore(),
      );
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _making = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(thingProvider(widget.thing));
    final first = read.value;
    if (first == null) return const YfPage(title: '', children: []);
    final all = _around(first);
    if (all.isEmpty) {
      return YfPage(
        title: first.name,
        children: const [
          YfEmpty(
            icon: Ph.image,
            title: 'No picture in it',
            detail: 'Its file is gone, or is of a sort that yfme cannot show.',
          ),
        ],
      );
    }
    var at = all.indexWhere((x) => x.$1.id == _now?.thing && x.$2.root == _now?.root);
    if (at < 0) at = all.indexWhere((x) => x.$1.id == (_now?.thing ?? first.id));
    if (at < 0) at = _index.clamp(0, all.length - 1);
    if (at != _index) {
      // Newer ones came in before it. It keeps its place on the screen.
      _index = at;
      final before = _pages;
      WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
      _pages = PageController(initialPage: at);
    }
    final (t, file) = all[at];
    final marks = [
      for (final l in listOf(
        ref.watch(askProvider(Ask('boxes', {'thing': t.id}))).value?['lines'],
        object,
      ))
        ?Mark.of(l),
    ];
    final own = _pictures(t);
    // The words were read from its first picture.
    final read0 = own.firstOrNull?.root == file.root;
    final shown = _words ? marks : marksOf(t, marks);
    final several = own.length > 1 ? own.indexWhere((f) => f.root == file.root) + 1 : 0;

    final view = ScrollConfiguration(
      behavior: const AnyDrag(),
      child: PageView.builder(
        // A new controller starts a new list at its place, without a jump that could be seen.
        key: ObjectKey(_pages),
        controller: _pages,
        physics: _large ? const NeverScrollableScrollPhysics() : null,
        itemCount: all.length,
        onPageChanged: (i) => _turned(all, i, first),
        itemBuilder: (context, i) {
          final (one, f) = all[i];
          final here = i == at && read0;
          return PhotoView(
            key: ValueKey((one.id, f.root)),
            thing: one,
            file: f,
            // A large screen has room for all of it.
            whole: _whole || context.yfWide,
            marks: here ? shown : const [],
            picked: here && _words ? _picked : const {},
            onMark: _words
                ? (m) => setState(() => _picked.contains(m) ? _picked.remove(m) : _picked.add(m))
                : null,
            onTap: () => setState(() => _whole = !_whole),
            onZoom: (large) => setState(() => _large = large),
          );
        },
      ),
    );
    final picture = Stack(
      fit: StackFit.expand,
      children: [
        view,
        if (context.yfWide || _whole) ...[
          if (at > 0) _arrow(AlignmentDirectional.centerStart, Ph.caretLeft, 'Newer one', -1),
          if (at < all.length - 1)
            _arrow(AlignmentDirectional.centerEnd, Ph.caretRight, 'Older one', 1),
        ],
        PositionedDirectional(
          start: YfSpace.s,
          bottom: 0,
          child: Row(
            spacing: 6,
            children: [
              if (marks.isNotEmpty && read0)
                YfPress(
                  onTap: () => setState(() {
                    _words = !_words;
                    _picked.clear();
                  }),
                  radius: YfRadii.pill,
                  selected: _words,
                  child: SizedBox(
                    height: YfSize.minTap,
                    child: Align(
                      alignment: const Alignment(0, .7),
                      child: YfPill(
                        _words ? 'Tap the words you want' : 'Words found',
                        icon: Ph.textAa,
                        onPicture: true,
                      ),
                    ),
                  ),
                ),
              if (several > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: YfSpace.s),
                  child: YfPill('$several of ${own.length}', icon: Ph.images, onPicture: true),
                ),
            ],
          ),
        ),
      ],
    );
    return CallbackShortcuts(
      bindings: {
        if (at > 0) const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        if (at < all.length - 1) const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
        if (_whole)
          const SingleActivator(LogicalKeyboardKey.escape): () => setState(() => _whole = false),
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: !_whole,
          onPopInvokedWithResult: (gone, _) {
            if (!gone) setState(() => _whole = false);
          },
          child: _whole ? _alone(picture) : _page(context, t, marks, picture),
        ),
      ),
    );
  }

  Widget _arrow(AlignmentDirectional where, IconData icon, String label, int by) => Align(
    alignment: where,
    child: Padding(
      padding: const EdgeInsets.all(YfSpace.s),
      child: YfIconButton(
        icon: icon,
        label: label,
        color: context.yf.bg.withValues(alpha: .72),
        onTap: () => _go(by),
      ),
    ),
  );

  Widget _alone(Widget picture) => Scaffold(
    body: Stack(
      fit: StackFit.expand,
      children: [
        picture,
        SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: Padding(
              padding: const EdgeInsets.all(YfSpace.cards),
              child: YfIconButton(
                icon: Ph.x,
                label: 'Close',
                color: context.yf.bg.withValues(alpha: .72),
                onTap: () => setState(() => _whole = false),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _page(BuildContext context, Thing t, List<Mark> marks, Widget picture) {
    final words = wordsIn(t);
    final below = [
      if (PhotoFacts.any(t)) PhotoFacts(t),
      if (WarrantyRow.may(t)) WarrantyRow(t),
      ToolTiles([
        if (words.isNotEmpty)
          Tool(
            Ph.copy,
            _picked.isEmpty ? 'Copy text' : 'Copy ${sayCount(_picked.length, 'line')}',
            () => _copy(t, marks).ignore(),
          ),
        Tool(Ph.scissors, 'Edit', () => context.push('/edit/${t.id}').ignore()),
        Tool(Ph.filePdf, 'To PDF', () => _pdf(t).ignore(), busy: _making),
        Tool(Ph.shareNetwork, 'Share', () => context.push('/friend/${t.id}').ignore()),
      ]),
    ];
    final pinned = t.pinned;
    final bar = YfTopBar(
      title: t.name,
      actions: [
        YfIconButton(
          icon: pinned ? PhFill.pushPin : Ph.pushPin,
          label: pinned ? 'Unpin' : 'Pin',
          iconColor: pinned ? context.yf.accent : null,
          onTap: () => ref.run(SetField(t.id, 'pinned', pinned ? null : true)).ignore(),
        ),
        YfIconButton(
          icon: Ph.dotsThree,
          label: 'More',
          onTap: () => context.push('/hold/${t.id}').ignore(),
        ),
      ],
    );
    final framed = ClipRRect(borderRadius: BorderRadius.circular(YfRadii.picture), child: picture);
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < YfSize.wide) {
          return YfPage(
            children: [
              bar,
              SizedBox(height: 440, child: framed),
              ...below,
            ],
          );
        }
        return Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                spacing: YfSpace.blocks,
                children: [
                  bar,
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: YfSpace.xl,
                      children: [
                        Expanded(child: framed),
                        SizedBox(
                          width: 360,
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: YfSpace.blocks,
                              children: below,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
