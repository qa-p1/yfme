import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'commands.dart';
import 'models.dart';

export 'commands.dart';
export 'failure.dart';
export 'models.dart';

/// Everything a screen can ask the core and tell it. `RealCore` talks to Rust, `FakeCore` holds the prototype's story.
abstract interface class CoreApi {
  CoreState get now;

  /// The latest first, then every change.
  Stream<CoreState> get states;

  /// Ids of things that changed; lists read those again. [listsChanged] in it: collections, rules or shared settings.
  Stream<Set<String>> get changed;
  Stream<CoreEvent> get events;

  Future<Page> things(Query q, {String? before, int limit = 60});
  Future<Thing?> thing(String id);
  Future<Found> find(String text, {Query q = const Query(), int limit = 60});
  Future<Map<String, Object?>> ask(Ask a);

  /// The address of a file under 127.0.0.1. It can be opened before the file is here.
  Uri file(String root, String name);

  /// Gives the thing's id at once; its files follow.
  Future<String> drop(Drop d);

  /// Does it. Throws `AppFailure`. Gives what the command has to say, mostly nothing. One word or number, like the id
  /// of a new collection, is under `value`.
  Future<Map<String, Object?>> run(Command c);
  Future<void> dispose();
}

const listsChanged = '*';

/// A question by name. The names stand in `docs/architecture.md`.
class Ask extends Json {
  const Ask(this.name, [this.args = const {}]);
  factory Ask.fromJson(Map<String, Object?> j) => Ask(str(j['name']), object(j['args']));
  final String name;
  final Map<String, Object?> args;
  @override
  Map<String, Object?> toJson() => {'name': name, 'args': args};
}

/// Something that happens once.
sealed class CoreEvent extends Json {
  const CoreEvent();
  factory CoreEvent.fromJson(Map<String, Object?> j) => switch (j['t']) {
    'do_open' => OpenThing(str(j['thing']), ms: wholeOr(j['ms']), from: str(j['from'])),
    'do_ring' => RingRequest(str(j['from'])),
    'do_done' => DoneElsewhere(str(j['thing'])),
    'do_print' => Printed(str(j['thing']), from: str(j['from']), problem: j['problem'] as String?),
    'pair_ask' => PairAsk(str(j['name']), theirs: whole(j['theirs']), ours: whole(j['ours'])),
    'paired' => Paired(str(j['device'])),
    'offer' => const OfferChanged(),
    'save_wanted' => SaveWanted(str(j['thing']), str(j['url'])),
    'thumb_wanted' => ThumbWanted(str(j['thing'])),
    'frames_wanted' => FramesWanted(str(j['thing'])),
    'words_wanted' => const WordsWanted(),
    'open_window' => OpenWindow(str(j['window'])),
    'open_link' => OpenLink(str(j['link'])),
    'open_files' => OpenFiles(listOf(j['paths'], str)),
    'sat_down' => const SatDown(),
    'rates' => const RatesCame(),
    'backed_up' => BackedUp(problem: j['problem'] as String?),
    'copied_out' => CopiedOut(first: yes(j['first']), problem: j['problem'] as String?),
    'toast' => Toast(str(j['text'])),
    'translating' => LongStep('translating', (real(j['part']) * 100).round(), 100),
    final t => LongStep(str(t), whole(j['done']), whole(j['of'])),
  };
}

final class Toast extends CoreEvent {
  const Toast(this.text);
  final String text;
  @override
  Map<String, Object?> toJson() => {'t': 'toast', 'text': text};
}

/// Another device wants this open here.
final class OpenThing extends CoreEvent {
  const OpenThing(this.thing, {this.ms, this.from = ''});
  final String thing;
  final int? ms;
  final String from;
  @override
  Map<String, Object?> toJson() => {
    't': 'do_open',
    'thing': thing,
    if (ms != null) 'ms': ms,
    'from': from,
  };
}

/// "Where are you?" from another device.
final class RingRequest extends CoreEvent {
  const RingRequest(this.from);
  final String from;
  @override
  Map<String, Object?> toJson() => {'t': 'do_ring', 'from': from};
}

/// A reminder was answered on another device: be quiet here.
final class DoneElsewhere extends CoreEvent {
  const DoneElsewhere(this.thing);
  final String thing;
  @override
  Map<String, Object?> toJson() => {'t': 'do_done', 'thing': thing};
}

final class Printed extends CoreEvent {
  const Printed(this.thing, {this.from = '', this.problem});
  final String thing;
  final String from;
  final String? problem;
  @override
  Map<String, Object?> toJson() => {
    't': 'do_print',
    'thing': thing,
    'from': from,
    if (problem != null) 'problem': problem,
  };
}

/// Both devices have a chat. The person says whether they become one.
final class PairAsk extends CoreEvent {
  const PairAsk(this.name, {this.theirs = 0, this.ours = 0});
  final String name;
  final int theirs;
  final int ours;
  @override
  Map<String, Object?> toJson() => {'t': 'pair_ask', 'name': name, 'theirs': theirs, 'ours': ours};
}

final class Paired extends CoreEvent {
  const Paired(this.device);
  final String device;
  @override
  Map<String, Object?> toJson() => {'t': 'paired', 'device': device};
}

final class OfferChanged extends CoreEvent {
  const OfferChanged();
  @override
  Map<String, Object?> toJson() => {'t': 'offer'};
}

/// A link was dropped here. The saver gets what is behind it and answers with `Saved`.
final class SaveWanted extends CoreEvent {
  const SaveWanted(this.thing, this.url);
  final String thing;
  final String url;
  @override
  Map<String, Object?> toJson() => {'t': 'save_wanted', 'thing': thing, 'url': url};
}

/// The core cannot make a small picture of this kind of file. The system can.
final class ThumbWanted extends CoreEvent {
  const ThumbWanted(this.thing);
  final String thing;
  @override
  Map<String, Object?> toJson() => {'t': 'thumb_wanted', 'thing': thing};
}

/// Pictures out of a video, so that it can be found by what it shows.
final class FramesWanted extends CoreEvent {
  const FramesWanted(this.thing);
  final String thing;
  @override
  Map<String, Object?> toJson() => {'t': 'frames_wanted', 'thing': thing};
}

/// Pictures wait for the system's own reader. `to_read` gives them one after the other.
final class WordsWanted extends CoreEvent {
  const WordsWanted();
  @override
  Map<String, Object?> toJson() => {'t': 'words_wanted'};
}

/// yfme was started a second time with this address.
final class OpenLink extends CoreEvent {
  const OpenLink(this.link);
  final String link;
  @override
  Map<String, Object?> toJson() => {'t': 'open_link', 'link': link};
}

/// yfme was started a second time with these files, as "Send to yfme" does it.
final class OpenFiles extends CoreEvent {
  const OpenFiles(this.paths);
  final List<String> paths;
  @override
  Map<String, Object?> toJson() => {'t': 'open_files', 'paths': paths};
}

/// `chat`, `picker`, `popup` or `shot`: a shortcut, or a second start of yfme.
final class OpenWindow extends CoreEvent {
  const OpenWindow(this.window);
  final String window;
  @override
  Map<String, Object?> toJson() => {'t': 'open_window', 'window': window};
}

/// The first key or pointer after a rest.
final class SatDown extends CoreEvent {
  const SatDown();
  @override
  Map<String, Object?> toJson() => {'t': 'sat_down'};
}

final class RatesCame extends CoreEvent {
  const RatesCame();
  @override
  Map<String, Object?> toJson() => {'t': 'rates'};
}

final class BackedUp extends CoreEvent {
  const BackedUp({this.problem});
  final String? problem;
  @override
  Map<String, Object?> toJson() => {'t': 'backed_up', if (problem != null) 'problem': problem};
}

/// The copy outside of the app was written, for the first time or again, or it did not work.
final class CopiedOut extends CoreEvent {
  const CopiedOut({this.first = false, this.problem});
  final bool first;
  final String? problem;
  @override
  Map<String, Object?> toJson() => {
    't': 'copied_out',
    'first': first,
    if (problem != null) 'problem': problem,
  };
}

/// Something long goes on: `bringing`, `taking_out`, `restoring`, `gift_coming`, `moving_files`, `translating`.
final class LongStep extends CoreEvent {
  const LongStep(this.what, this.done, this.of);
  final String what;
  final int done;
  final int of;
  double get part => of == 0 ? 0 : (done / of).clamp(0, 1).toDouble();
  @override
  Map<String, Object?> toJson() => {'t': what, 'done': done, 'of': of};
}

final coreProvider = Provider<CoreApi>((ref) => throw UnimplementedError('boot gives the core'));
final stateProvider = StreamProvider<CoreState>((ref) => ref.watch(coreProvider).states);
