import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Kotlin looks for codes in text messages before the core runs, so it has the core's words a second time.
void main() {
  Set<String> words(String file, RegExp list) =>
      RegExp(r'"((?:[^"\\]|\\.)+)"')
          .allMatches(list.firstMatch(File(file).readAsStringSync())!.group(1)!)
          .map((m) => m.group(1)!.replaceAll(r'\$', r'$'))
          .toSet();
  const rust = 'rust/core/src/facts.rs';
  const kotlin = 'android/app/src/main/kotlin/io/github/qap1/yfme/Codes.kt';

  for (final name in ['CODE', 'NOT_CODE']) {
    test('Kotlin and Rust know the same words: $name', () {
      final a = words(rust, RegExp('const $name: &\\[&str\\] = &\\[(.*?)\\];', dotAll: true));
      final b = words(kotlin, RegExp('val $name = listOf\\((.*?)\n    \\)', dotAll: true));
      expect(a, isNotEmpty);
      expect(b, a);
    });
  }
}
