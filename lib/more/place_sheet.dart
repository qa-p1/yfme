import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/open_file.dart';
import '../system/places.dart';
import '../ui/explain.dart';
import '../ui/slider_row.dart';

/// A place with a name: found on the map, or where the person is now. Gives it back, or one without a name when it is to be
/// forgotten.
class PlaceSheet extends ConsumerStatefulWidget {
  const PlaceSheet({super.key, this.place, this.name});

  /// One that is known already.
  final Place? place;

  /// What was written: "the market".
  final String? name;

  @override
  ConsumerState<PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends ConsumerState<PlaceSheet> {
  late final _name = TextEditingController(text: widget.place?.name ?? widget.name ?? '');
  late double _metres = (widget.place?.metres ?? 150).toDouble();
  late Spot _at = _start();
  late final bool _begins = _known != null;
  late bool _placed = widget.place != null;
  bool _looking = false;
  String? _problem;

  /// A place that is known, so that the map does not begin far away.
  Place? get _known => [
    ?widget.place,
    for (final x in listOf(ref.read(coreProvider).now.settings['places'], object))
      Place.fromJson(x),
  ].firstOrNull;

  Spot _start() {
    final known = _known;
    return known == null ? (lat: 50, lon: 10) : (lat: known.lat, lon: known.lon);
  }

  @override
  void initState() {
    super.initState();
    if (widget.place == null) _here(asked: false);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Goes to where the person is. When the system would have to ask for that, only a tap on the button does it.
  Future<void> _here({bool asked = true}) async {
    final places = ref.read(placesProvider);
    if (await places.given() == null) {
      if (!asked || !mounted) return;
      final go = await explain(
        context,
        icon: Ph.mapPin,
        title: 'Show the map where you are',
        text: 'yfme asks for your place only now. It stays on your devices.',
      );
      if (!go) return;
    }
    if (!mounted) return;
    setState(() {
      _looking = true;
      _problem = null;
    });
    try {
      final at = await places.here();
      if (!mounted) return;
      setState(() {
        _at = at;
        _placed = true;
      });
    } on AppFailure catch (f) {
      if (!mounted) return;
      setState(
        () => _problem = f.code == 'no_permission'
            ? 'yfme may not know where you are. Move the map instead.'
            : 'Nobody knows where this device is. Move the map instead.',
      );
    } finally {
      if (mounted) setState(() => _looking = false);
    }
  }

  void _done() => Navigator.of(context).pop(
    Place(
      lat: _at.lat,
      lon: _at.lon,
      metres: _metres.round(),
      name: _name.text.trim(),
      leaving: widget.place?.leaving ?? false,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final whole = _placed && _name.text.trim().isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(
          widget.name == null ? 'Where is it?' : 'Where is ${widget.name}?',
          style: YfType.heading.copyWith(color: p.ink),
        ),
        TextField(
          controller: _name,
          style: YfType.body.copyWith(color: p.ink),
          decoration: const InputDecoration(
            hintText: 'What do you call it? home, work, the market',
          ),
          onChanged: (_) => setState(() {}),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(YfRadii.card),
          child: SizedBox(
            height: 220,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Semantics(
                    label: 'Map. The circle in the middle is the place.',
                    child: ref
                        .watch(placesProvider)
                        .map(
                          at: _at,
                          known: _begins,
                          metres: _metres.round(),
                          colour: p.accent,
                          onMoved: (at) => setState(() {
                            _at = at;
                            _placed = true;
                          }),
                        ),
                  ),
                ),
                Positioned(right: 6, bottom: 0, child: _Credit(p: p)),
              ],
            ),
          ),
        ),
        if (_problem != null) Text(_problem!, style: YfType.body.copyWith(color: p.warn)),
        YfQuietButton(
          label: _looking ? 'Looking where you are' : 'I am there now',
          icon: Ph.crosshair,
          onTap: _looking ? null : _here,
        ),
        SliderRow(
          label: 'How near',
          value: _metres,
          min: 100,
          max: 1000,
          unit: ' m',
          onChanged: (v) => setState(() => _metres = (v / 50).round() * 50),
        ),
        YfPrimaryButton(label: 'Keep this place', icon: Ph.check, onTap: whole ? _done : null),
        if (widget.place != null)
          YfQuietButton(
            label: 'Forget ${widget.place!.name}',
            icon: Ph.trash,
            danger: true,
            onTap: () => Navigator.of(context).pop(widget.place!.copyWith(name: '')),
          ),
      ],
    );
  }
}

/// OpenStreetMap asks for its name on every map, with the way to its rules.
class _Credit extends ConsumerWidget {
  const _Credit({required this.p});
  final YfPalette p;

  @override
  Widget build(BuildContext context, WidgetRef ref) => YfPress(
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
