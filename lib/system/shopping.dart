import '../core/core_api.dart';

/// What came of putting something on the shopping list.
typedef Added = ({String list, int came});

/// Puts [items] on the shopping list. It is one list of the chat, made the first time. What stands on it already is not
/// written twice; if it was ticked off, it is open again.
Future<Added> addToShopping(CoreApi core, Iterable<String> items) async {
  final want = <String>[];
  for (final i in items.map((i) => i.trim()).where((i) => i.isNotEmpty)) {
    if (!want.any((w) => _same(w, i))) want.add(i);
  }
  final list = await _shopping(core);
  if (list == null) {
    final id = await core.drop(
      Drop(kind: 'list', title: 'Shopping', text: want.join('\n'), more: const {'shopping': true}),
    );
    return (list: id, came: want.length);
  }
  final have = tickLines(list.words);
  final set = <String, Object?>{};
  var came = 0;
  final fresh = <String>[];
  for (final i in want) {
    final old = have.where((h) => _same(h.$2, i)).firstOrNull;
    if (old == null) {
      fresh.add(i);
      came++;
    } else if (list.yes(old.$1)) {
      set[old.$1] = null;
      came++;
    }
  }
  if (fresh.isNotEmpty) {
    set['text'] = [for (final (_, line) in have) line, ...fresh].join('\n');
  }
  if (set.isNotEmpty) await core.run(SetFields(list.id, set));
  return (list: list.id, came: came);
}

bool _same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

/// The list that yfme made, or one the person called so. The newest, should there be two from two devices.
Future<Thing?> _shopping(CoreApi core) async {
  String? before;
  Thing? named;
  do {
    final p = await core.things(const Query(kinds: {'list'}), before: before, limit: 200);
    for (final t in p.things) {
      if (t.yes('shopping')) return t;
      if (_same(t.title, 'Shopping')) named ??= t;
    }
    before = p.before;
  } while (before != null);
  return named;
}
