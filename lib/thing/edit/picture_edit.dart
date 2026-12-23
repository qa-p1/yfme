import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../core/live.dart';
import '../../system/plain_picture.dart';
import '../../ui/amounts.dart';
import '../../ui/pen.dart';
import '../../ui/pen_canvas.dart';
import '../../ui/pictures.dart';
import '../../ui/slider_row.dart';
import '../../ui/thing_picture.dart';
import 'crop_box.dart';
import 'frame.dart';
import 'pens.dart';
import 'signature.dart';

/// What the core made of the steps so far.
typedef _Shown = ({String path, int size, int w, int h});

/// Edits a picture. Every change is a step that the core does to the original, one after the other, so nothing gets
/// worse by editing twice.
class PictureEdit extends ConsumerStatefulWidget {
  const PictureEdit({
    super.key,
    required this.thing,
    required this.file,
    required this.index,
    this.tool,
    this.above,
  });
  final Thing thing;
  final FileRef file;

  /// Which of the thing's files it is.
  final int index;
  final String? tool;
  final Widget Function(bool changed)? above;

  @override
  ConsumerState<PictureEdit> createState() => _PictureEditState();
}

class _PictureEditState extends ConsumerState<PictureEdit> {
  static const _tools = [
    EditTool.crop,
    EditTool.blur,
    EditTool.draw,
    EditTool.shrink,
    EditTool.type,
    EditTool.sign,
  ];
  static const _types = {
    'jpeg': ('JPEG', 'Small, for photos'),
    'png': ('PNG', 'Large, and exact'),
    'webp': ('WebP', 'Small, for the web'),
  };

  late EditTool _tool = EditTool.of(widget.tool, _tools) ?? EditTool.crop;
  final _steps = <Map<String, Object?>>[];

  /// Not a step yet, because it is still being moved.
  Rect _part = CropBox.all;
  Rect? _blur;

  /// The frame for blurring was touched. Until then it only shows where one could be.
  bool _moved = false;
  double _lean = 0;
  Placed? _placed;
  final _sheet = PenSheet(color: hexOf(YfSwatch.brick.color));

  double? _quality;
  String? _type;

  /// The picture with all steps. Null is the original.
  _Shown? _now;
  int _asked = 0;
  bool _busy = false;

  /// How large it would be, for the quality and the sort that are chosen now.
  _Shown? _sized;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    _sheet.addListener(_drawnOn);
    _ready(_tool);
  }

  @override
  void dispose() {
    _wait?.cancel();
    _sheet.dispose();
    super.dispose();
  }

  void _drawnOn() => setState(() {});

  double get _shape {
    final (w, h) = (_now?.w ?? widget.file.w ?? 0, _now?.h ?? widget.file.h ?? 0);
    return w > 0 && h > 0 ? w / h : 1;
  }

  /// A PNG may be see-through in places, and stays one.
  String get _own => switch (widget.file.mime) {
    'image/png' || 'image/gif' => 'png',
    'image/webp' => 'webp',
    _ => 'jpeg',
  };
  String get _as => _type ?? _own;

  /// The photo of an iPhone in a kind that the core reads. Made once.
  late final Future<String?> _plain = ref.read(plainPictureProvider)(
    ref.read(coreProvider).file(widget.file.root, widget.file.name),
    widget.file,
  );

  Future<_Shown> _make({List<Map<String, Object?>> more = const [], int quality = 88}) async {
    final plain = await _plain;
    final m = await ref
        .read(coreProvider)
        .ask(
          Ask('edit_picture', {
            'thing': widget.thing.id,
            'path': ?plain,
            'file': widget.index,
            'steps': [..._steps, ...more],
            'type': _as,
            'quality': quality,
          }),
        );
    return (path: str(m['path']), size: whole(m['size']), w: whole(m['w']), h: whole(m['h']));
  }

  // ---- steps ----

  /// What the tool in use has not handed over yet.
  List<Map<String, Object?>> get _open {
    final drawn = [..._sheet.lines, ...?_placed?.lines(_shape)];
    return [
      if (_lean != 0) {'do': 'straighten', 'degrees': _lean},
      if (_part != CropBox.all) {'do': 'crop', ..._box(_part)},
      if (_blur case final r? when _moved) {'do': 'blur', ..._box(r)},
      if (drawn.isNotEmpty)
        {
          'do': 'draw',
          'lines': [for (final l in drawn) l.toJson()],
        },
    ];
  }

  static Map<String, Object?> _box(Rect r) => {
    'x': r.left,
    'y': r.top,
    'w': r.width,
    'h': r.height,
  };

  bool get _changed =>
      _steps.isNotEmpty ||
      _open.isNotEmpty ||
      (_quality ?? 100) < 100 ||
      (_type != null && _type != _own);

  void _drop() {
    _part = CropBox.all;
    _blur = null;
    _moved = false;
    _lean = 0;
    _placed = null;
    while (_sheet.canUndo) {
      _sheet.undo();
    }
  }

  /// Does [steps] and shows the picture with them. They are taken back when that fails.
  Future<void> _do(List<Map<String, Object?>> steps) async {
    if (steps.isEmpty) return;
    final n = ++_asked;
    setState(() {
      _steps.addAll(steps);
      _busy = true;
    });
    try {
      final now = await _make(
        more: const [
          {'do': 'size', 'most': 1600},
        ],
      );
      if (!mounted || n != _asked) return;
      setState(() {
        _now = now;
        _busy = false;
        _drop();
      });
    } on Object catch (e) {
      if (!mounted || n != _asked) return;
      setState(() {
        _steps.removeRange(_steps.length - steps.length, _steps.length);
        _busy = false;
      });
      showFailure(context, e);
    }
  }

  Future<void> _back() async {
    if (_open.isNotEmpty) {
      return setState(() {
        if (_sheet.canUndo && _placed == null) {
          _sheet.undo();
        } else {
          _drop();
        }
      });
    }
    if (_steps.isEmpty) return;
    final last = _steps.removeLast();
    if (_steps.isEmpty) return setState(() => _now = null);
    final n = ++_asked;
    setState(() => _busy = true);
    try {
      final now = await _make(
        more: const [
          {'do': 'size', 'most': 1600},
        ],
      );
      if (mounted && n == _asked) setState(() => _now = now);
    } on Object catch (e) {
      _steps.add(last);
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted && n == _asked) setState(() => _busy = false);
    }
  }

  void _ready(EditTool t) {
    if (t == EditTool.blur) _blur ??= const Rect.fromLTWH(.3, .35, .4, .2);
    if (t == EditTool.shrink) _quality ??= 70;
    if (t == EditTool.shrink || t == EditTool.type) _size();
  }

  Future<void> _use(EditTool t) async {
    if (t == _tool || _busy) return;
    await _do(_open);
    if (!mounted) return;
    setState(() {
      _tool = t;
      _ready(t);
    });
  }

  // ---- sizes ----

  (int, List<Map<String, Object?>>) get _smaller {
    final q = _quality ?? 100;
    if (q >= 100) return (_quality == null ? 88 : 92, const []);
    final long = max(widget.file.w ?? _now?.w ?? 0, widget.file.h ?? _now?.h ?? 0);
    return (
      (35 + q * .55).round(),
      [
        if (long > 0) {'do': 'size', 'most': max(320, (long * (.3 + .7 * q / 100)).round())},
      ],
    );
  }

  /// Makes it, a moment after the finger rests, to say its real size.
  void _size() {
    _wait?.cancel();
    _sized = null;
    _wait = Timer(const Duration(milliseconds: 350), () async {
      final n = ++_asked;
      final (quality, more) = _smaller;
      try {
        final s = await _make(more: more, quality: quality);
        if (mounted && n == _asked) setState(() => _sized = s);
      } on Object {
        // Saving says what is wrong.
      }
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    _wait?.cancel();
    ++_asked;
    setState(() => _busy = _saving = true);
    try {
      final (quality, more) = _smaller;
      final made = await _make(more: [..._open, ...more], quality: quality);
      if (!mounted) return;
      setState(() => _saving = false);
      final kept = await keepMade(
        context,
        ref,
        widget.thing,
        (
          path: made.path,
          name: nameLike(widget.file.name, made.path),
          before: widget.file.size,
          size: made.size,
        ),
        // One picture of several cannot take the place of all.
        inPlace: widget.thing.mains.length == 1,
      );
      if (!kept || !mounted) return;
      setState(() => _left = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop().ignore();
      });
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _busy = _saving = false);
    }
  }

  bool _saving = false;
  bool _left = false;

  // ---- the page ----

  @override
  Widget build(BuildContext context) => EditFrame(
    stage: _stage(context),
    above: widget.above?.call(_changed),
    tools: _tools,
    tool: _tool,
    onTool: (t) => _use(t).ignore(),
    panel: _panel(context),
    changed: _changed && !_left,
    onSave: () => _save().ignore(),
    onUndo: _busy || _open.isEmpty && _steps.isEmpty ? null : () => _back().ignore(),
    making: _saving ? const Making() : null,
  );

  Widget _stage(BuildContext context) {
    final now = _now;
    final image = now == null ? null : Pictures.of(context).at(now.path);
    Widget picture = image == null
        ? ThingPicture(widget.file, kind: 'photo', radius: 0, fit: BoxFit.contain, height: 380)
        : Image(image: image, fit: BoxFit.fill, gaplessPlayback: true, excludeFromSemantics: true);
    if (_lean != 0) {
      // The core cuts the corners away, so this is shown a little larger too.
      final a = _lean * pi / 180;
      final s = _shape;
      final by = cos(a.abs()) + sin(a.abs()) * max(s, 1 / s);
      picture = ClipRect(
        child: Transform.rotate(
          angle: a,
          child: Transform.scale(scale: by, child: picture),
        ),
      );
    }
    return EditStage(
      shape: _shape,
      over: switch (_tool) {
        EditTool.crop => CropBox(value: _part, onChanged: (r) => setState(() => _part = r)),
        EditTool.blur when _blur != null => CropBox(
          value: _blur!,
          label: 'What is made unreadable',
          dim: false,
          onChanged: (r) => setState(() {
            _blur = r;
            _moved = true;
          }),
        ),
        EditTool.draw => HoldsPage(
          child: PenCanvas(
            sheet: _sheet,
            dots: false,
            fill: false,
            radius: 0,
            label: 'Draw on the picture',
          ),
        ),
        EditTool.sign when _placed != null => PlaceBox(
          value: _placed!,
          shape: _shape,
          onChanged: (x) => setState(() => _placed = x),
        ),
        _ => null,
      },
      child: picture,
    );
  }

  Widget _panel(BuildContext context) {
    Widget sizes() {
      final s = _sized;
      return PanelText(
        s == null
            ? 'It is ${sizeText(widget.file.size)} now'
            : 'From ${sizeText(widget.file.size)} to ${sizeText(s.size)}, ${s.w} × ${s.h}',
      );
    }

    return switch (_tool) {
      EditTool.blur => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          const PanelText('Put the frame over a face, a name or a number'),
          YfQuietButton(
            label: 'Blur this',
            icon: Ph.drop,
            onTap: _busy || _blur == null
                ? null
                : () {
                    _moved = true;
                    _do(_open).ignore();
                  },
          ),
          if (_blur == null)
            YfQuietButton(
              label: 'Another place',
              icon: Ph.plus,
              onTap: () => setState(() => _ready(EditTool.blur)),
            ),
        ],
      ),
      EditTool.shrink => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          SliderRow(
            label: 'Quality',
            value: _quality ?? 100,
            min: 10,
            onChanged: (x) => setState(() {
              _quality = x.roundToDouble();
              _size();
            }),
          ),
          sizes(),
        ],
      ),
      EditTool.type => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          for (final MapEntry(key: type, value: (name, what)) in _types.entries)
            PickRow(
              icon: Ph.fileImage,
              title: name,
              detail: what,
              on: _as == type,
              onTap: () => setState(() {
                _type = type;
                _size();
              }),
            ),
          sizes(),
        ],
      ),
      EditTool.draw => DrawPanel(sheet: _sheet),
      EditTool.sign => SignPanel(
        placed: _placed,
        onPlaced: (x) => setState(() => _placed = x.inside(_shape)),
      ),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          const PanelText('Drag the corners of the picture'),
          SliderRow(
            label: 'Straighten',
            value: _lean,
            min: -15,
            max: 15,
            unit: '°',
            onChanged: (x) => setState(() => _lean = x.roundToDouble()),
          ),
          Wrap(
            spacing: YfSpace.cards,
            runSpacing: YfSpace.cards,
            children: [
              YfQuietButton(
                label: 'Turn',
                icon: Ph.arrowClockwise,
                expand: false,
                onTap: _busy
                    ? null
                    : () => _do([
                        ..._open,
                        {'do': 'turn', 'quarters': 1},
                      ]).ignore(),
              ),
              YfQuietButton(
                label: 'Mirror',
                icon: Ph.flipHorizontal,
                expand: false,
                onTap: _busy
                    ? null
                    : () => _do([
                        ..._open,
                        {'do': 'flip'},
                      ]).ignore(),
              ),
            ],
          ),
        ],
      ),
    };
  }
}
