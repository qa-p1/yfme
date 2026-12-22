import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/paste.dart';

/// The things that are picked in the chat, to do something with all of them. Empty most of the time.
final pickedProvider = NotifierProvider<Picked, Set<String>>(Picked.new);

class Picked extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void begin(Iterable<String> ids) => state = {...ids};
  void turn(String id) => state = state.contains(id) ? ({...state}..remove(id)) : {...state, id};
  void clear() => state = const {};
}

/// The thing that is open beside the chat, on wide screens. It stays while other pages are looked at.
final besideProvider = NotifierProvider<OpenBeside, String?>(OpenBeside.new);

class OpenBeside extends Notifier<String?> {
  @override
  String? build() => null;
  void open(String? id) => state = id;
}

/// Puts a thing on the clipboard and says so. The core does it on computers, this device itself on phones.
Future<void> copyThing(BuildContext context, WidgetRef ref, String id) async {
  final done = await ref.run(CopyThing(id));
  if (done == null) return;
  final ok = done['put'] == true || await ref.read(pasteProvider).put(object(done['copy']));
  if (context.mounted) {
    showYfToast(context, ok ? 'Copied' : 'This phone can only copy text. Share it instead.');
  }
}

/// Off this page and back to the chat, also when an address opened it and there is nothing below.
void backToChat(BuildContext context) {
  final here = Navigator.of(context);
  here.canPop() ? here.pop() : context.go('/chat');
}
