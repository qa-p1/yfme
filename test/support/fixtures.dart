import 'dart:convert';
import 'dart:io';

import 'package:yfme/core/json.dart';

/// The files both languages read, by name: `commands`, `events`, `things`, `asks`, `state`.
Map<String, Map<String, Object?>> fixtures(String folder) => {
  for (final f in Directory('test/fixtures/$folder').listSync().whereType<File>())
    f.uri.pathSegments.last.replaceFirst('.json', ''): object(jsonDecode(f.readAsStringSync())),
};

/// Without what is null: one side leaves it out, the other writes it.
Object? bare(Object? v) => switch (v) {
  final Map<Object?, Object?> m => {
    for (final e in m.entries)
      if (e.value != null) e.key: bare(e.value),
  },
  final List<Object?> l => [for (final x in l) bare(x)],
  _ => v,
};
