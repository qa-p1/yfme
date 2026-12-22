import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../core/live.dart';
import '../../system/film.dart';
import '../../system/film_edits.dart';
import '../../system/passing.dart';
import '../../ui/amounts.dart';
import '../../ui/pen.dart';
import '../../ui/pen_canvas.dart';
import '../../ui/sound_wave.dart';
import '../../ui/thing_picture.dart';
import 'crop_box.dart';
import 'frame.dart';
import 'pens.dart';
import 'signature.dart';
import 'trim_bar.dart';

/// Lays a drawing over a video: a see-through picture of what is on a sheet. Tests put their own in its place.
final overPictureProvider = Provider<Future<List<int>> Function(PenSheet)>(
  (_) =>
      (s) => penPicture(s, paper: false),
);

/// Edits a video or a sound.
class FilmEdit extends ConsumerStatefulWidget {
  const FilmEdit({super.key, required this.thing, required this.file, this.tool, this.above});
  final Thing thing;
  final FileRef file;
  final String? tool;
  final Widget Function(bool changed)? above;

  @override
  ConsumerState<FilmEdit> createState() => _FilmEditState();
}

class _FilmEditState extends ConsumerState<FilmEdit> {
  late final bool _sound = !widget.file.mime.startsWith('video/');
  late final List<EditTool> _tools = _sound
      ? const [EditTool.trim]
      : const [
          EditTool.trim,
          EditTool.crop,
          EditTool.shrink,
          EditTool.type,
          EditTool.draw,
          EditTool.sign,
        ];
  late EditTool _tool = EditTool.of(widget.tool, _tools) ?? EditTool.trim;
  late final FilmPlayer _film = ref.read(filmProvider)();
  late final FilmEdits _edits = ref.read(filmEditsProvider);
  late final String _from = '${ref.read(coreProvider).file(widget.file.root, widget.file.name)}';

  VideoInfo? _info;
  AppFailure? _bad;
  List<String> _strip = const [];

  Duration _start = Duration.zero;
  Duration _end = Duration.zero;
  Rect _part = CropBox.all;

  /// How good it stays, in percent. Null for no change.
  double? _quality;
  FilmAs _as = FilmAs.video;
  final _sheet = PenSheet(color: hexOf(YfSwatch.brick.color));
  Placed? _placed;

  EditWork? _work;
  double _done = 0;

  Duration get _length => _info?.length ?? Duration(milliseconds: widget.file.ms ?? 0);
  double get _shape {
    final i = _info;
    if (i != null && i.hasPicture) return i.w / i.h;
    final (w, h) = (widget.file.w ?? 0, widget.file.h ?? 0);
    return w > 0 && h > 0 ? w / h : 9 / 16;
  }

  @override
  void initState() {
    super.initState();
    _end = _length;
    _film.now.addListener(_plays);
    _sheet.addListener(_drawnOn);
    if (_tool == EditTool.shrink) _quality = 70;
    _look().ignore();
  }

  @override
  void dispose() {
    _work?.stop().ignore();
    _film.now.removeListener(_plays);
    _film.close();
    _sheet.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    try {
      final info = await _edits.probe(_from);
      if (!mounted) return;
      setState(() {
        final whole = _end == _length;
        _info = info;
        if (whole || _end > info.length) _end = info.length;
        if (_start >= _end) _start = Duration.zero;
      });
      if (_sound) return;
      final strip = await _edits.strip(_from, info.length, FilmStrip.count);
      if (mounted) setState(() => _strip = strip);
    } on Object catch (e) {
      if (mounted && _info == null) setState(() => _bad = failureOf(e));
    }
  }

  void _drawnOn() => setState(() {});

  // ---- playing ----

  /// Only what stays is played, over and over.
  void _plays() {
    final n = _film.now.value;
    if (n.playing && n.at >= _end) _film.seek(_start).ignore();
    if (mounted) setState(() {});
  }

  Future<void> _tap() async {
    final n = _film.now.value;
    if (!n.open) return _film.open(Uri.parse(_from), from: _start);
    if (n.playing) return _film.pause();
    if (n.at < _start || n.at >= _end) await _film.seek(_start);
    await _film.play();
  }

  Future<void> _showAt(Duration at) async {
    final n = _film.now.value;
    if (!n.open) return _film.open(Uri.parse(_from), from: at, play: false);
    if (n.playing) await _film.pause();
    await _film.seek(at);
  }

  // ---- what is wanted ----

  bool get _trimmed => _start > Duration.zero || _end < _length;
  bool get _cropped => _part != CropBox.all;
  bool get _drawn => !_sheet.isEmpty || _placed != null;
  bool get _changed =>
      _trimmed || _cropped || _drawn || _as != FilmAs.video || (_quality ?? 100) < 100;

  int _linesOf(VideoInfo i) {
    final cut = VideoTools.cutOf(i, _cropped ? _part : null);
    final whole = cut == null ? i.lines : min(cut.$3, cut.$4);
    final q = _quality ?? 100;
    if (q >= 100 || whole <= 240) return whole;
    return (240 + (whole - 240) * q / 100).round() ~/ 2 * 2;
  }

  /// How large it will be, as far as that can be known before.
  int? _guess(VideoInfo i) {
    final length = _end - _start;
    if (_as == FilmAs.gif) return null;
    if (_as == FilmAs.sound) return VideoTools.soundSize(i, length: length);
    final lines = _linesOf(i);
    return lines < i.lines || _cropped || _drawn
        ? VideoTools.shrunkSize(i, lines: lines, length: length, part: _cropped ? _part : null)
        : VideoTools.trimmedSize(i, length);
  }

  void _put() {
    final placed = _placed;
    if (placed == null) return;
    for (final l in placed.lines(_shape)) {
      _sheet.add(l);
    }
    _placed = null;
  }

  void _use(EditTool t) => setState(() {
    if (_tool == EditTool.sign && t != EditTool.sign) _put();
    _tool = t;
    if (t == EditTool.shrink) _quality ??= 70;
  });

  VoidCallback? get _undo {
    if (_tool == EditTool.sign && _placed != null) return () => setState(() => _placed = null);
    if (const {EditTool.draw, EditTool.sign}.contains(_tool)) {
      return _sheet.canUndo ? () => setState(_sheet.undo) : null;
    }
    return switch (_tool) {
      EditTool.trim when _trimmed => () => setState(() {
        _start = Duration.zero;
        _end = _length;
      }),
      EditTool.crop when _cropped => () => setState(() => _part = CropBox.all),
      EditTool.shrink when _quality != null => () => setState(() => _quality = null),
      EditTool.type when _as != FilmAs.video => () => setState(() => _as = FilmAs.video),
      _ => null,
    };
  }

  // ---- saving ----

  Future<void> _save() async {
    final info = _info;
    if (info == null || _work != null) return;
    setState(_put);
    StreamSubscription<double>? steps;
    try {
      if (_film.now.value.playing) await _film.pause();
      String? over;
      if (!_sheet.isEmpty && _as != FilmAs.sound) {
        // It lies over what is left after the crop.
        final cut = VideoTools.cutOf(info, _cropped ? _part : null);
        final part = cut == null
            ? CropBox.all
            : Rect.fromLTWH(cut.$1 / info.w, cut.$2 / info.h, cut.$3 / info.w, cut.$4 / info.h);
        final on = PenSheet(
          shape: _shape * part.width / part.height,
          items: linesIn(_sheet.lines, part),
        );
        final png = await ref.read(overPictureProvider)(on);
        on.dispose();
        over = await ref.read(passingProvider).write(png, 'over.png');
      }
      if (!mounted) return;
      final work = _edits.make(
        _from,
        info,
        FilmWish(
          from: _start,
          to: _end,
          lines: _linesOf(info),
          part: _cropped ? _part : null,
          over: over,
          as: _as,
        ),
      );
      steps = work.steps.listen((x) => mounted ? setState(() => _done = x) : null);
      setState(() {
        _done = 0;
        _work = work;
      });
      final made = await work.done;
      if (!mounted || made == null) return;
      final kept = await keepMade(
        context,
        ref,
        widget.thing,
        (
          path: made.$1,
          name: nameLike(widget.file.name, made.$1),
          before: widget.file.size,
          size: made.$2,
        ),
        // Another sort of file is no newer version of a video.
        inPlace: _as == FilmAs.video && widget.thing.mains.length == 1,
      );
      if (kept && mounted) return _gone();
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      steps?.cancel().ignore();
      if (mounted) setState(() => _work = null);
    }
  }

  void _gone() {
    setState(() => _left = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop().ignore();
    });
  }

  bool _left = false;

  // ---- the page ----

  @override
  Widget build(BuildContext context) => EditFrame(
    stage: _stage(context),
    above: widget.above?.call(_changed),
    tools: _tools,
    tool: _tool,
    onTool: _use,
    panel: _bad == null ? _panel(context) : PanelText(_bad!.text),
    changed: _changed && !_left && _bad == null,
    onSave: () => _save().ignore(),
    onUndo: _undo,
    making: _work == null ? null : Making(part: _done, stop: () => _work?.stop().ignore()),
  );

  Widget _stage(BuildContext context) {
    final n = _film.now.value;
    final whole = _cropped || _drawn || !const {EditTool.trim, EditTool.type}.contains(_tool);
    final still = ThingPicture.of(widget.thing, radius: 0);
    final picture = _sound
        ? Center(child: Icon(Ph.waveform, size: 72, color: context.yf.accentText))
        : n.open
        ? Stack(
            fit: StackFit.expand,
            children: [still, _film.view(whole ? BoxFit.contain : BoxFit.cover)],
          )
        : still;
    final crop = CropBox(value: _part, onChanged: (r) => setState(() => _part = r));
    final drawn = ListenableBuilder(
      listenable: _sheet,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: SheetPainter(_sheet, _sheet.items.length)),
          if (_cropped) CustomPaint(painter: CropFrame(_part, context.yf, handles: false)),
        ],
      ),
    );
    final over = switch (_tool) {
      EditTool.crop => crop,
      EditTool.draw => HoldsPage(
        child: PenCanvas(
          sheet: _sheet,
          under: _cropped
              ? CustomPaint(painter: CropFrame(_part, context.yf, handles: false))
              : null,
          dots: false,
          fill: false,
          radius: 0,
          label: 'Draw on the video',
        ),
      ),
      EditTool.sign when _placed != null => Stack(
        fit: StackFit.expand,
        children: [
          drawn,
          PlaceBox(value: _placed!, shape: _shape, onChanged: (x) => setState(() => _placed = x)),
        ],
      ),
      _ when whole => drawn,
      _ => null,
    };
    final plays = !const {EditTool.crop, EditTool.draw}.contains(_tool) && _placed == null;
    return EditStage(
      shape: whole && !_sound ? _shape : null,
      over: over,
      extra: [
        if (plays)
          Positioned.fill(
            child: Semantics(
              button: true,
              label: n.playing ? 'Pause' : 'Play what stays',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _tap().ignore(),
                child: n.open && !n.playing ? const Center(child: PlaySign()) : null,
              ),
            ),
          ),
      ],
      child: picture,
    );
  }

  Widget _panel(BuildContext context) {
    final info = _info;
    switch (_tool) {
      case EditTool.crop:
        return const PanelText('Drag the corners of the picture');
      case EditTool.shrink:
        final guess = info == null ? null : _guess(info);
        final q = _quality ?? 100;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: YfSpace.m,
          children: [
            YfSliderRow(
              label: 'Quality',
              value: q,
              min: 10,
              onChanged: (x) => setState(() => _quality = x.roundToDouble()),
            ),
            PanelText(
              guess == null
                  ? 'It is ${sizeText(widget.file.size)} now'
                  : guess >= widget.file.size
                  ? 'It is ${sizeText(widget.file.size)} and stays that large'
                  : 'From ${sizeText(widget.file.size)} to about ${sizeText(guess)}',
            ),
          ],
        );
      case EditTool.type:
        void as(FilmAs x) => setState(() => _as = _as == x ? FilmAs.video : x);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: YfSpace.m,
          children: [
            PickRow(
              icon: Ph.gif,
              title: 'As a GIF',
              detail: _as == FilmAs.gif && _end - _start > const Duration(seconds: 15)
                  ? 'Trim it first. A long GIF is very large'
                  : null,
              on: _as == FilmAs.gif,
              onTap: () => as(FilmAs.gif),
            ),
            if (info == null || info.hasSound)
              PickRow(
                icon: Ph.musicNotes,
                title: 'Only the sound',
                detail: _as == FilmAs.sound && info != null
                    ? 'About ${sizeText(_guess(info)!)}'
                    : null,
                on: _as == FilmAs.sound,
                onTap: () => as(FilmAs.sound),
              ),
          ],
        );
      case EditTool.draw:
        return DrawPanel(sheet: _sheet);
      case EditTool.sign:
        return SignPanel(
          placed: _placed,
          onPlaced: (x) => setState(() => _placed = x.inside(_shape)),
        );
      default:
        break;
    }
    return TrimPanel(
      length: _length,
      from: _start,
      to: _end,
      at: _film.now.value.open ? _film.now.value.at : null,
      onChanged: (from, to, {show}) {
        setState(() {
          _start = from;
          _end = to;
        });
        if (show != null) _showAt(show).ignore();
      },
      child: _sound
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: YfSpace.s, vertical: 6),
              child: SoundWave(
                levels: listOf(
                  ref
                      .watch(askProvider(Ask('wave', {'thing': widget.thing.id, 'bars': 60})))
                      .value?['bars'],
                  real,
                ),
                height: 46,
              ),
            )
          : FilmStrip(_strip),
    );
  }
}
