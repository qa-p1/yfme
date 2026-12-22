import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../core/live.dart';
import '../../system/passing.dart';
import '../../system/try_pin.dart';
import '../../ui/pen.dart';
import '../../ui/pen_canvas.dart';
import '../../ui/pin_sheet.dart';
import '../../ui/wide_page.dart';
import '../draw/board.dart' show readSheet, sheetBytes, sheetPictureProvider;
import 'frame.dart';

/// The signature is drawn once. It is a hidden drawing marked `signature`, so it is sealed like everything hidden, and
/// is on all devices.
class Signatures {
  const Signatures(this.ref);
  final WidgetRef ref;

  /// Hidden things can be read only while yfme is open. When it was opened only for this, [close] closes it again.
  Future<bool> open(BuildContext context) async {
    final core = ref.read(coreProvider);
    if (core.now.lock.open) return true;
    return await showYfSheet<bool>(
          context,
          builder: (_) =>
              PinSheet(title: 'Unlock your signature', open: (pin) => tryPin(core, pin)),
        ) ??
        false;
  }

  Future<Thing?> find() async {
    final core = ref.read(coreProvider);
    final page = await core.things(const Query(kinds: {'drawing'}, hidden: true), limit: 200);
    return page.things.where((t) => t.yes('signature')).firstOrNull;
  }

  Future<PenSheet?> read(Thing t) async {
    final lines = t.files.where((f) => f.name.endsWith('.json')).firstOrNull;
    if (lines == null) return null;
    return readSheet(ref.read(coreProvider), ref.read(passingProvider), lines.toJson());
  }

  /// Keeps a new one in place of [old].
  Future<void> keep(PenSheet sheet, Thing? old) async {
    final core = ref.read(coreProvider);
    final passing = ref.read(passingProvider);
    final picture = await ref.read(sheetPictureProvider)(sheet);
    await core.drop(
      Drop(
        kind: 'drawing',
        title: 'Signature',
        hidden: true,
        files: [
          DropFile(
            path: await passing.write(picture, 'Signature.png'),
            name: 'Signature.png',
            role: 'main',
            take: true,
          ),
          DropFile(
            path: await passing.write(sheetBytes(sheet), 'lines.json'),
            name: 'lines.json',
            role: 'part',
            take: true,
          ),
        ],
        more: const {'signature': true},
      ),
    );
    if (old != null) await core.run(Remove([old.id]));
  }
}

/// A signature on its way to its place. [at] and [w] are parts of the picture below it.
@immutable
class Placed {
  const Placed(this.sheet, {this.at = const Offset(.45, .7), this.w = .4});
  final PenSheet sheet;
  final Offset at;
  final double w;

  double get shape => sheet.shape ?? 2.4;
  Placed copyWith({Offset? at, double? w}) => Placed(sheet, at: at ?? this.at, w: w ?? this.w);

  /// How high it is on a picture that is [on] times as wide as high.
  double height(double on) => w * on / shape;

  /// Its lines, as if they had been drawn on that picture.
  List<PenLine> lines(double on) => [
    for (final l in sheet.lines)
      PenLine(
        color: l.color,
        width: l.width * w,
        marker: l.marker,
        straight: l.straight,
        points: [
          for (final p in l.points) PenPoint(at.dx + p.x * w, at.dy + p.y * height(on), p.p),
        ],
      ),
  ];

  /// Inside of the picture, however it was moved.
  Placed inside(double on) {
    final wide = min(w, min(1.0, shape / on)).clamp(.08, 1.0);
    final h = wide * on / shape;
    return Placed(
      sheet,
      w: wide,
      at: Offset(at.dx.clamp(0, max(0, 1 - wide)), at.dy.clamp(0, max(0, 1 - h))),
    );
  }
}

/// Moves a signature on a picture, and makes it larger at its corner.
class PlaceBox extends StatefulWidget {
  const PlaceBox({super.key, required this.value, required this.shape, required this.onChanged});
  final Placed value;

  /// Of the picture, width by height.
  final double shape;
  final ValueChanged<Placed> onChanged;

  @override
  State<PlaceBox> createState() => _PlaceBoxState();
}

class _PlaceBoxState extends State<PlaceBox> {
  int? _pointer;
  bool _sizing = false;
  Offset _from = Offset.zero;
  late Placed _start = widget.value;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      final v = widget.value;
      final r = Rect.fromLTWH(v.at.dx, v.at.dy, v.w, v.height(widget.shape));
      String say(double x) => '${(x.clamp(0, 1) * 100).round()} percent';
      void wide(double w) => widget.onChanged(v.copyWith(w: w).inside(widget.shape));
      return Semantics(
        label: 'Your signature. How wide it is',
        slider: true,
        value: say(v.w),
        increasedValue: say(v.w + .1),
        decreasedValue: say(v.w - .1),
        onIncrease: () => wide(v.w + .1),
        onDecrease: () => wide(v.w - .1),
        child: HoldsPage(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (_pointer != null) return;
              _pointer = e.pointer;
              _from = e.localPosition;
              _start = v;
              final corner = Offset(r.right * size.width, r.bottom * size.height);
              _sizing = (e.localPosition - corner).distance < 30;
            },
            onPointerMove: (e) {
              if (e.pointer != _pointer) return;
              final by = e.localPosition - _from;
              final next = _sizing
                  ? _start.copyWith(w: _start.w + by.dx / size.width)
                  : _start.copyWith(
                      at: _start.at + Offset(by.dx / size.width, by.dy / size.height),
                    );
              widget.onChanged(next.inside(widget.shape));
            },
            onPointerUp: _up,
            onPointerCancel: _up,
            child: CustomPaint(size: size, painter: _Placing(v.lines(widget.shape), r, context.yf)),
          ),
        ),
      );
    },
  );

  void _up(PointerEvent e) {
    if (e.pointer == _pointer) _pointer = null;
  }
}

class _Placing extends CustomPainter {
  const _Placing(this.lines, this.box, this.p);
  final List<PenLine> lines;
  final Rect box;
  final YfPalette p;

  @override
  void paint(Canvas canvas, Size size) {
    for (final l in lines) {
      l.paint(canvas, size);
    }
    final r = Rect.fromLTRB(
      box.left * size.width,
      box.top * size.height,
      box.right * size.width,
      box.bottom * size.height,
    );
    canvas
      ..drawRect(
        r,
        Paint()
          ..color = p.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      )
      ..drawCircle(r.bottomRight, 9, Paint()..color = p.accent);
  }

  @override
  bool shouldRepaint(_Placing old) => !identical(old.lines, lines) || old.box != box || old.p != p;
}

/// The panel below while signing: the signature once, and then it is only put where it belongs.
class SignPanel extends ConsumerStatefulWidget {
  const SignPanel({super.key, required this.placed, required this.onPlaced});
  final Placed? placed;
  final ValueChanged<Placed> onPlaced;

  @override
  ConsumerState<SignPanel> createState() => _SignPanelState();
}

class _SignPanelState extends ConsumerState<SignPanel> {
  late final Signatures _all = Signatures(ref);

  /// Null until it is known whether there is one.
  bool? _has;
  Thing? _old;
  bool _busy = false;
  bool _lockAgain = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(coreProvider).now.lock.open) _look().ignore();
  }

  Future<void> _look() async {
    try {
      final old = await _all.find();
      if (!mounted) return;
      setState(() {
        _old = old;
        _has = old != null;
      });
    } on Object {
      if (mounted) setState(() => _has = false);
    }
  }

  Future<void> _do(Future<void> Function() what) async {
    if (_busy) return;
    setState(() => _busy = true);
    final core = ref.read(coreProvider);
    try {
      final was = core.now.lock.open;
      if (!await _all.open(context) || !mounted) return;
      _lockAgain = !was;
      if (_has == null) await _look();
      if (mounted) await what();
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (_lockAgain) await core.run(const LockNow()).then((_) {}, onError: (Object _) {});
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _put() async {
    final old = _old;
    if (old == null) return _draw();
    final sheet = await _all.read(old);
    if (sheet == null || sheet.isEmpty) return _draw();
    widget.onPlaced(Placed(sheet));
  }

  Future<void> _draw() async {
    final sheet = await Navigator.of(context)
        .push<PenSheet>(MaterialPageRoute(builder: (_) => const DrawSignature()));
    if (sheet == null || !mounted) return;
    await _all.keep(sheet, _old);
    if (!mounted) return;
    widget.onPlaced(Placed(sheet));
    await _look();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      PanelText(
        widget.placed == null
            ? 'Sign once and use it on any PDF'
            : 'Move it where it belongs, and make it larger at its corner',
      ),
      if (widget.placed == null)
        YfQuietButton(
          label: _has == false ? 'Draw your signature' : 'Use your signature',
          icon: Ph.signature,
          onTap: _busy ? null : () => _do(_put).ignore(),
        ),
      if (_has ?? false)
        YfQuietButton(
          label: 'Draw a new one',
          icon: Ph.penNib,
          onTap: _busy ? null : () => _do(_draw).ignore(),
        ),
    ],
  );
}

/// The page where the signature is drawn.
class DrawSignature extends StatefulWidget {
  const DrawSignature({super.key});

  @override
  State<DrawSignature> createState() => _DrawSignatureState();
}

class _DrawSignatureState extends State<DrawSignature> {
  final _sheet = PenSheet(shape: 2.2);

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _sheet,
    builder: (context, _) => YfPage(
      title: 'Your signature',
      actions: [
        if (_sheet.canUndo)
          YfIconButton(icon: Ph.arrowCounterClockwise, label: 'Undo', onTap: _sheet.undo),
        LoudButton(
          label: 'Keep',
          icon: Ph.check,
          onTap: _sheet.isEmpty ? null : () => Navigator.of(context).pop(_trimmed()),
        ),
      ],
      children: [
        AspectRatio(
          aspectRatio: _sheet.shape!,
          child: HoldsPage(
            child: PenCanvas(sheet: _sheet, dots: false, label: 'Write your name here'),
          ),
        ),
        const PanelText(
          'Write your name with a finger or a pen. It is kept with your hidden things, on your devices only.',
        ),
      ],
    ),
  );

  /// Only the part that was written on, so that its corner is where the name ends.
  PenSheet _trimmed() {
    final on = _sheet.shape!;
    var box = Rect.zero;
    for (final (i, p) in _sheet.lines.expand((l) => l.points).indexed) {
      final at = Rect.fromLTWH(p.x, p.y, 0, 0);
      box = i == 0 ? at : box.expandToInclude(at);
    }
    box = Rect.fromLTRB(box.left - .02, box.top - .02 * on, box.right + .02, box.bottom + .02 * on);
    // A dot or a flat line would be no shape at all.
    if (box.width < .1) box = Rect.fromCenter(center: box.center, width: .1, height: box.height);
    if (box.height < .1) box = Rect.fromCenter(center: box.center, width: box.width, height: .1);
    return PenSheet(shape: on * box.width / box.height, items: linesIn(_sheet.lines, box));
  }
}

/// Lines drawn on a picture, as they lie on its [part].
List<PenLine> linesIn(Iterable<PenLine> lines, Rect part) => [
  for (final l in lines)
    PenLine(
      color: l.color,
      width: l.width / part.width,
      marker: l.marker,
      straight: l.straight,
      points: [
        for (final p in l.points)
          PenPoint((p.x - part.left) / part.width, (p.y - part.top) / part.height, p.p),
      ],
    ),
];
