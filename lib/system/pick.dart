import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import 'phone_extras.dart';

/// Somebody from the address book.
class Person {
  const Person({required this.name, this.lines = const [], this.card = ''});
  final String name;

  /// Numbers and addresses, one in a line.
  final List<String> lines;

  /// All of it as a vCard, which every address book reads.
  final String card;
}

/// The system's own pickers. What was picked comes as files for a `Drop`; an empty list means that nothing was.
abstract interface class Picker {
  /// Whether there is an address book to pick from. Without one the person writes the contact down.
  bool get hasContacts;

  Future<List<DropFile>> photos();
  Future<List<DropFile>> videos();
  Future<List<DropFile>> files();
  Future<List<DropFile>> music();
  Future<DropFile?> folder();
  Future<Person?> contact();

  /// Whether yfme may look into the address book already.
  Future<bool> get mayReadContacts;

  /// Whether yfme may ask where this device is without the system asking the person first.
  Future<bool> get mayLocate;

  /// Where this device is now. Throws `no_permission` when the person or the system says no.
  Future<Place> here();

  /// Puts what was only in memory into a file, on its way into the chat.
  Future<String> write(List<int> bytes, String ext);
}

final pickerProvider = Provider<Picker>((ref) => const SystemPicker());

/// A folder of its own for what is only on its way into the chat.
Future<Directory> passing() async =>
    Directory(path.join((await getTemporaryDirectory()).path, 'yfme')).create(recursive: true);

class SystemPicker implements Picker {
  const SystemPicker();

  @override
  bool get hasContacts => Platform.isAndroid || Platform.isIOS;

  @override
  Future<List<DropFile>> photos() => _pick(FileType.image);
  @override
  Future<List<DropFile>> videos() => _pick(FileType.video);
  @override
  Future<List<DropFile>> files() => _pick(FileType.any);
  @override
  Future<List<DropFile>> music() =>
      // On an iPhone the system's own type is the music library, which gives out no files and asks for a right of its own.
      Platform.isAndroid ? _pick(FileType.audio) : _pick(FileType.custom, _sounds);

  static const _sounds = [
    'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'opus', 'aiff', 'aif', 'm4b', 'wma', //
  ];

  Future<List<DropFile>> _pick(FileType type, [List<String>? only]) async {
    final picked = await FilePicker.pickFiles(
      type: type,
      allowedExtensions: only,
      // Any size, original quality: nothing is made smaller or turned into another format on the way.
      darwinOptions: const DarwinOptions(
        assetRepresentationMode: DarwinAssetRepresentationMode.current,
      ),
    );
    return [for (final (i, f) in picked.indexed) await _take(f, i)];
  }

  /// Copies what has only an address, as a folder picked on Android, to where the core can read it. What has a path stays as it is.
  static Future<DropFile> readable(DropFile f) async {
    final uri = f.uri;
    if (uri == null || f.path != null) return f;
    try {
      final got = object(await _share.invokeMethod<Object?>('open', {'uri': uri}));
      final at = str(got['path']);
      if (at.isEmpty) throw const AppFailure('not_found');
      return DropFile(
        path: at,
        name: f.name ?? got['name'] as String?,
        folder: f.folder,
        take: true,
      );
    } on PlatformException catch (e) {
      throw AppFailure(e.code == 'disk_full' ? 'disk_full' : 'not_found');
    } on MissingPluginException {
      throw const AppFailure('not_supported', why: 'address');
    }
  }

  /// The same as in `share_in.dart`.
  static const _share = MethodChannel('io.github.qap1.yfme/share');

  /// On Android a picked file has only an address, which no other part of yfme can read. It is copied in pieces, so that
  /// a film of many gigabytes never lies in memory. iPhones made a copy already, which is moved.
  Future<DropFile> _take(PlatformFile f, int n) async {
    final at = f.path;
    if (at != null) return DropFile(path: at, name: f.name, take: Platform.isIOS);
    final to = File(
      path.join(
        (await passing()).path,
        '${DateTime.now().microsecondsSinceEpoch}-$n${path.extension(f.name)}',
      ),
    );
    final out = to.openWrite();
    try {
      await out.addStream(f.readAsByteStream());
      await out.close();
    } on Object catch (e) {
      Log.error('a picked file could not be read', e);
      await out.close().catchError((Object _) => null);
      if (to.existsSync()) await to.delete();
      final full = e is FileSystemException && const {28, 112}.contains(e.osError?.errorCode);
      throw AppFailure(full ? 'disk_full' : 'not_found');
    }
    return DropFile(path: to.path, name: f.name, take: true);
  }

  @override
  Future<DropFile?> folder() async {
    // yfme's own way there keeps the right to the folder, which an iPhone takes back otherwise before anything was read.
    if (Platform.isIOS) {
      final at = await PhoneChannel().pickFolder();
      return at == null ? null : DropFile(path: at, folder: true);
    }
    final at = await FilePicker.pickDirectory();
    if (at == null) return null;
    return at.scheme == 'file'
        ? DropFile(path: at.toFilePath(), folder: true)
        : DropFile(uri: '$at', folder: true);
  }

  @override
  Future<Person?> contact() async {
    try {
      const wants = {
        ContactProperty.name,
        ContactProperty.phone,
        ContactProperty.email,
        ContactProperty.address,
        ContactProperty.organization,
        ContactProperty.website,
      };
      final may = await FlutterContacts.permissions.request(PermissionType.read);
      if (may != PermissionStatus.granted && may != PermissionStatus.limited) {
        throw const AppFailure('no_permission', why: 'contacts');
      }
      final c = await FlutterContacts.native.showPicker(properties: wants);
      if (c == null) return null;
      return Person(
        name: c.displayName ?? [c.name?.first, c.name?.last].nonNulls.join(' '),
        lines: [
          for (final x in c.phones) x.number,
          for (final x in c.emails) x.address,
          for (final x in c.addresses) ?x.formatted?.replaceAll('\n', ', '),
        ],
        card: FlutterContacts.vCard.export(c),
      );
    } on PlatformException catch (e) {
      Log.error('no contact', e);
      throw const AppFailure('not_supported', why: 'contacts');
    }
  }

  @override
  Future<bool> get mayReadContacts async =>
      switch (await FlutterContacts.permissions.check(PermissionType.read)) {
        PermissionStatus.granted || PermissionStatus.limited => true,
        _ => false,
      };

  @override
  Future<String> write(List<int> bytes, String ext) async {
    final to = File(
      path.join((await passing()).path, '${DateTime.now().microsecondsSinceEpoch}.$ext'),
    );
    await to.writeAsBytes(bytes, flush: true);
    return to.path;
  }

  /// How long the system may take to say whether it is allowed.
  static const _answer = Duration(seconds: 3);

  @override
  Future<bool> get mayLocate async {
    try {
      return switch (await Geolocator.checkPermission().timeout(_answer)) {
        LocationPermission.always || LocationPermission.whileInUse => true,
        _ => false,
      };
    } on Object {
      // A Linux without a service for places, or a Windows whose service never answers.
      return false;
    }
  }

  @override
  Future<Place> here() async {
    try {
      var may = await Geolocator.checkPermission().timeout(_answer);
      if (may == LocationPermission.denied) may = await Geolocator.requestPermission();
      if (may == LocationPermission.denied ||
          may == LocationPermission.deniedForever ||
          !await Geolocator.isLocationServiceEnabled().timeout(_answer)) {
        throw const AppFailure('no_permission', why: 'place');
      }
      final at = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: Duration(seconds: 20)),
      );
      return Place(lat: at.latitude, lon: at.longitude, metres: at.accuracy.round().clamp(20, 500));
    } on AppFailure {
      rethrow;
    } on Object catch (e) {
      Log.error('no place', e);
      throw const AppFailure('not_supported', why: 'place');
    }
  }
}
