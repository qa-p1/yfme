import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core_api.dart';
import '../core/log.dart';

/// Somewhere to go: a point, words that a map can look for, or both.
@immutable
class MapSpot {
  const MapSpot({this.lat, this.lon, this.name = '', this.address = ''});

  factory MapSpot.of(Thing t) {
    final at = t.place;
    final known = at != null && (at.lat != 0 || at.lon != 0);
    return MapSpot(
      lat: known ? at.lat : null,
      lon: known ? at.lon : null,
      name: t.title.trim().isNotEmpty ? t.title.trim() : (at?.name ?? ''),
      address: t.words.trim().replaceAll('\n', ', '),
    );
  }

  final double? lat;
  final double? lon;
  final String name;
  final String address;

  bool get hasPoint => lat != null && lon != null;
  bool get isEmpty => !hasPoint && name.isEmpty && address.isEmpty;

  /// Seven places behind the point are a centimetre.
  String get point => '${_short(lat!)},${_short(lon!)}';

  /// What a map looks for when no point is known.
  String get words => [name, address].where((x) => x.isNotEmpty).join(', ');

  static String _short(double x) =>
      x.toStringAsFixed(7).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');

  @override
  bool operator ==(Object other) =>
      other is MapSpot &&
      other.lat == lat &&
      other.lon == lon &&
      other.name == name &&
      other.address == address;
  @override
  int get hashCode => Object.hash(lat, lon, name, address);
  @override
  String toString() => 'MapSpot($lat, $lon, $name, $address)';
}

/// The maps a person may like better than another. Their links open the app where it is installed, and the browser where not.
enum MapsApp {
  google('google', 'Google Maps'),
  apple('apple', 'Apple Maps'),
  waze('waze', 'Waze'),
  openStreetMap('osm', 'OpenStreetMap'),

  /// Android asks which of its apps to take.
  other('other', 'Another app');

  const MapsApp(this.code, this.label);
  final String code;
  final String label;

  static MapsApp? of(Object? code) => values.where((m) => m.code == code).firstOrNull;

  /// Those a system can open, the one that came with it first.
  static List<MapsApp> on(DeviceKind kind) => switch (kind) {
    DeviceKind.iphone ||
    DeviceKind.ipad ||
    DeviceKind.macos => const [apple, google, waze, openStreetMap],
    // Apple's maps are not made for phones that are not theirs.
    DeviceKind.android => const [google, waze, openStreetMap, other],
    _ => const [google, apple, openStreetMap],
  };

  /// The way there, from where the person is.
  Uri way(MapSpot to) => switch (this) {
    google => Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': to.hasPoint ? to.point : to.words,
    }),
    // Systems before iOS 18.4 and macOS 15.4 read only `daddr`, newer ones `destination`.
    apple => Uri.https('maps.apple.com', '/directions', {
      'destination': to.hasPoint ? to.point : to.words,
      'daddr': to.hasPoint ? to.point : to.words,
    }),
    waze => Uri.https('waze.com', '/ul', {
      if (to.hasPoint) 'll': to.point else 'q': to.words,
      'navigate': 'yes',
    }),
    openStreetMap =>
      to.hasPoint ? Uri.https('www.openstreetmap.org', '/directions', {'to': to.point}) : see(to),
    other => see(to),
  };

  /// Only where it is.
  Uri see(MapSpot at) => switch (this) {
    google => Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': at.hasPoint ? at.point : at.words,
    }),
    apple =>
      at.hasPoint
          ? Uri.https('maps.apple.com', '/place', {
              'coordinate': at.point,
              if (at.name.isNotEmpty) 'name': at.name,
              'll': at.point,
              'q': at.name.isEmpty ? at.point : at.name,
            })
          : Uri.https('maps.apple.com', '/search', {'query': at.words, 'q': at.words}),
    waze => Uri.https('waze.com', '/ul', {if (at.hasPoint) 'll': at.point else 'q': at.words}),
    openStreetMap =>
      at.hasPoint
          ? Uri(
              scheme: 'https',
              host: 'www.openstreetmap.org',
              path: '/',
              queryParameters: {'mlat': '${at.lat}', 'mlon': '${at.lon}'},
              fragment: 'map=17/${at.lat}/${at.lon}',
            )
          : Uri.https('www.openstreetmap.org', '/search', {'query': at.words}),
    // The name stands in brackets behind the point, so it can have none of its own.
    other => Uri.parse(
      at.hasPoint
          ? 'geo:0,0?q=${at.point}${at.name.isEmpty ? '' : '(${Uri.encodeComponent(at.name.replaceAll(RegExp('[()]'), ' ').trim())})'}'
          : 'geo:0,0?q=${Uri.encodeComponent(at.words)}',
    ),
  };
}

// ---- what a link or a line says ----

const _number = r'(-?\d{1,3}(?:\.\d+)?)';
final _pair = RegExp('^\\s*$_number\\s*[,;\\s]\\s*$_number\\s*\$');
final _degrees = RegExp(
  r'''^\s*(\d{1,3}(?:\.\d+)?)\s*°?\s*([NS])[,;\s]+(\d{1,3}(?:\.\d+)?)\s*°?\s*([EW])\s*$''',
  caseSensitive: false,
);
final _pin = RegExp('!3d$_number!4d$_number');
final _middle = RegExp('@$_number,$_number');
final _link = RegExp(r'(?:https?://|geo:)\S+', caseSensitive: false);

MapSpot? _at(String? lat, String? lon, {String name = '', String address = ''}) {
  final (a, b) = (double.tryParse(lat ?? ''), double.tryParse(lon ?? ''));
  if (a == null || b == null || a.abs() > 90 || b.abs() > 180 || a == 0 && b == 0) return null;
  return MapSpot(lat: a, lon: b, name: name, address: address);
}

MapSpot? _paired(String? text, {String name = '', String address = ''}) {
  final m = _pair.firstMatch(text ?? '');
  return m == null ? null : _at(m[1], m[2], name: name, address: address);
}

/// Whether a link belongs to a map.
bool isMapLink(Uri link) {
  if (link.scheme == 'geo') return true;
  final host = link.host.toLowerCase();
  final path = link.path.toLowerCase();
  bool of(String name) => host == name || host.endsWith('.$name');
  return switch (host) {
    'maps.app.goo.gl' ||
    'maps.apple.com' ||
    'maps.apple' ||
    'wego.here.com' ||
    'share.here.com' => true,
    'goo.gl' => path.startsWith('/maps'),
    'waze.com' || 'www.waze.com' => path.startsWith('/ul') || path.contains('/live-map'),
    _ when host.startsWith('maps.google.') => true,
    _ when RegExp(r'^(www\.)?google\.[a-z.]+$').hasMatch(host) => path.startsWith('/maps'),
    _ when of('openstreetmap.org') || of('osm.org') => _onOpenStreetMap(link) != null,
    _ => false,
  };
}

MapSpot? _onOpenStreetMap(Uri link) {
  final q = link.queryParameters;
  final marked = _at(q['mlat'], q['mlon']) ?? _paired(q['to']);
  if (marked != null) return marked;
  final map = RegExp('map=\\d+(?:\\.\\d+)?/$_number/$_number').firstMatch(link.fragment);
  return map == null ? null : _at(map[1], map[2]);
}

/// The place that a link of a map, `geo:` or two numbers stand for. Null when they say none. Asks nobody.
MapSpot? spotIn(String text) {
  final said = text.trim();
  if (_paired(said) case final MapSpot s) return s;
  if (_degrees.firstMatch(said) case final m?) {
    return _at(
      '${m[2]!.toUpperCase() == 'S' ? '-' : ''}${m[1]}',
      '${m[4]!.toUpperCase() == 'W' ? '-' : ''}${m[3]}',
    );
  }
  final found = _link.firstMatch(said);
  final link = found == null ? null : Uri.tryParse(found[0]!);
  return link == null ? null : _inLink(link);
}

/// The first link in a text that a map made.
Uri? mapLinkIn(String text) =>
    _link.allMatches(text).map((m) => Uri.tryParse(m[0]!)).nonNulls.where(isMapLink).firstOrNull;

MapSpot? _inLink(Uri link) {
  if (link.scheme.toLowerCase() == 'geo') return _inGeo(link);
  if (!isMapLink(link)) return null;
  final Map<String, String> q;
  try {
    q = link.queryParameters;
  } on FormatException {
    return null;
  }
  if (link.host.contains('openstreetmap') || link.host.contains('osm.org')) {
    return _onOpenStreetMap(link);
  }
  // `/maps/place/<name>/@…` and `/maps/search/<words>`
  final parts = link.pathSegments;
  final i = parts.indexWhere((s) => s == 'place' || s == 'search');
  var name = i >= 0 && i + 1 < parts.length ? parts[i + 1].replaceAll('+', ' ').trim() : '';
  if (name.startsWith('@') || name.startsWith('data=') || _pair.hasMatch(name)) name = '';
  final address = (q['address'] ?? '').trim();
  if ((q['name'] ?? '').trim().isNotEmpty) name = q['name']!.trim();
  // The words beside a point are its name.
  for (final key in const ['q', 'query']) {
    final v = (q[key] ?? '').trim();
    if (name.isEmpty && v.isNotEmpty && !_pair.hasMatch(v)) name = v;
  }
  final whole = Uri.decodeFull(link.toString().replaceAll(RegExp('%(?![0-9A-Fa-f]{2})'), '%25'));
  // The pin itself stands behind the middle of the picture, and the last one is what was looked for.
  if (_pin.allMatches(whole).lastOrNull case final m?) {
    if (_at(m[1], m[2], name: name, address: address) case final MapSpot s) return s;
  }
  const points = [
    'coordinate', 'll', 'destination', 'daddr', 'q', 'query', 'sll', 'center', 'to', 'map', //
  ];
  for (final key in points) {
    final v = q[key]?.replaceFirst(RegExp(r'^ll\.'), '');
    // HERE puts how near it is behind the point.
    final two = v?.split(',').take(2).join(',');
    if (_paired(two, name: name, address: address) case final MapSpot s) return s;
  }
  if (_middle.firstMatch(whole) case final m?) {
    if (_at(m[1], m[2], name: name, address: address) case final MapSpot s) return s;
  }
  for (final key in const ['destination', 'daddr']) {
    if (name.isEmpty) name = (q[key] ?? '').trim();
  }
  return name.isEmpty && address.isEmpty ? null : MapSpot(name: name, address: address);
}

MapSpot? _inGeo(Uri link) {
  final rest = link.toString().substring(4);
  final cut = rest.indexOf('?');
  final at = (cut < 0 ? rest : rest.substring(0, cut)).split(';').first;
  var q = '';
  if (cut >= 0) {
    for (final part in rest.substring(cut + 1).split('&')) {
      if (part.startsWith('q=')) q = _plain(part.substring(2));
    }
  }
  final named = RegExp(r'^([^(]*)\((.*)\)$').firstMatch(q);
  final name = named?[2]?.trim() ?? '';
  final point = _paired(named?[1] ?? q, name: name) ?? _paired(at.split(',').take(2).join(','));
  if (point != null) {
    return name.isEmpty && q.isNotEmpty && !_pair.hasMatch(q) && named == null
        ? MapSpot(lat: point.lat, lon: point.lon, name: q)
        : point;
  }
  return q.isEmpty ? null : MapSpot(name: q);
}

String _plain(String s) {
  try {
    return Uri.decodeQueryComponent(s);
  } on ArgumentError {
    return s;
  }
}

/// Finds out what place a link means.
abstract interface class MapLinks {
  /// Looks at the link itself first. The short ones that maps give out say nothing, so their site is asked where they lead.
  /// Throws `not_found` when there is no place in it, `offline` when nobody can be asked.
  Future<MapSpot> read(String text);
}

final mapLinksProvider = Provider<MapLinks>((ref) => const SystemMapLinks());

class SystemMapLinks implements MapLinks {
  const SystemMapLinks();

  static const _wait = Duration(seconds: 12);
  static const _most = 6;

  /// A page that names its picture of the map says the point there.
  static final _shown = RegExp(
    r'(?:center|markers|ll)=(-?\d{1,3}\.\d{3,})(?:%2C|,)(-?\d{1,3}\.\d{3,})',
    caseSensitive: false,
  );

  @override
  Future<MapSpot> read(String text) async {
    final plain = spotIn(text);
    if (plain != null && plain.hasPoint) return plain;
    var link = mapLinkIn(text);
    if (link == null) {
      if (plain != null) return plain;
      throw const AppFailure('not_found', why: 'no map link');
    }
    if (Platform.environment['YFME_OFFLINE'] == '1') {
      if (plain != null) return plain;
      throw const AppFailure('offline');
    }
    var best = plain;
    final client = HttpClient()
      ..connectionTimeout = _wait
      ..userAgent = 'yfme';
    try {
      for (var i = 0; i < _most; i++) {
        final ask = await client.getUrl(link!).timeout(_wait);
        ask.followRedirects = false;
        final got = await ask.close().timeout(_wait);
        final to = got.headers.value(HttpHeaders.locationHeader);
        if (to == null) {
          final body = await _begin(got).timeout(_wait);
          if (_shown.firstMatch(body) case final m?) {
            final at = _at(m[1], m[2], name: best?.name ?? '', address: best?.address ?? '');
            if (at != null) return at;
          }
          break;
        }
        await got.drain<void>().timeout(_wait);
        var next = link.resolve(to);
        // In Europe Google asks about cookies first, and says where it would go on.
        final on = next.host.startsWith('consent.') ? next.queryParameters['continue'] : null;
        if (on != null) next = Uri.parse(on);
        // Not a map any more: a page to sign in, for example.
        if (!isMapLink(next) || !const {'https', 'http'}.contains(next.scheme)) break;
        final spot = _inLink(next);
        if (spot != null && spot.hasPoint) return spot;
        best = spot ?? best;
        link = next;
      }
    } on Object catch (e) {
      // The link is what a person kept, so only the kind of trouble is written down.
      Log.warn('maps: a link could not be read, ${e.runtimeType}');
      if (best == null) throw const AppFailure('offline');
    } finally {
      client.close(force: true);
    }
    if (best == null) throw const AppFailure('not_found', why: 'no place in the link');
    return best;
  }

  /// The first half megabyte, where a page says what it is about.
  static Future<String> _begin(HttpClientResponse got) async {
    final bytes = BytesBuilder(copy: false);
    await for (final part in got) {
      bytes.add(part);
      if (bytes.length > 512 * 1024) break;
    }
    return utf8.decode(bytes.takeBytes(), allowMalformed: true);
  }
}
