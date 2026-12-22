import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../saver/models.dart' show LinkLook;

export '../saver/models.dart' show LinkLook;

/// Looks at a link before it is kept: first its title and picture, then what it is and how large. The app gives `Saver.looks`
/// here once the saver runs. Until then a link is only its address.
final lookAtProvider = Provider<Stream<LinkLook> Function(String url)>(
  (_) =>
      (url) => Stream.value(LinkLook(url: url, site: siteOf(url), sure: true)),
);

/// `tinylife.example`, without what stands before and behind it.
String siteOf(String url) => (Uri.tryParse(url)?.host ?? '').replaceFirst(RegExp(r'^www\.'), '');
