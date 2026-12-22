import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';

/// Places on a map of OpenStreetMap. The pictures come from their server only while a map is on the screen.
class PlaceMap extends StatefulWidget {
  const PlaceMap({
    super.key,
    required this.places,
    required this.tiles,
    this.onTap,
    this.onCredit,
    this.height = 300,
  });

  final List<Place> places;

  /// Where the pictures come from, see `lib/system/map_tiles.dart`.
  final TileProvider Function() tiles;

  /// Gets the place's position in [places].
  final ValueChanged<int>? onTap;

  /// Opens the page about who made the map, which its licence asks for.
  final VoidCallback? onCredit;
  final double height;

  @override
  State<PlaceMap> createState() => _PlaceMapState();
}

class _PlaceMapState extends State<PlaceMap> {
  final _map = MapController();
  late final TileProvider _tiles = widget.tiles();
  bool _ready = false;

  List<LatLng> get _points => [for (final p in widget.places) LatLng(p.lat, p.lon)];

  CameraFit get _all => CameraFit.coordinates(
    coordinates: _points,
    maxZoom: 16,
    padding: const EdgeInsets.fromLTRB(40, 56, 40, 40),
  );

  @override
  void didUpdateWidget(PlaceMap old) {
    super.didUpdateWidget(old);
    // More places were read: all of them should be seen.
    if (_ready && old.places.length != widget.places.length && widget.places.isNotEmpty) {
      _map.fitCamera(_all);
    }
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  void _zoom(double by) => _map.move(_map.camera.center, _map.camera.zoom + by);

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final points = _points;
    return ClipRRect(
      borderRadius: BorderRadius.circular(YfRadii.picture),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              label: widget.places.length == 1
                  ? 'Map with 1 place'
                  : 'Map with ${widget.places.length} places',
              child: FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCameraFit: points.isEmpty ? null : _all,
                  initialZoom: 2,
                  minZoom: 2,
                  maxZoom: 19,
                  backgroundColor: p.raised,
                  onMapReady: () => _ready = true,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'io.github.qap1.yfme',
                    tileProvider: _tiles,
                    tileBuilder: p.isDark ? darkModeTileBuilder : null,
                  ),
                  MarkerLayer(
                    markers: [
                      for (final (i, at) in points.indexed)
                        Marker(
                          point: at,
                          width: YfSize.minTap,
                          height: YfSize.minTap,
                          // The tip of the pin is the place.
                          alignment: Alignment.topCenter,
                          child: YfPress(
                            onTap: widget.onTap == null ? null : () => widget.onTap!(i),
                            radius: YfSize.minTap / 2,
                            label: widget.places[i].name.isEmpty
                                ? 'A place'
                                : widget.places[i].name,
                            child: Icon(PhFill.mapPin, size: 38, color: p.accent),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            PositionedDirectional(
              top: YfSpace.s,
              end: YfSpace.s,
              child: Column(
                spacing: YfSpace.s,
                children: [
                  YfIconButton(
                    icon: Ph.plus,
                    label: 'Closer',
                    color: p.surface,
                    onTap: () => _zoom(1),
                  ),
                  YfIconButton(
                    icon: Ph.minus,
                    label: 'Farther',
                    color: p.surface,
                    onTap: () => _zoom(-1),
                  ),
                ],
              ),
            ),
            PositionedDirectional(
              start: YfSpace.s,
              bottom: 0,
              child: YfPress(
                onTap: widget.onCredit,
                radius: YfRadii.pill,
                child: const SizedBox(
                  height: YfSize.minTap,
                  child: Center(child: YfPill('© OpenStreetMap', onPicture: true)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
