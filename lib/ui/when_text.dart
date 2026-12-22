import 'package:flutter/widgets.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'say.dart';

/// `Tomorrow, 9:30`, `Sunday, 11:00`, `11 April, 20:15`, `12 March 2028`.
String whenText(DateTime at) {
  final days = -daysAgo(at);
  final day = switch (days) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    > 1 && < 7 => dayNames[at.weekday - 1],
    _ => sayDate(at),
  };
  // Nobody needs the minute of something in another year.
  return days > 180 || days < -30 ? day : '$day, ${sayTime(at)}';
}

/// The same with everything said: `Tomorrow, Friday, 9:30`, `Sunday, 5 April, 11:00`.
String whenWhole(DateTime at) {
  final day = dayNames[at.weekday - 1];
  final start = switch (-daysAgo(at)) {
    0 => 'Today, $day',
    1 => 'Tomorrow, $day',
    _ => '$day, ${sayDate(at)}',
  };
  return '$start, ${sayTime(at)}';
}

const _every = {
  'day': 'Every day',
  'weekdays': 'Monday to Friday',
  'week': 'Every week',
  'month': 'Every month',
  'year': 'Every year',
};

/// All ways to repeat, in the order they are offered.
Iterable<String> get repeats => _every.keys;

String everyText(String? every) => _every[every] ?? 'Never';

/// `When I get home`, `When I’m near the market`, `When I leave work`.
String placeText(Place p) => p.leaving
    ? 'When I leave ${p.name}'
    : p.name.toLowerCase() == 'home'
    ? 'When I get home'
    : 'When I’m near ${p.name}';

IconData placeIcon(String name) => switch (name.toLowerCase()) {
  'home' => Ph.house,
  'work' || 'the office' => Ph.briefcase,
  _ => Ph.storefront,
};

/// A place that was written down: `basil when I'm near the market`.
@immutable
class WrittenPlace {
  const WrittenPlace(this.text, this.name, {this.leaving = false});

  /// What is left without the place.
  final String text;
  final String name;
  final bool leaving;
}

final _there = RegExp(
  r"^(.*?)[,\s]*\b(?:(?:when|once|as soon as)\s+i(?:['’]m| am)?\s+)?"
  r'(near|get to|get|arrive at|arrive|am at|at|leave|leaving)\s+(.+?)\s*\.?$',
  caseSensitive: false,
);

/// Finds the place in a sentence. Null when it names none. [sure] takes only what says "when I …", so that "at half nine"
/// is no place.
WrittenPlace? readPlace(String text, {bool sure = false}) {
  final m = _there.firstMatch(text.trim());
  if (m == null) return null;
  if (sure && !RegExp(r'\b(when|once|as soon as)\s+i\b', caseSensitive: false).hasMatch(text)) {
    return null;
  }
  return WrittenPlace(
    m.group(1)!.trim(),
    m.group(3)!.trim(),
    leaving: m.group(2)!.toLowerCase().startsWith('leav'),
  );
}
