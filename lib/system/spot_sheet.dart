import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import 'maps.dart';
import 'open_file.dart';
import 'paste.dart';
import 'pick.dart';
import 'places.dart';

/// What came of [SpotSheet]. Without a place it was only written down.
typedef ChosenSpot = ({String name, String more, Place? place});

/// Says where a place is: here, somewhere on the map, or what a link of another map says. All of it can be changed before it is
/// kept.
class SpotSheet extends ConsumerStatefulWidget {
  const SpotSheet({
    super.key,
    this.title = 'A place',
    this.button = 'Drop it',
    this.icon = Ph.arrowUp,
    this.at,
    this.name = '',
    this.more,
    this.look = false,
  });

  final String title;
  final String button;
  final IconData icon;

  /// Where it is, when that is known already.
  final Place? at;
  final String name;

  /// What else is written about it. Null when it is not asked for here.
  final String? more;

  /// Looks at once where this device is.
  final bool look;

  @override
  ConsumerState<SpotSheet> createState() => _SpotSheetState();
}

class _SpotSheetState extends ConsumerState<SpotSheet> {
  late final _name = TextEditingController(text: widget.name);
  late final _more = TextEditingController(text: widget.more ?? '');
  final _link = TextEditingController();
  late Spot _at = _start();
  late bool _known = widget.at != null || _kept != null;
  late bool _placed = widget.at != null;
  late int _metres = widget.at?.metres ?? _byHand;
  bool _looking = false;
  bool _reading = false;
  bool _missing = false;
  int _turn = 0;
  String? _say;
  bool _bad = false;

  /// How exact a hand on a map is.
  static const _byHand = 30;

  /// A place that is known already, so that the map does not begin far away.
  Place? get _kept =>
      listOf(ref.read(coreProvider).now.settings['places'], object).map(Place.fromJson).firstOrNull;

  Spot _start() {
    final known = widget.at ?? _kept;
    return known == null ? (lat: 50, lon: 10) : (lat: known.lat, lon: known.lon);
  }

  @override
  void initState() {
    super.initState();
    if (widget.look) unawaited(_here());
  }

  @override
  void dispose() {
    _name.dispose();
    _more.dispose();
    _link.dispose();
    super.dispose();
  }

  /// A later answer wins over one that was asked for before.
  Future<void> _here() async {
    final turn = ++_turn;
    setState(() {
      _looking = true;
      _reading = false;
      _say = null;
    });
    try {
      final at = await ref.read(pickerProvider).here();
      if (!mounted || turn != _turn) return;
      setState(() {
        _known = _placed = true;
        _at = (lat: at.lat, lon: at.lon);
        _metres = at.metres;
        _say = 'You are here, give or take ${at.metres} metres.';
        _bad = false;
        if (_name.text.isEmpty) _name.text = 'I was here';
      });
    } on Object catch (e) {
      if (!mounted || turn != _turn) return;
      setState(() {
        _bad = true;
        _say = failureOf(e).code == 'no_permission'
            ? 'yfme may not know where you are. Move the map, or paste a link.'
            : 'This device does not say where it is. Move the map, or paste a link.';
      });
    } finally {
      if (mounted && turn == _turn) setState(() => _looking = false);
    }
  }

  void _moved(Spot at) => setState(() {
    _turn++;
    _looking = _reading = false;
    _at = at;
    _metres = _byHand;
    _placed = true;
    _say = null;
  });

  Future<void> _paste() async {
    try {
      final got = await ref.read(pasteProvider).read();
      if (!mounted) return;
      final text = got.text.trim();
      if (text.isEmpty) {
        setState(() {
          _bad = true;
          _say = 'Nothing is copied on this device.';
        });
        return;
      }
      _link.text = text;
      await _read();
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  Future<void> _read() async {
    final text = _link.text.trim();
    if (text.isEmpty) return;
    final turn = ++_turn;
    setState(() {
      _reading = true;
      _looking = false;
      _say = null;
    });
    try {
      final spot = await ref.read(mapLinksProvider).read(text);
      if (!mounted || turn != _turn) return;
      setState(() {
        if (spot.name.isNotEmpty && (_name.text.isEmpty || _name.text == 'I was here')) {
          _name.text = spot.name;
        }
        if (spot.address.isNotEmpty && _more.text.isEmpty) _more.text = spot.address;
        if (spot.hasPoint) {
          _at = (lat: spot.lat!, lon: spot.lon!);
          _metres = _byHand;
          _known = _placed = true;
          _say = 'Found it.';
          _bad = false;
          _link.clear();
        } else {
          _placed = false;
          _say = 'The link says what it is called, not where. Move the map if you want a pin.';
          _bad = false;
        }
      });
    } on Object catch (e) {
      if (!mounted || turn != _turn) return;
      setState(() {
        _bad = true;
        _say = failureOf(e).code == 'offline'
            ? 'There is no internet to look the link up. Move the map instead.'
            : 'No place is in that. Paste a link from a maps app, or two numbers like 54.97, -1.61.';
      });
    } finally {
      if (mounted && turn == _turn) setState(() => _reading = false);
    }
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _missing = true);
    Navigator.of(context).pop((
      name: name,
      more: _more.text.trim(),
      place: _placed ? Place(lat: _at.lat, lon: _at.lon, metres: _metres, name: name) : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final body = YfType.body.copyWith(color: p.ink);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(widget.title, style: YfType.heading.copyWith(color: p.ink)),
        ClipRRect(
          borderRadius: BorderRadius.circular(YfRadii.card),
          child: SizedBox(
            height: 230,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Semantics(
                  label: 'Map. The pin in the middle is the place.',
                  child: ref
                      .watch(placesProvider)
                      .map(
                        at: _at,
                        known: _known,
                        metres: _placed ? _metres : 0,
                        colour: p.accent,
                        onMoved: _moved,
                      ),
                ),
                IgnorePointer(
                  child: Center(
                    // Its tip is the place.
                    child: Transform.translate(
                      offset: const Offset(0, -19),
                      child: ExcludeSemantics(
                        child: Icon(_placed ? PhFill.mapPin : Ph.mapPin, size: 42, color: p.accent),
                      ),
                    ),
                  ),
                ),
                const PositionedDirectional(end: 6, bottom: 0, child: MapCredit()),
                PositionedDirectional(
                  end: YfSpace.s,
                  top: YfSpace.s,
                  child: YfIconButton(
                    icon: Ph.crosshair,
                    label: 'Where I am now',
                    color: p.surface,
                    onTap: _looking ? null : () => _here().ignore(),
                  ),
                ),
              ],
            ),
          ),
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            _looking
                ? 'Looking where you are…'
                : _reading
                ? 'Looking the link up…'
                : _say ??
                      (_placed ? 'The pin is the place.' : 'Move the map until the pin is right.'),
            style: YfType.caption.copyWith(color: _bad && _say != null ? p.warn : p.inkSoft),
          ),
        ),
        TextField(
          controller: _link,
          style: body,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _read().ignore(),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Or a link from a maps app',
            suffixIcon: Padding(
              padding: const EdgeInsetsDirectional.only(end: YfSpace.xs),
              child: YfIconButton(
                icon: _link.text.trim().isEmpty ? Ph.clipboardText : Ph.arrowRight,
                label: _link.text.trim().isEmpty ? 'Paste the link' : 'Find it',
                onTap: _reading
                    ? null
                    : () => (_link.text.trim().isEmpty ? _paste() : _read()).ignore(),
              ),
            ),
          ),
        ),
        TextField(
          controller: _name,
          style: body,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: widget.more == null ? TextInputAction.done : TextInputAction.next,
          onSubmitted: widget.more == null ? (_) => _done() : null,
          onChanged: (_) => _missing ? setState(() => _missing = false) : null,
          decoration: InputDecoration(
            labelText: 'What is here',
            errorText: _missing ? 'Give it a name' : null,
          ),
        ),
        if (widget.more != null)
          TextField(
            controller: _more,
            style: body,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _done(),
            decoration: const InputDecoration(labelText: 'More, like the floor or the street'),
          ),
        YfPrimaryButton(label: widget.button, icon: widget.icon, onTap: _done),
      ],
    );
  }
}

/// OpenStreetMap asks for its name on every map, with the way to its rules.
class MapCredit extends ConsumerWidget {
  const MapCredit({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    return YfPress(
      radius: YfRadii.pill,
      onTap: () => ref
          .read(fileOpenerProvider)
          .link(Uri.parse('https://www.openstreetmap.org/copyright'))
          .catchError((Object e) {
            if (context.mounted) showFailure(context, e);
          }),
      child: SizedBox(
        height: YfSize.minTap,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(YfRadii.pill),
            ),
            child: Text('© OpenStreetMap contributors', style: YfType.small.copyWith(color: p.ink)),
          ),
        ),
      ),
    );
  }
}
