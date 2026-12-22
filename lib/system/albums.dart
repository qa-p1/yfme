import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

import '../core/failure.dart';
import '../core/log.dart';

/// An album of the phone's own gallery.
class Album {
  const Album(this.id, this.name, this.count, {this.all = false});
  final String id;
  final String name;
  final int count;

  /// The one that holds every picture.
  final bool all;
}

/// The albums of a phone, for "the camera sends itself". The setting `albums` keeps `[{id, name}]` of those that were picked.
abstract interface class Albums {
  bool get can;

  /// Whether yfme may see all pictures already.
  Future<bool> get allowed;

  /// Asks the first time. Throws `no_permission`, also when the person let yfme see only some pictures: new ones would never
  /// be among them.
  Future<List<Album>> list();

  /// The page of the system's settings where it can be allowed.
  Future<void> openSettings();
}

final albumsProvider = Provider<Albums>((ref) => const PhoneAlbums());

class PhoneAlbums implements Albums {
  const PhoneAlbums();

  static const _want = PermissionRequestOption(
    androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: true),
  );

  @override
  bool get can => Platform.isAndroid || Platform.isIOS;

  @override
  Future<bool> get allowed async =>
      await PhotoManager.getPermissionState(requestOption: _want) == PermissionState.authorized;

  @override
  Future<List<Album>> list() async {
    if (!can) throw const AppFailure('not_supported', why: 'albums');
    final may = await PhotoManager.requestPermissionExtend(requestOption: _want);
    if (may != PermissionState.authorized) throw const AppFailure('no_permission', why: 'albums');
    try {
      final all = await PhotoManager.getAssetPathList(type: RequestType.common);
      return [
        for (final a in all)
          Album(
            a.id,
            a.name.isEmpty ? 'Without a name' : a.name,
            await a.assetCountAsync,
            all: a.isAll,
          ),
      ];
    } on Object catch (e) {
      Log.error('albums: the gallery did not answer', e);
      throw const AppFailure('unknown');
    }
  }

  @override
  Future<void> openSettings() => PhotoManager.openSetting();
}
