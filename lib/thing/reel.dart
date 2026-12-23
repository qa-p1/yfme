import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/film.dart';
import '../system/sound.dart';
import '../ui/kind.dart';
import '../ui/fit_pill.dart';
import '../ui/thing_picture.dart';
import '../ui/tool_tiles.dart';
import '../ui/words_view.dart';
import 'reel/found.dart';
import 'reel/stage.dart';
import 'saving.dart';
import 'translate.dart';
import 'why.dart';

/// A reel or a video: it plays here without internet, over and over, with what was found and said in it.
class ReelPage extends ConsumerStatefulWidget {
  const ReelPage({super.key, required this.thing, this.ms});

  final String thing;

  /// Where it begins to play. Without it, it waits for the tap.
  final int? ms;

  @override
  ConsumerState<ReelPage> createState() => _ReelPageState();
}

class _ReelPageState extends ConsumerState<ReelPage> {
  late final CoreApi _core = ref.read(coreProvider);
  late final SoundPlayer _sound = ref.read(soundProvider);
  late FilmPlayer _player = ref.read(filmProvider)()..now.addListener(_tell);
  bool _whole = false;
  bool _played = false;
  Object? _tab;
  String? _to;

  /// Which one, when a post had several.
  int _n = 0;

  /// The thing it shows, for when the page goes.
  Thing? _t;

  @override
  void initState() {
    super.initState();
    _core;
    _sound;
    _player;
  }

  @override
  void didUpdateWidget(ReelPage old) {
    super.didUpdateWidget(old);
    if (old.thing != widget.thing) {
      _leave();
      _player = ref.read(filmProvider)()..now.addListener(_tell);
      _tab = _to = null;
      _n = 0;
      _began = false;
    } else if (old.ms != widget.ms) {
      _began = false;
    }
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }

  /// Remembers where it was stopped, and gives the player back.
  void _leave() {
    _remember();
    if (_played) _core.run(const Playing(false)).ignore();
    _played = false;
    _player.now.removeListener(_tell);
    _player.close();
  }

  void _remember() {
    final (now, t) = (_player.now.value, _t);
    if (!now.open || t == null || now.failed || _n > 0) return;
    if (whole(t.f['played']) != now.at.inMilliseconds) {
      _core.run(SetField(t.id, 'played', now.at.inMilliseconds)).ignore();
    }
  }

  /// While something plays the core does no heavy work.
  void _tell() {
    final on = _player.now.value.playing;
    if (on == _played) return;
    _played = on;
    _core.run(Playing(on)).ignore();
  }

  bool _began = false;

  Uri _address(FileRef f) => _core.file(f.root, f.name);

  /// Where it goes on when it is played: where it was stopped, but for its very end.
  Duration _start(Thing t, FileRef f) {
    final at = _n > 0 ? 0 : whole(t.f['played']);
    return Duration(milliseconds: f.ms != null && at > f.ms! - 500 ? 0 : at);
  }

  void _from(Thing t, FileRef f, Duration at) {
    _sound.pause().ignore();
    if (_player.now.value.open && !_player.now.value.failed) {
      _player.seek(at).ignore();
      _player.play().ignore();
    } else {
      _player.open(_address(f), from: at).ignore();
    }
  }

  void _turn(Thing t, FileRef f) {
    final now = _player.now.value;
    if (now.playing) {
      _player.pause().ignore();
      _remember();
    } else if (now.open && !now.failed) {
      _sound.pause().ignore();
      _player.play().ignore();
    } else {
      _from(t, f, _start(t, f));
    }
  }

  void _show(Thing t, int n) {
    _remember();
    _leave();
    setState(() {
      _n = n;
      _player = ref.read(filmProvider)()..now.addListener(_tell);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(thingProvider(widget.thing)).value;
    if (t == null) return const YfPage(title: '', children: []);
    _t = t;
    final files = t.mains.toList();
    if (files.isEmpty) return _bare(context, t);
    final file = files[_n.clamp(0, files.length - 1)];
    if (widget.ms != null && !_began) {
      _began = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _from(t, file, Duration(milliseconds: widget.ms!));
      });
    }
    return ValueListenableBuilder(
      valueListenable: _player.now,
      builder: (context, now, _) => _page(context, t, files, file, now),
    );
  }

  Widget _page(BuildContext context, Thing t, List<FileRef> files, FileRef file, FilmNow now) {
    final film = !file.mime.startsWith('image/');
    final at = now.open ? now.at : _start(t, file);
    final stage = film
        ? FilmStage(
            t: t,
            file: file,
            player: _player,
            now: now,
            at: at,
            whole: _whole,
            onPlay: () => _turn(t, file),
            onSeek: (to) => now.open ? _player.seek(to).ignore() : _from(t, file, to),
            onWhole: () => setState(() => _whole = !_whole),
            pills: [
              if (now.failed)
                const YfPill('It cannot be played', icon: Ph.warning, onPicture: true)
              else if (t.isHere)
                const YfPill('Plays offline', icon: Ph.check, onPicture: true)
              else
                const YfPill('Plays as it comes', icon: Ph.arrowDown, onPicture: true),
            ],
          )
        : ThingPicture(file, kind: 'photo', radius: 0, fit: BoxFit.contain, color: context.yf.bg);
    final top = _Top(t, files: files, n: _n, onTurn: (n) => _show(t, n));
    final keys = {
      const SingleActivator(LogicalKeyboardKey.space): () => _turn(t, file),
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(t, file, -5),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(t, file, 5),
      const SingleActivator(LogicalKeyboardKey.keyF): () => setState(() => _whole = !_whole),
      if (_whole)
        const SingleActivator(LogicalKeyboardKey.escape): () => setState(() => _whole = false),
    };
    return CallbackShortcuts(
      bindings: film ? keys : const {},
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: !_whole,
          onPopInvokedWithResult: (gone, _) {
            if (!gone) setState(() => _whole = false);
          },
          child: Scaffold(
            body: _whole
                ? SafeArea(child: stage)
                : LayoutBuilder(
                    builder: (context, box) => box.maxWidth >= YfSize.wide
                        ? _wide(context, t, file, now, at, stage, top)
                        : _tall(context, t, file, now, at, stage, top, box),
                  ),
          ),
        ),
      ),
    );
  }

  void _step(Thing t, FileRef f, int seconds) {
    final now = _player.now.value;
    if (!now.open) return;
    final to = now.at + Duration(seconds: seconds);
    _player
        .seek(
          to < Duration.zero
              ? Duration.zero
              : now.length > Duration.zero && to > now.length
              ? now.length
              : to,
        )
        .ignore();
  }

  Widget _tall(
    BuildContext context,
    Thing t,
    FileRef file,
    FilmNow now,
    Duration at,
    Widget stage,
    Widget top,
    BoxConstraints box,
  ) {
    final above = MediaQuery.paddingOf(context).top;
    // As on the picture, but never so high that nothing of the words is seen.
    final shape = now.shape ?? file.shape ?? .7;
    final high = (box.maxWidth / shape)
        .clamp(220, 520)
        .toDouble()
        .clamp(0, (box.maxHeight * .64).clamp(220, 520));
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: high + above,
            child: Stack(
              fit: StackFit.expand,
              children: [
                stage,
                Positioned(top: above > 0 ? above + 4 : 16, left: 12, right: 12, child: top),
              ],
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, YfSpace.blocks, 20, YfSpace.xxl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: YfSpace.blocks,
                    children: _below(context, t, file, now, at),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _wide(
    BuildContext context,
    Thing t,
    FileRef file,
    FilmNow now,
    Duration at,
    Widget stage,
    Widget top,
  ) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.xl,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(YfRadii.picture),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  stage,
                  Positioned(top: 12, left: 12, right: 12, child: top),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: YfSpace.blocks,
                children: _below(context, t, file, now, at),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// Only a link: nothing is saved yet, or it could not be.
  Widget _bare(BuildContext context, Thing t) => YfPage(
    title: t.title.isNotEmpty ? t.title : 'From ${t.link?.host ?? 'a link'}',
    actions: [
      YfIconButton(
        icon: Ph.dotsThree,
        label: 'More',
        onTap: () => context.push('/hold/${t.id}').ignore(),
      ),
    ],
    children: [
      if (SaveNotice.on(t))
        SaveNotice(t)
      else
        const YfEmpty(
          icon: Ph.filmStrip,
          title: 'No video in it',
          detail: 'Its file is gone. The link and your note are still here.',
        ),
      _About(t),
      WhyCard(t),
      if ((t.link?.caption ?? '').isNotEmpty) _words(t.link!.caption),
      _tools(context, t, null),
    ],
  );

  Widget _words(String text) => YfCard(
    child: SelectableText(
      inLanguage(ref, text, _to),
      style: YfType.body.copyWith(color: context.yf.ink),
    ),
  );

  List<Widget> _below(BuildContext context, Thing t, FileRef file, FilmNow now, Duration at) {
    final p = context.yf;
    final found = foundIn(t);
    final caption = (t.link?.caption ?? '').trim().isNotEmpty
        ? t.link!.caption.trim()
        : t.words.trim();
    final tabs = <Object, String>{
      for (final k in FoundKind.values)
        if (found[k] != null) k: nameOfFound(k),
      if (t.said.isNotEmpty) 'words': 'Words',
      if (caption.isNotEmpty) 'caption': 'Caption',
    };
    final tab = tabs.containsKey(_tab) ? _tab! : tabs.keys.firstOrNull;
    void seek(Duration to) => _from(t, file, to);
    return [
      if (SaveNotice.on(t)) SaveNotice(t),
      Semantics(
        header: true,
        child: Text(t.name, style: YfType.heading.copyWith(color: p.ink)),
      ),
      if (_About.any(t)) _About(t),
      WhyCard(t),
      if (tabs.length > 1)
        YfSegmented<Object>(
          values: tabs.keys.toList(),
          labels: tabs.values.toList(),
          value: tab!,
          onChanged: (x) => setState(() => _tab = x),
        ),
      if (tab is FoundKind)
        FoundCard(t, tab, found[tab]!, onSeek: seek)
      else if (tab == 'words')
        YfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.s,
            children: [
              WordsView(
                said: [for (final s in t.said) Said(ms: s.ms, text: inLanguage(ref, s.text, _to))],
                at: now.open ? at : null,
                times: true,
                shrink: true,
                onSeek: seek,
              ),
              _translate(t.said.first.text),
            ],
          ),
        )
      else if (tab == 'caption')
        YfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.m,
            children: [
              SelectableText(
                inLanguage(ref, caption, _to),
                style: YfType.body.copyWith(color: p.ink),
              ),
              _translate(caption),
            ],
          ),
        ),
      if (now.failed)
        Text(
          'It cannot be played here. Get it from another device, or open it in another app.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
      _tools(context, t, file),
    ];
  }

  Widget _translate(String sample) =>
      TranslateButton(to: _to, sample: sample, onPick: (to) => setState(() => _to = to));

  Widget _tools(BuildContext context, Thing t, FileRef? file) {
    // On a phone it goes on at a computer, on a computer at the phone.
    final (me, others) = ref.now((s) => (s.me, [...s.devices]));
    final there =
        others.where((d) => me.computer ? !d.computer : d.computer && d.hasScreen).toList()
          ..sort((a, b) => (b.connected ? 1 : 0) - (a.connected ? 1 : 0));
    final to = there.firstOrNull;
    return ToolTiles([
      if (file != null)
        Tool(Ph.shareNetwork, 'Share', () => context.push('/friend/${t.id}').ignore()),
      if (to != null)
        Tool(
          to.computer ? Ph.monitorArrowUp : Ph.deviceMobile,
          to.computer
              ? 'Open on PC'
              : to.phone
              ? 'Open on phone'
              : 'Open on tablet',
          () => _openOn(t, to).ignore(),
        ),
      if (file != null) Tool(Ph.scissors, 'Edit', () => context.push('/edit/${t.id}').ignore()),
      if ((t.link?.url ?? '').isNotEmpty)
        Tool(Ph.arrowSquareOut, 'Original', () => openOriginal(context, ref, t).ignore()),
    ]);
  }

  Future<void> _openOn(Thing t, Device d) async {
    final now = _player.now.value;
    final ms = now.open ? now.at.inMilliseconds : whole(t.f['played']);
    final done = await ref.run(DoOn(d.id, {'t': 'open', 'thing': t.id, if (ms > 0) 'ms': ms}));
    if (done == null || !mounted) return;
    _player.pause().ignore();
    showYfToast(context, 'It goes on at ${d.name}');
  }
}

/// Back, pin and more, over the picture. With several in one post, the way through them.
class _Top extends ConsumerWidget {
  const _Top(this.t, {required this.files, required this.n, required this.onTurn});
  final Thing t;
  final List<FileRef> files;
  final int n;
  final ValueChanged<int> onTurn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = context.yf.bg.withValues(alpha: .7);
    Widget button(IconData icon, String label, VoidCallback? onTap, {Color? color}) =>
        YfIconButton(icon: icon, label: label, color: glass, iconColor: color, onTap: onTap);
    return Row(
      spacing: 6,
      children: [
        if (Navigator.of(context).canPop())
          button(Ph.arrowLeft, 'Back', () => Navigator.of(context).maybePop()),
        if (files.length > 1) ...[
          button(Ph.caretLeft, 'The one before', n > 0 ? () => onTurn(n - 1) : null),
          YfPill('${n + 1} of ${files.length}', onPicture: true),
          button(Ph.caretRight, 'The next one', n < files.length - 1 ? () => onTurn(n + 1) : null),
        ],
        const Spacer(),
        button(
          t.pinned ? PhFill.pushPin : Ph.pushPin,
          t.pinned ? 'Unpin' : 'Pin',
          () => ref.run(SetField(t.id, 'pinned', t.pinned ? null : true)).ignore(),
          color: t.pinned ? context.yf.accent : null,
        ),
        button(Ph.dotsThree, 'More', () => context.push('/hold/${t.id}').ignore()),
      ],
    );
  }
}

/// Who made it, and the name of its sound.
class _About extends StatelessWidget {
  const _About(this.t);
  final Thing t;

  static bool any(Thing t) =>
      (t.link?.creator ?? '').isNotEmpty || (t.link?.sound ?? '').isNotEmpty;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      if ((t.link?.creator ?? '').isNotEmpty) FitPill(t.link!.creator, icon: Ph.user),
      if ((t.link?.sound ?? '').isNotEmpty) FitPill(t.link!.sound, icon: Ph.musicNote),
    ],
  );
}
