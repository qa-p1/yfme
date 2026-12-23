import 'package:flutter/foundation.dart';

import 'maps.dart';
import 'pick.dart';

/// A Wi-Fi with its password, as the codes on routers and in cafés say it: `WIFI:T:WPA;S:name;P:password;;`.
@immutable
class WifiNet {
  const WifiNet({required this.name, this.password = '', this.type = 'WPA', this.hidden = false});

  final String name;
  final String password;

  /// `WPA`, `WEP`, `SAE` or `nopass`.
  final String type;

  /// It does not say its name by itself.
  final bool hidden;

  /// Null when the text is not one.
  static WifiNet? of(String text) {
    final said = text.trim();
    if (said.length < 5 || said.substring(0, 5).toUpperCase() != 'WIFI:') return null;
    final f = _fields(said.substring(5));
    final name = _bare(f['S'] ?? '');
    if (name.isEmpty) return null;
    final password = _bare(f['P'] ?? '');
    final type = f['T'] ?? '';
    return WifiNet(
      name: name,
      password: password,
      type: type.isEmpty ? (password.isEmpty ? 'nopass' : 'WPA') : type,
      hidden: (f['H'] ?? '').toLowerCase() == 'true',
    );
  }

  /// What a camera reads to join it.
  String get code => [
    'WIFI:T:${password.isEmpty ? 'nopass' : type};',
    'S:${_safe(name)};',
    if (password.isNotEmpty) 'P:${_safe(password)};',
    if (hidden) 'H:true;',
    ';',
  ].join();

  static String _safe(String s) => s.replaceAllMapped(RegExp(r'[\\;,":]'), (m) => '\\${m[0]}');

  /// Some write a name in quotes when it could be read as a number.
  static String _bare(String s) =>
      s.length > 2 && s.startsWith('"') && s.endsWith('"') ? s.substring(1, s.length - 1) : s;

  @override
  bool operator ==(Object other) =>
      other is WifiNet &&
      other.name == name &&
      other.password == password &&
      other.type == type &&
      other.hidden == hidden;
  @override
  int get hashCode => Object.hash(name, password, type, hidden);
}

/// `K:value;` one after the other, where a backslash keeps the next letter as it is. The first of a name counts.
Map<String, String> _fields(String s) {
  final out = <String, String>{};
  var name = '';
  final now = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (c == r'\' && i + 1 < s.length) {
      now.write(s[++i]);
    } else if (c == ':' && name.isEmpty) {
      name = '$now'.trim().toUpperCase();
      now.clear();
    } else if (c == ';') {
      if (name.isNotEmpty) out.putIfAbsent(name, () => '$now');
      name = '';
      now.clear();
    } else {
      now.write(c);
    }
  }
  if (name.isNotEmpty) out.putIfAbsent(name, () => '$now');
  return out;
}

/// Somebody on a visiting card: a vCard, or the short `MECARD:` of some codes. Null when the text is neither.
Person? personIn(String text) {
  final said = text.trim();
  final start = said.length < 11 ? said.toUpperCase() : said.substring(0, 11).toUpperCase();
  if (start.startsWith('MECARD:')) {
    final f = _fields(said.substring(7));
    final name = (f['N'] ?? '').split(',').map((x) => x.trim()).toList().reversed.join(' ').trim();
    if (name.isEmpty) return null;
    final lines = [
      for (final k in const ['TEL', 'EMAIL', 'ADR', 'URL'])
        if ((f[k] ?? '').trim().isNotEmpty) f[k]!.trim(),
    ];
    return Person(
      name: name,
      lines: lines,
      card: cardOf(name, phone: f['TEL'] ?? '', mail: f['EMAIL'] ?? ''),
    );
  }
  if (!start.startsWith('BEGIN:VCARD')) return null;
  // A line that begins with a space goes on with the one before.
  final all = said.replaceAll('\r\n', '\n').replaceAll(RegExp(r'\n[ \t]'), '').split('\n');
  var name = '';
  var parts = '';
  final (phones, mails, places, sites) = (<String>[], <String>[], <String>[], <String>[]);
  for (final line in all) {
    final cut = line.indexOf(':');
    if (cut < 0) continue;
    final what = line.substring(0, cut).split(';').first.split('.').last.toUpperCase();
    final raw = line.substring(cut + 1).trim();
    if (raw.isEmpty) continue;
    String joined(String by) => raw
        .split(RegExp(r'(?<!\\);'))
        .map((x) => _plain(x).trim())
        .where((x) => x.isNotEmpty)
        .join(by);
    switch (what) {
      case 'FN':
        name = _plain(raw);
      case 'N':
        final n = raw.split(RegExp(r'(?<!\\);')).map((x) => _plain(x).trim()).toList();
        parts = [n.elementAtOrNull(1), n.first].nonNulls.where((x) => x.isNotEmpty).join(' ');
      case 'TEL':
        phones.add(_plain(raw).replaceFirst(RegExp('^tel:', caseSensitive: false), ''));
      case 'EMAIL':
        mails.add(_plain(raw));
      case 'ADR':
        places.add(joined(', '));
      case 'URL':
        sites.add(_plain(raw));
    }
  }
  if (name.isEmpty) name = parts;
  final lines = {...phones, ...mails, ...places, ...sites}.where((x) => x.isNotEmpty).toList();
  if (name.isEmpty) name = lines.firstOrNull ?? '';
  return name.isEmpty ? null : Person(name: name, lines: lines, card: '$said\n');
}

String _plain(String s) =>
    s.replaceAllMapped(RegExp(r'\\(.)'), (m) => const {'n': ', ', 'N': ', '}[m[1]] ?? m[1]!);

/// A vCard with what every address book reads.
String cardOf(String name, {String phone = '', String mail = '', String address = ''}) {
  String safe(String s) => s.replaceAllMapped(RegExp(r'[\\;,]'), (m) => '\\${m[0]}');
  return [
    'BEGIN:VCARD',
    'VERSION:3.0',
    'N:;${safe(name)};;;',
    'FN:${safe(name)}',
    if (phone.isNotEmpty) 'TEL:${safe(phone)}',
    if (mail.isNotEmpty) 'EMAIL:${safe(mail)}',
    if (address.isNotEmpty) 'ADR:;;${safe(address)};;;;',
    'END:VCARD',
    '',
  ].join('\r\n');
}

/// What one line of a contact is good for.
enum ReachBy { phone, mail, site, address }

ReachBy reachBy(String line) {
  final s = line.trim();
  if (RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(s)) return ReachBy.mail;
  if (RegExp(r'^(https?://|www\.)\S+$', caseSensitive: false).hasMatch(s)) return ReachBy.site;
  final digits = s.replaceAll(RegExp(r'\D'), '');
  if (digits.length >= 3 && RegExp(r'^[+()\d\s./,;*#x-]+$').hasMatch(s)) return ReachBy.phone;
  return ReachBy.address;
}

/// The number alone, as a phone dials it.
String dialled(String line) => line.replaceAll(RegExp(r'[^\d+*#,;]'), '');

/// What a code says, by what can be done with it.
sealed class CodeSaid {
  const CodeSaid();

  static CodeSaid of(String text) {
    final said = text.trim();
    if (WifiNet.of(said) case final WifiNet w) return CodeSaidWifi(w);
    if (personIn(said) case final Person who) return CodeSaidPerson(who);
    final link = said.contains(RegExp(r'\s')) ? null : Uri.tryParse(said);
    if (link != null) {
      switch (link.scheme.toLowerCase()) {
        case 'geo':
          if (spotIn(said) case final MapSpot spot) return CodeSaidPlace(spot);
        case 'http' || 'https' when link.host.isNotEmpty:
          if (link.host == 'qa-p1.github.io' && link.fragment.startsWith('p=')) {
            return const CodeSaidDevice();
          }
          return CodeSaidLink(link);
        case 'tel':
          return CodeSaidText(Uri.decodeComponent(link.path));
        case 'mailto':
          return CodeSaidText(Uri.decodeComponent(link.path));
      }
      if (RegExp(r'^www\.\S+\.\S+$', caseSensitive: false).hasMatch(said)) {
        return CodeSaidLink(Uri.parse('https://$said'));
      }
    }
    return CodeSaidText(said);
  }
}

class CodeSaidLink extends CodeSaid {
  const CodeSaidLink(this.link);
  final Uri link;
}

class CodeSaidWifi extends CodeSaid {
  const CodeSaidWifi(this.wifi);
  final WifiNet wifi;
}

class CodeSaidPerson extends CodeSaid {
  const CodeSaidPerson(this.who);
  final Person who;
}

class CodeSaidPlace extends CodeSaid {
  const CodeSaidPlace(this.spot);
  final MapSpot spot;
}

/// The code that another yfme shows to be added.
class CodeSaidDevice extends CodeSaid {
  const CodeSaidDevice();
}

class CodeSaidText extends CodeSaid {
  const CodeSaidText(this.text);
  final String text;
}
