import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/failure.dart';
import '../core/log.dart';

typedef Asked = Future<ProcessResult> Function(String program, List<String> args);

/// Whether the disk that yfme's folder lies on is encrypted, asked of the system without administrator rights. Null when the
/// system does not say: then yfme says nothing either.
class DiskLock {
  DiskLock({String? system, Asked? ask})
    : _system = system ?? Platform.operatingSystem,
      _ask = ask ?? Process.run;

  final String _system;
  final Asked _ask;

  /// A drive that sleeps, or a program that waits for something, must not hold up the page.
  static const _most = Duration(seconds: 12);

  Future<bool?> encrypted(String folder) async {
    try {
      return await switch (_system) {
        'windows' => _windows(folder),
        'macos' => _mac(),
        'linux' => _linux(folder),
        _ => Future<bool?>.value(),
      }.timeout(_most);
    } on Object catch (e) {
      Log.info('disk lock: the system does not say: ${e.runtimeType}');
      return null;
    }
  }

  /// Of several folders: false when one of them lies open.
  Future<bool?> all(Iterable<String> folders) async {
    final said = [for (final f in folders) await encrypted(f)];
    return said.contains(false) ? false : (said.contains(null) ? null : true);
  }

  /// Where it can be turned on. Null on Linux: there it is chosen when the system is installed.
  Uri? get settings => switch (_system) {
    'windows' => Uri.parse('ms-settings:deviceencryption'),
    'macos' => Uri.parse(
      'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?FileVault',
    ),
    _ => null,
  };

  Future<void> openSettings() async {
    if (settings case final to?) {
      if (!await launchUrl(to)) throw const AppFailure('not_supported', why: 'settings');
    }
  }

  /// What a program says, or null when it is not there or did not work.
  Future<String?> _said(String program, List<String> args) async {
    try {
      final r = await _ask(program, args);
      return r.exitCode == 0 ? '${r.stdout}'.trim() : null;
    } on ProcessException {
      return null;
    }
  }

  /// What the file manager shows as the lock on a drive. 1 is on, 2 is off. The others, like being encrypted right now or
  /// waiting for an account, are neither.
  Future<bool?> _windows(String folder) async {
    final drive = RegExp('^([A-Za-z]):').firstMatch(folder)?.group(1);
    if (drive == null) return null;
    final said = await _said('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      "(New-Object -ComObject Shell.Application).NameSpace('$drive:')"
          ".Self.ExtendedProperty('System.Volume.BitLockerProtection')",
    ]);
    return switch (said) {
      '1' => true,
      '2' => false,
      _ => null,
    };
  }

  Future<bool?> _mac() async {
    final said = await _said('/usr/bin/fdesetup', ['status']) ?? '';
    // "FileVault is On." While it is still at it a second line says how far.
    if (said.contains('FileVault is On')) return true;
    if (said.contains('FileVault is Off')) return said.contains('in progress') ? null : false;
    return null;
  }

  /// The disk itself, or one that it lies on, is a `crypt` one.
  Future<bool?> _linux(String folder) async {
    // Some lock a folder and not the disk.
    final attributes = await _said('lsattr', ['-d', folder]);
    if (attributes?.split(' ').first.contains('E') ?? false) return true;
    final from = await _said('findmnt', ['-n', '-o', 'SOURCE', '-T', folder]);
    // `/dev/mapper/root[/@home]` on Btrfs.
    final disk = from?.split('\n').first.split('[').first ?? '';
    // Other kinds, like ZFS or a folder over the network, lock in their own way.
    if (!disk.startsWith('/dev/')) return null;
    final tree = await _said('lsblk', ['-J', '-s', '-o', 'NAME,TYPE', disk]);
    if (tree == null || tree.isEmpty) return null;
    final types = <String>{};
    void walk(Object? all) {
      if (all is! List) return;
      for (final d in all.whereType<Map<String, Object?>>()) {
        types.add('${d['type']}');
        walk(d['children']);
      }
    }

    walk((jsonDecode(tree) as Map<String, Object?>)['blockdevices']);
    if (types.contains('crypt')) return true;
    // A file used as a disk may lie on one that is encrypted.
    return types.isEmpty || types.contains('loop') ? null : false;
  }
}

final diskLockProvider = Provider<DiskLock>((ref) => DiskLock());

/// Whether the disk under yfme's folders is encrypted. Null when it is not known. The app's start says where they are.
final diskLockedProvider = FutureProvider<bool?>((ref) async => null, retry: (_, _) => null);
