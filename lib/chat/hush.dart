import 'dart:math';

/// Where somebody is with what they say.
enum Hushed { waiting, speaking, over }

/// Tells from how loud it is, ten times a second, when somebody begins to speak and when they are done. What the room itself sounds
/// like is learned while it goes, so a fan or a street does not keep it waiting.
class Hush {
  /// A shorter pause belongs to the sentence.
  static const _pause = 15;

  /// The room is as loud as the quietest moment of the last seconds. Between two words there always is one.
  static const _seconds = 30;

  /// Eight decibels over the room.
  static const _over = .16;

  final List<double> _room = List.filled(_seconds, .3, growable: true);
  int _run = 0;

  /// How many it heard.
  int heard = 0;

  /// The newest one with a voice in it. Zero when there was none.
  int voice = 0;

  /// For how many it has been quiet after a voice.
  int get quiet => voice == 0 ? 0 : heard - voice;

  Hushed get now => voice == 0
      ? Hushed.waiting
      : quiet >= _pause
      ? Hushed.over
      : Hushed.speaking;

  /// [level] is 0 to 1, where a tenth is five decibels.
  Hushed add(double level) {
    if (now == Hushed.over) return now;
    heard++;
    final loud = level > _room.reduce(min) + _over;
    _room
      ..removeAt(0)
      ..add(level);
    // One loud moment is a door, or the finger on the glass.
    _run = loud ? _run + 1 : 0;
    if (_run >= 2) voice = heard;
    return now;
  }
}
