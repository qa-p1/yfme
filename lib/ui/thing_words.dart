import '../core/models.dart';

/// A Wi-Fi with its password. What is written in it is for a camera, and stands nowhere as it is.
bool isWifi(Thing t) => t.kind == 'code' && t.words.startsWith('WIFI:');

/// One line for a Wi-Fi, in place of its words.
const wifiLine = 'Wi-Fi, with a code to join';

/// The card of a shop, with the code that its till scans: `bars` or `qr` in the field `card`.
bool isShopCard(Thing t) => t.kind == 'code' && t.text('card').isNotEmpty;

/// The words in a thing: said, read off a picture or a page, or written.
String wordsIn(Thing t) {
  if (t.said.isNotEmpty) return t.said.map((s) => s.text).join(' ');
  final read = t.text('read').trim();
  if (read.isNotEmpty) return read;
  return t.words.trim().isNotEmpty ? t.words.trim() : (t.link?.caption ?? '').trim();
}
