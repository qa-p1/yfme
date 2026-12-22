import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core_api.dart';

/// "Try again" for a link that could not be saved. The app gives `Saver.save` here once the saver runs. Until then the
/// core saves the page behind the link itself.
final saveAgainProvider = Provider<Future<void> Function(String thing, String url)>((ref) {
  final core = ref.watch(coreProvider);
  return (thing, url) => core.run(SavePage(thing, url));
});
