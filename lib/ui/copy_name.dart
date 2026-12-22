import '../core/models.dart';

/// What a copy is called in a list.
String copyName(Thing t) {
  switch (t.text('clip')) {
    case 'picture':
      return t.title.isNotEmpty ? t.title : 'Picture';
    case 'files':
      final files = t.mains.toList();
      if (files.isEmpty) return 'Files';
      return files.length == 1
          ? files.first.name
          : '${files.first.name} and ${files.length - 1} more';
    case 'link':
      return t.words.trim().replaceFirst(RegExp(r'^https?://(www\.)?'), '');
    default:
      return t.words.trim().replaceAll(RegExp(r'\s*\n\s*'), ' ');
  }
}
