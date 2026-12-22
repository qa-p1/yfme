import '../core/models.dart';

/// The words in a thing: said, read off a picture or a page, or written.
String wordsIn(Thing t) {
  if (t.said.isNotEmpty) return t.said.map((s) => s.text).join(' ');
  final read = t.text('read').trim();
  if (read.isNotEmpty) return read;
  return t.words.trim().isNotEmpty ? t.words.trim() : (t.link?.caption ?? '').trim();
}
