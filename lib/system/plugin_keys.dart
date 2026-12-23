import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/core_api.dart';
import '../core/log.dart';

/// What only the person knows and a plugin needs, like a key for Notion. It lies in the system's safe. The core holds it in
/// memory only, so the app hands all of them over at each start.
abstract interface class PluginKeys {
  /// The names of the keys that are there, never what they are.
  Future<Set<String>> namesOf(String plugin);
  Future<void> keep(CoreApi core, String plugin, String name, String value);
  Future<void> forget(String plugin);

  /// Once at each start.
  Future<void> giveAll(CoreApi core);
}

final pluginKeysProvider = Provider<PluginKeys>((ref) => const SafeKeys());

class SafeKeys implements PluginKeys {
  const SafeKeys([
    this._safe = const FlutterSecureStorage(
      iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    ),
  ]);
  final FlutterSecureStorage _safe;

  static const _name = 'plugin_keys';

  Future<Map<String, Object?>> _all() async {
    try {
      return object(jsonDecode(await _safe.read(key: _name) ?? '{}'));
    } on Object catch (e) {
      Log.error('plugins: the safe did not open', e);
      return const {};
    }
  }

  @override
  Future<Set<String>> namesOf(String plugin) async => object((await _all())[plugin]).keys.toSet();

  @override
  Future<void> keep(CoreApi core, String plugin, String name, String value) async {
    await core.run(PluginSecret(plugin, name, value));
    final all = await _all();
    try {
      await _safe.write(
        key: _name,
        value: jsonEncode({
          ...all,
          plugin: {...object(all[plugin]), name: value},
        }),
      );
    } on Object catch (e) {
      Log.error('plugins: the safe did not take a key', e);
      throw const AppFailure('not_supported', why: 'safe');
    }
  }

  @override
  Future<void> forget(String plugin) async {
    try {
      await _safe.write(key: _name, value: jsonEncode({...await _all()}..remove(plugin)));
    } on Object catch (e) {
      Log.error('plugins: the safe did not let go', e);
    }
  }

  @override
  Future<void> giveAll(CoreApi core) async {
    // Opening the safe may ask for a password, so only who has plugins is asked.
    if (listOf((await core.ask(const Ask('plugins')))['plugins'], object).isEmpty) return;
    for (final MapEntry(key: plugin, value: keys) in (await _all()).entries) {
      for (final MapEntry(key: name, :value) in object(keys).entries) {
        await core.run(PluginSecret(plugin, name, str(value)));
      }
    }
  }
}
