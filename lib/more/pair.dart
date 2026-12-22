import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/amounts.dart';
import '../ui/kind.dart';
import '../system/scanner.dart';
import '../ui/digits_card.dart';
import '../ui/night.dart';
import '../ui/qr_card.dart';
import '../ui/wide_page.dart';

/// Adds a device: the camera on its code, this one's code for its camera, or six digits.
class PairPage extends ConsumerStatefulWidget {
  const PairPage({super.key, this.tab});

  /// `scan`, `show` or `type`.
  final String? tab;

  @override
  ConsumerState<PairPage> createState() => _PairPageState();
}

enum _Tab { scan, show, type }

class _PairPageState extends ConsumerState<PairPage> {
  late final CoreApi _core = ref.read(coreProvider);
  late final CodeScanner _scanner = ref.read(scannerProvider);
  late _Tab _tab;
  StreamSubscription<CoreEvent>? _events;
  Timer? _renew;

  /// The offer is made only while the code can be seen.
  bool _showing = false;
  bool _busy = false;
  int _wrong = 0;

  /// The device whose digits are typed.
  String? _device;
  String? _problem;
  ScanProblem? _camera;

  @override
  void initState() {
    super.initState();
    _tab = switch (widget.tab) {
      'show' => _Tab.show,
      'type' => _Tab.type,
      _ => _scanner.can ? _Tab.scan : _Tab.show,
    };
    _events = _core.events.listen((e) {
      if (e is Paired) _paired(e.device);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // What is seen hangs on the width, and a command may not run while the page is being built.
    scheduleMicrotask(_offer);
  }

  @override
  void dispose() {
    _events?.cancel().ignore();
    _renew?.cancel();
    if (_showing) _core.run(const HideOffer()).ignore();
    super.dispose();
  }

  /// Makes a code when one is to be seen, a new one when it is too old, and takes it back after that.
  void _offer() {
    if (!mounted) return;
    final want = context.yfWide || _tab == _Tab.show;
    if (want == _showing) return;
    _showing = want;
    _renew?.cancel();
    if (want) {
      _make().ignore();
    } else {
      _core.run(const HideOffer()).ignore();
    }
  }

  Future<void> _make() async {
    final went = await ref.run(const ShowOffer());
    if (!mounted || !_showing) return;
    final until = _core.now.offer?.until;
    final left = until?.difference(Clock.now()) ?? Duration.zero;
    _renew = Timer(
      went == null || left < const Duration(seconds: 5) ? const Duration(seconds: 5) : left,
      () => _make().ignore(),
    );
  }

  void _go(_Tab tab) {
    setState(() {
      _tab = tab;
      _problem = null;
    });
    _offer();
  }

  void _noCamera(ScanProblem p) {
    _camera = p;
    _go(_Tab.type);
  }

  void _paired(String device) {
    if (!mounted) return;
    showYfToast(context, '${_core.now.nameOf(device)} is in your chat now');
    context.go('/chat');
  }

  Future<void> _scanned(String link) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? problem;
    try {
      await _core.run(Join(link));
    } on Object catch (e) {
      problem = failureOf(e).text;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  Future<bool> _typed(String code) async {
    final near = _core.now.nearby;
    final to = near.where((n) => n.id == _device).firstOrNull ?? near.singleOrNull;
    if (to == null) {
      setState(
        () => _problem = near.isEmpty
            ? 'No device shows a code on this Wi-Fi. Open yfme there and add a device.'
            : 'Pick the device below that shows this code, then type it again.',
      );
      return false;
    }
    setState(() => _busy = true);
    String? problem;
    try {
      await _core.run(JoinCode(to.id, code));
    } on Object catch (e) {
      final f = failureOf(e);
      final third = f.code == 'wrong_code' && ++_wrong >= 3 || f.code == 'old_code' && _wrong >= 2;
      if (third) _wrong = 0;
      problem = third
          ? 'That was wrong three times. ${to.name} shows a new code now.'
          : f.code == 'not_found'
          ? '${to.name} does not show its code any more. Open the page there again.'
          : f.text;
    }
    if (!mounted) return false;
    setState(() {
      _busy = false;
      _problem = problem;
    });
    return problem == null;
  }

  void _pick(Nearby n) {
    setState(() => _device = n.id);
    _go(_Tab.type);
  }

  @override
  Widget build(BuildContext context) {
    final offer = ref.now((s) => s.offer);
    if (context.yfWide) return _wide(context, offer);
    // The camera and the code stand on black, so that they are easy on the eyes and easy to find.
    return Night(child: Builder(builder: (context) => _phone(context, offer)));
  }

  // ---- phone ----

  Widget _phone(BuildContext context, PairOffer? offer) {
    final p = context.yf;
    final near = ref.now((s) => s.nearby);
    final tabs = [if (_scanner.can) _Tab.scan, _Tab.show, _Tab.type];
    return YfPage(
      title: 'Add a device',
      children: [
        YfSegmented(
          values: tabs,
          labels: [
            for (final t in tabs)
              switch (t) {
                _Tab.scan => 'Scan',
                _Tab.show => 'Show my code',
                _Tab.type => 'Type code',
              },
          ],
          value: _tab,
          onChanged: _go,
        ),
        ...switch (_tab) {
          _Tab.scan => [
            _Finder(
              busy: _busy,
              child: _scanner.view(onCode: _scanned, onProblem: _noCamera),
            ),
            _Below(_problem ?? 'Point at the code in yfme on your other device', _problem != null),
          ],
          _Tab.show => [
            QrCard(data: offer?.link, height: 360),
            const _Below('Scan this with your other device', false),
            if (offer != null)
              Text(
                'Or type ${spaced(offer.code)} there',
                textAlign: TextAlign.center,
                style: YfType.body.copyWith(color: p.inkSoft),
              ),
          ],
          _Tab.type => [
            if (_camera != null) _NoCamera(problem: _camera!, open: _scanner.openSettings),
            _digits(near),
            const _Below('Use this when the camera is busy', false),
          ],
        },
        YfSection('Found nearby', note: near.isEmpty ? null : '${near.length}'),
        _NearCard(near: near, picked: _tab == _Tab.type ? _device : null, onPick: _pick),
        Row(
          spacing: YfSpace.s,
          children: [
            Icon(Ph.lockKey, size: 18, color: p.accent),
            Expanded(
              child: Text(
                'The devices talk only to each other. Your chat arrives in a minute, big files when you '
                'open them.',
                style: YfType.caption.copyWith(color: p.inkSoft),
              ),
            ),
          ],
        ),
        if (!ref.now((s) => s.setUp))
          YfQuietButton(
            label: 'Bring a backup back',
            icon: Ph.clockCounterClockwise,
            onPage: true,
            onTap: () => context.push('/backup?tab=restore'),
          ),
      ],
    );
  }

  Widget _digits(List<Nearby> near) {
    final to = near.where((n) => n.id == _device).firstOrNull ?? near.singleOrNull;
    return DigitsCard(
      title: to == null ? 'Code from your other device' : 'Code from ${to.name}',
      onDone: _typed,
      busy: _busy,
      problem: _problem,
      onChanged: () {
        if (_problem != null) setState(() => _problem = null);
      },
    );
  }

  // ---- computer ----

  Widget _wide(BuildContext context, PairOffer? offer) {
    final p = context.yf;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 30),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 48,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: YfSpace.xl,
                      children: [
                        const Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: YfWordmark('yfme', size: 30),
                        ),
                        Text(
                          'Open yfme on your phone and scan this.',
                          style: YfType.display.copyWith(color: p.ink),
                        ),
                        Text(
                          'Your chat comes over by itself. Both on the same Wi-Fi is fastest.',
                          style: YfType.body.copyWith(color: p.inkSoft),
                        ),
                        YfCard.rows([
                          YfRow(
                            icon: Ph.password,
                            title: 'Camera broken?',
                            detail: offer == null
                                ? 'A code to type comes in a moment'
                                : 'Type ${spaced(offer.code)} on the phone',
                          ),
                          YfRow(
                            icon: Ph.keyboard,
                            title: 'Does the other one show a code?',
                            detail: 'Type it here',
                            onTap: _typeHere,
                          ),
                          if (!_core.now.setUp)
                            YfRow(
                              icon: Ph.chatCircle,
                              title: 'No other device yet?',
                              detail: 'Start here and add one later',
                              onTap: _start,
                            ),
                          if (!_core.now.setUp)
                            YfRow(
                              icon: Ph.clockCounterClockwise,
                              title: 'Lost every device?',
                              detail: 'Bring a backup back',
                              onTap: () => context.push('/backup?tab=restore'),
                            ),
                        ], gap: YfSpace.cards),
                        LoudButton(
                          label: 'Continue',
                          icon: Ph.arrowRight,
                          expand: true,
                          onTap: _start,
                        ),
                      ],
                    ),
                  ),
                ),
                QrCard(data: offer?.link, size: 330, radius: 36),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Without another device: the chat begins here.
  Future<void> _start() async {
    if (_core.now.setUp) return context.go('/chat');
    if (await ref.run(const Setting('set_up', true)) != null && mounted) context.go('/first');
  }

  Future<void> _typeHere() async {
    _problem = null;
    await showYfSheet<void>(
      context,
      builder: (_) => StatefulBuilder(
        builder: (context, again) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: YfSpace.m,
          children: [
            DigitsCard(
              problem: _problem,
              onDone: (code) async {
                final good = await _typed(code);
                if (context.mounted) again(() {});
                return good;
              },
            ),
            Consumer(
              builder: (_, ref, _) => _NearCard(
                near: ref.now((s) => s.nearby),
                picked: _device,
                onPick: (n) => again(() => _device = n.id),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `730 462`
String spaced(String code) =>
    code.length == 6 ? '${code.substring(0, 3)} ${code.substring(3)}' : code;

class _Below extends StatelessWidget {
  const _Below(this.text, this.wrong);
  final String text;
  final bool wrong;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: wrong,
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: YfType.strong.copyWith(color: wrong ? context.yf.warn : context.yf.ink),
    ),
  );
}

/// The camera's picture with four corners around the place where a code belongs.
class _Finder extends StatelessWidget {
  const _Finder({required this.child, required this.busy});
  final Widget child;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return ClipRRect(
      borderRadius: BorderRadius.circular(YfRadii.picture),
      child: SizedBox(
        height: 360,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: p.surface),
            Semantics(label: 'Camera, looking for a code', child: child),
            Center(
              child: CustomPaint(
                size: const Size(245, 247),
                painter: _Corners(p.accent),
                child: busy
                    ? SizedBox.square(
                        dimension: 48,
                        child: CircularProgressIndicator(color: p.accent),
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Corners extends CustomPainter {
  const _Corners(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    const arm = 39.0;
    const r = Radius.circular(12);
    for (final (x, y, dx, dy, right) in [
      (0.0, 0.0, 1, 1, true),
      (size.width, 0.0, -1, 1, false),
      (size.width, size.height, -1, -1, true),
      (0.0, size.height, 1, -1, false),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y + arm * dy)
          ..lineTo(x, y + 12 * dy)
          ..arcToPoint(Offset(x + 12 * dx, y), radius: r, clockwise: right)
          ..lineTo(x + arm * dx, y),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_Corners old) => old.color != color;
}

/// Says why there is no camera, and where to allow it.
class _NoCamera extends StatelessWidget {
  const _NoCamera({required this.problem, required this.open});
  final ScanProblem problem;
  final Future<void> Function() open;

  @override
  Widget build(BuildContext context) => YfCard(
    child: problem == ScanProblem.refused
        ? YfRow(
            icon: Ph.cameraSlash,
            title: 'yfme may not use the camera',
            detail: 'Type the code, or allow it in the settings',
            onTap: () => open().ignore(),
          )
        : const YfRow(
            icon: Ph.cameraSlash,
            title: 'The camera does not answer',
            detail: 'Another app may be using it. Type the code.',
          ),
  );
}

/// The devices on this network that show their pairing page.
class _NearCard extends StatelessWidget {
  const _NearCard({required this.near, required this.onPick, this.picked});
  final List<Nearby> near;
  final String? picked;
  final ValueChanged<Nearby> onPick;

  @override
  Widget build(BuildContext context) {
    if (near.isEmpty) {
      return const YfCard(
        child: YfRow(
          icon: Ph.wifiHigh,
          title: 'Looking on this Wi-Fi',
          detail: 'Open yfme on the other device and choose “Add a device” there',
        ),
      );
    }
    return YfCard.rows([
      for (final n in near)
        YfRow(
          icon: iconOfDevice(n.kind),
          title: n.name,
          detail: n.name == kindName(n.kind) ? 'Same Wi-Fi' : '${kindName(n.kind)}, same Wi-Fi',
          trailing: n.id == picked ? Icon(Ph.check, color: context.yf.accentText) : null,
          onTap: () => onPick(n),
        ),
    ], gap: YfSpace.m);
  }
}
