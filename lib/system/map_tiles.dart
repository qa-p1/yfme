import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where a map's pictures come from. A new one for each map, because the map closes it. Those that were seen are kept
/// in the cache of the app, so a map that was opened once also shows without a connection.
final mapTilesProvider = Provider<TileProvider Function()>(
  (_) =>
      () => NetworkTileProvider(silenceExceptions: true),
);
