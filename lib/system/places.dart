import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/log.dart';

typedef Spot = ({double lat, double lon});

/// When yfme may know where this device is.
enum PlaceRight { never, whenOpen, always }

/// Where this device is, and the map. A position is used here and kept nowhere, unless the person drops it.
abstract interface class Places {
  /// Where the device is now. Asks for the permission the first time. Throws `AppFailure`: `no_permission`, or
  /// `not_supported` when positions are switched off or nobody knows.
  Future<Spot> here();

  /// What was allowed already. Null when the system would ask now, so that yfme can say before that what it is for.
  Future<PlaceRight?> given();

  /// Asks for what a reminder at a place needs: knowing it while yfme is closed.
  Future<PlaceRight> askAlways();

  /// Where the person can change their mind.
  Future<void> openSettings();

  /// A map with a circle around its middle. [onMoved] gives the new middle after the person moved it. Without [known] it
  /// begins with a whole country, for the person to find the place.
  Widget map({
    required Spot at,
    required bool known,
    required int metres,
    required Color colour,
    required ValueChanged<Spot> onMoved,
    ValueKey<Object>? key,
  });
}

final placesProvider = Provider<Places>((ref) => const SystemPlaces());

/// The system's own position on all five systems, and OpenStreetMap's pictures.
class SystemPlaces implements Places {
  const SystemPlaces();

  static const _wait = Duration(seconds: 15);

  @override
  Future<Spot> here() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const AppFailure('not_supported', why: 'positions are off');
      }
      if (await _ask() == PlaceRight.never) throw const AppFailure('no_permission');
      final p = await Geolocator.getCurrentPosition(
        locationSettings: Platform.isAndroid
            // The phone's own, not the one of Google's services.
            ? AndroidSettings(forceLocationManager: true, timeLimit: _wait)
            : const LocationSettings(timeLimit: _wait),
      );
      return (lat: p.latitude, lon: p.longitude);
    } on AppFailure {
      rethrow;
    } on TimeoutException {
      final p = await Geolocator.getLastKnownPosition(forceAndroidLocationManager: true);
      if (p != null) return (lat: p.latitude, lon: p.longitude);
      throw const AppFailure('not_supported', why: 'no position');
    } on Object catch (e) {
      Log.error('places: no position', e);
      throw const AppFailure('not_supported', why: 'no position');
    }
  }

  Future<PlaceRight> _ask() async {
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    return _right(p);
  }

  static PlaceRight _right(LocationPermission p) => switch (p) {
    LocationPermission.always => PlaceRight.always,
    LocationPermission.whileInUse => PlaceRight.whenOpen,
    _ => PlaceRight.never,
  };

  @override
  Future<PlaceRight?> given() async {
    try {
      final p = await Geolocator.checkPermission();
      return p == LocationPermission.denied ? null : _right(p);
    } on Object {
      // Linux asks nobody.
      return PlaceRight.never;
    }
  }

  @override
  Future<PlaceRight> askAlways() async {
    // Computers do not ring at places.
    if (!Platform.isAndroid && !Platform.isIOS) return PlaceRight.always;
    try {
      final first = await _ask();
      if (first != PlaceRight.whenOpen) return first;
      // Both systems give "always" only to who has "while using" already.
      return _right(await Geolocator.requestPermission());
    } on Object catch (e) {
      Log.error('places: could not ask', e);
      return PlaceRight.never;
    }
  }

  @override
  Future<void> openSettings() => Geolocator.openAppSettings();

  @override
  Widget map({
    required Spot at,
    required bool known,
    required int metres,
    required Color colour,
    required ValueChanged<Spot> onMoved,
    ValueKey<Object>? key,
  }) => PlaceMap(key: key, at: at, known: known, metres: metres, colour: colour, onMoved: onMoved);
}

/// OpenStreetMap, with its credit always to be seen, as its rules ask.
class PlaceMap extends StatefulWidget {
  const PlaceMap({
    super.key,
    required this.at,
    this.known = true,
    required this.metres,
    required this.colour,
    required this.onMoved,
    this.tiles,
  });

  final Spot at;
  final bool known;
  final int metres;
  final Color colour;
  final ValueChanged<Spot> onMoved;

  /// Where the pictures come from. Null is OpenStreetMap.
  final TileProvider? tiles;

  @override
  State<PlaceMap> createState() => _PlaceMapState();
}

class _PlaceMapState extends State<PlaceMap> {
  /// Streets have their names from here on.
  static const _near = 15.0;

  final _map = MapController();
  late LatLng _middle = LatLng(widget.at.lat, widget.at.lon);
  late final TileProvider _tiles = widget.tiles ?? _openStreetMap();

  /// Pictures stay on the disk for two months, so a place that was seen once can be seen offline. That also spares
  /// OpenStreetMap's servers.
  static TileProvider _openStreetMap() => NetworkTileProvider(
    headers: {'User-Agent': 'yfme'},
    silenceExceptions: true,
    cachingProvider: BuiltInMapCachingProvider.getOrCreateInstance(
      maxCacheSize: 200 * 1000 * 1000,
      overrideFreshAge: const Duration(days: 60),
    ),
  );

  @override
  void didUpdateWidget(PlaceMap old) {
    super.didUpdateWidget(old);
    final to = LatLng(widget.at.lat, widget.at.lon);
    if (old.at != widget.at && to != _middle) {
      _middle = to;
      _map.move(to, max(_near, _map.camera.zoom));
    }
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FlutterMap(
    mapController: _map,
    options: MapOptions(
      initialCenter: _middle,
      initialZoom: widget.known ? _near : 5,
      minZoom: 2,
      maxZoom: 19,
      backgroundColor: context.yf.raised,
      interactionOptions: const InteractionOptions(
        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
      ),
      onPositionChanged: (camera, byHand) {
        if (!byHand) return;
        setState(() => _middle = camera.center);
        widget.onMoved((lat: camera.center.latitude, lon: camera.center.longitude));
      },
      onTap: (_, to) {
        _map.move(to, _map.camera.zoom);
        setState(() => _middle = to);
        widget.onMoved((lat: to.latitude, lon: to.longitude));
      },
    ),
    children: [
      if (Platform.environment['YFME_OFFLINE'] != '1')
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          tileProvider: _tiles,
          userAgentPackageName: 'yfme',
          maxNativeZoom: 19,
          tileBuilder: context.yf.isDark ? darkModeTileBuilder : null,
        ),
      CircleLayer(
        circles: [
          CircleMarker(
            point: _middle,
            radius: widget.metres.toDouble(),
            useRadiusInMeter: true,
            color: widget.colour.withValues(alpha: .22),
            borderColor: widget.colour,
            borderStrokeWidth: 2,
          ),
        ],
      ),
    ],
  );
}
