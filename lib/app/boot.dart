import '../src/rust/api.dart' as rust;
import '../src/rust/frb_generated.dart';

/// Loads the Rust library and gives its version.
Future<String> startRust() async {
  await RustLib.init();
  return rust.version();
}
