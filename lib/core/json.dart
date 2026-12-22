import 'package:flutter/foundation.dart';

// `lib/ui` may use `core/models.dart` only, which hands these on.
export 'clock.dart';
export 'ticks.dart';

/// Something that goes to the core or comes from it. Two are the same when they say the same.
@immutable
abstract class Json {
  const Json();
  Map<String, Object?> toJson();
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Json && other.runtimeType == runtimeType && sameJson(toJson(), other.toJson());
  @override
  int get hashCode => jsonHash(toJson());
  @override
  String toString() => '$runtimeType';
}

bool sameJson(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    return a.length == b.length && a.keys.every((k) => b.containsKey(k) && sameJson(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

int jsonHash(Object? v) => switch (v) {
  final Map<Object?, Object?> m => Object.hashAllUnordered(
    m.entries.map((e) => Object.hash(e.key, jsonHash(e.value))),
  ),
  final List<Object?> l => Object.hashAll(l.map(jsonHash)),
  _ => v.hashCode,
};

// Reading values that may be missing or of another kind: a newer yfme on another device must never stop this one.

String str(Object? v) => v is String ? v : '';
int whole(Object? v) => v is num && v.isFinite ? v.toInt() : 0;
int? wholeOr(Object? v) => v is num && v.isFinite ? v.toInt() : null;
double real(Object? v) => v is num ? v.toDouble() : 0;
double? realOr(Object? v) => v is num ? v.toDouble() : null;
bool yes(Object? v) => v == true;
Map<String, Object?> object(Object? v) => v is Map ? v.cast<String, Object?>() : const {};
DateTime moment(Object? v) =>
    DateTime.fromMillisecondsSinceEpoch(whole(v).clamp(0, 8640000000000000));
DateTime? momentOr(Object? v) => v is num ? moment(v) : null;
Duration span(Object? v) => Duration(milliseconds: whole(v));
Duration? spanOr(Object? v) => v is num ? span(v) : null;
List<T> listOf<T>(Object? v, T Function(Object?) read) =>
    v is List ? [for (final x in v) read(x)] : const [];
Map<String, T> mapOf<T>(Object? v, T Function(Object?) read) =>
    v is Map ? {for (final e in v.entries) '${e.key}': read(e.value)} : const {};
bool truthy(Object? v) => switch (v) {
  null || false => false,
  final num n => n != 0,
  final String s => s.isNotEmpty,
  _ => true,
};
