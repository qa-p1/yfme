/// Sign-ins for sites that only show media to signed-in accounts.
///
/// Phones: the user signs in inside yfdm's own browser; its cookies are saved
/// to a cookie file the extractor reads. Desktop: yfdm reads the sign-in from
/// the user's own browser (Firefox, Chrome, Edge, Safari, Brave) on request.
library;

import 'dart:io';

import 'package:flutter/services.dart';

class Cookie {
  Cookie({
    required this.domain,
    required this.name,
    required this.value,
    this.path = '/',
    this.secure = true,
    this.expires,
  });
  final String domain;
  final String name;
  final String value;
  final String path;
  final bool secure;
  final int? expires;
}

class SignIns {
  SignIns(this.file);
  static late SignIns instance;
  final File file;
  static const _channel = MethodChannel('yfdm/cookies');

  /// Browser to borrow sign-ins from on desktop ("firefox", "chrome"...).
  String? browser;

  String? get cookieFile =>
      file.existsSync() && file.lengthSync() > 0 ? file.path : null;

  static bool get inAppBrowser => Platform.isAndroid || Platform.isIOS;

  /// Copy the in-app browser's cookies for `url`'s site into the cookie file.
  Future<int> captureFrom(String url) async {
    final host = Uri.parse(url).host;
    final list =
        await _channel.invokeListMethod<Map>('get', {'url': url}) ?? const [];
    final fresh = list
        .map(
          (m) => Cookie(
            domain: (m['domain'] as String?)?.isNotEmpty == true
                ? m['domain'] as String
                : '.${_site(host)}',
            name: '${m['name']}',
            value: '${m['value']}',
            path: (m['path'] as String?) ?? '/',
            secure: m['secure'] as bool? ?? true,
            expires: (m['expires'] as num?)?.toInt(),
          ),
        )
        .toList();
    if (fresh.isEmpty) return 0;
    final keep = _read()
        .where(
          (c) => !fresh.any((f) => f.domain == c.domain && f.name == c.name),
        )
        .toList();
    _write([...keep, ...fresh]);
    return fresh.length;
  }

  void forget() {
    if (file.existsSync()) file.deleteSync();
    browser = null;
  }

  /// example.co.uk -> example.co.uk, www.instagram.com -> instagram.com
  static String _site(String host) {
    final parts = host.split('.');
    if (parts.length <= 2) return host;
    final tail2 = parts.sublist(parts.length - 2).join('.');
    if (RegExp(r'^(co|com|org|net|ac|gov)\.[a-z]{2}$').hasMatch(tail2)) {
      return parts.sublist(parts.length - 3).join('.');
    }
    return tail2;
  }

  List<Cookie> _read() {
    if (!file.existsSync()) return [];
    final out = <Cookie>[];
    for (final line in file.readAsLinesSync()) {
      if (line.startsWith('#') || line.trim().isEmpty) continue;
      final f = line.split('\t');
      if (f.length < 7) continue;
      out.add(
        Cookie(
          domain: f[0],
          path: f[2],
          secure: f[3] == 'TRUE',
          expires: int.tryParse(f[4]),
          name: f[5],
          value: f[6],
        ),
      );
    }
    return out;
  }

  void _write(List<Cookie> cookies) {
    final later =
        DateTime.now().add(const Duration(days: 180)).millisecondsSinceEpoch ~/
        1000;
    final b = StringBuffer('# Netscape HTTP Cookie File\n');
    for (final c in cookies) {
      final dom = c.domain;
      final sub = dom.startsWith('.') ? 'TRUE' : 'FALSE';
      final exp = (c.expires == null || c.expires! <= 0) ? later : c.expires!;
      b.writeln(
        [
          dom,
          sub,
          c.path,
          c.secure ? 'TRUE' : 'FALSE',
          '$exp',
          c.name,
          c.value,
        ].join('\t'),
      );
    }
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(b.toString());
  }
}
