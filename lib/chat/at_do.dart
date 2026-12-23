import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/codes.dart';
import '../system/maps.dart';
import '../system/next_drop.dart';
import '../system/pick.dart';
import '../system/ring.dart';
import '../system/shopping.dart';
import '../system/spot_sheet.dart';
import '../system/way_there.dart';
import '../system/wifi_sheet.dart';
import '../ui/explain.dart';
import '../ui/when_field.dart';
import '../ui/when_text.dart';
import 'at.dart';
import 'drop_ways.dart';

/// What the time reader makes of the words of a reminder.
Future<Understood> readReminder(CoreApi core, String text) async => text.trim().isEmpty
    ? const Understood()
    : Understood.fromJson((await core.ask(Ask('when', {'text': text})))['when'], text);

/// Does what an @ says. What is missing is asked for. False when nothing came of it, so that the words stay in the box.
Future<bool> doAt(BuildContext context, WidgetRef ref, AtCall call) async {
  final rest = call.rest;
  final core = ref.read(coreProvider);
  Future<bool> page(String path, [Map<String, String> q = const {}]) async {
    context.push('${Uri(path: path, queryParameters: q.isEmpty ? null : q)}').ignore();
    return true;
  }

  /// Something with a day of its own cannot be hidden or gone before it.
  bool stays() => mayWait(context, ref.read(nextDropProvider));

  try {
    if (call.what.opens case final way?) {
      final done = await goIn(context, ref, way, note: rest);
      // Pages that record or draw take the rest as nothing, so a word that was written is kept in the box.
      return done || rest.isEmpty;
    }
    switch (call.what) {
      case At.remind:
        if (!stays()) return false;
        final u = await readReminder(core, rest);
        if (!context.mounted) return false;
        final at = u.at;
        if (at == null || u.text.trim().isEmpty || u.every == null && !at.isAfter(Clock.now())) {
          return await page('/remind', {if (rest.isNotEmpty) 'text': rest});
        }
        final what = _capital(u.text.trim());
        final id = await ref.dropNext(
          Drop(
            kind: 'event',
            title: what,
            remind: Remind(at: at, every: u.every, text: what),
          ),
        );
        if (id == null || !context.mounted) return id != null;
        showYfToast(context, 'It rings ${_inside(whenText(at))}');
        await askToRing(
          ref,
          explain: () => explain(
            context,
            icon: Ph.bell,
            title: 'Let it ring',
            text: 'yfme shows a notification when a reminder is due, and for nothing you did not ask for.',
          ),
        );
        return true;
      case At.todo:
        if (rest.isEmpty) return await page('/remind');
        if (!stays()) return false;
        final what = _capital(rest);
        return await ref.dropNext(
              Drop(
                kind: 'event',
                title: what,
                remind: Remind(text: what),
              ),
            ) !=
            null;
      case At.place:
        return await _place(context, ref, rest);
      case At.way:
        if (rest.isEmpty) return await page('/collections/places');
        final to =
            await keptPlace(core, rest) ??
            (context.mounted ? await _new(context, ref, rest) : null);
        if (to == null || !context.mounted) return false;
        await ref.goTo(context, to);
        return true;
      case At.list:
        if (rest.isEmpty) return await page('/note', {'kind': 'list'});
        final (:title, :items) = itemsIn(rest);
        return await ref.dropNext(
              Drop(
                kind: 'list',
                title: title.isEmpty ? null : _capital(title),
                text: items.map(_capital).join('\n'),
              ),
            ) !=
            null;
      case At.shopping:
        final items = itemsIn(rest).items.map(_capital);
        final done = await addToShopping(core, items);
        if (!context.mounted) return true;
        if (rest.isEmpty) return await page('/thing/${done.list}');
        showYfToast(
          context,
          done.came == 0 ? 'It is all on Shopping already' : 'Added ${done.came} to Shopping',
          action: 'Open',
          onAction: () => context.push('/thing/${done.list}').ignore(),
        );
        return true;
      case At.note:
        if (rest.isEmpty) return await page('/note');
        return await ref.dropNext(Drop(kind: 'note', text: rest)) != null;
      case At.later:
        return stays() && await page('/remember', {'later': rest});
      case At.wifi:
        final cut = rest.lastIndexOf(' ');
        final was = rest.isEmpty
            ? null
            : WifiNet(
                name: cut < 0 ? rest : rest.substring(0, cut).trim(),
                password: cut < 0 ? '' : rest.substring(cut + 1),
              );
        final got = await showYfSheet<WifiNet>(context, builder: (_) => WifiSheet(was: was));
        if (got == null) return false;
        return await ref.dropNext(Drop(kind: 'code', title: got.name, text: got.code)) != null;
      case At.find:
        return await page('/search', {if (rest.isNotEmpty) 'q': rest});
      default:
        return false;
    }
  } on Object catch (e) {
    if (context.mounted) showFailure(context, e);
    return false;
  }
}

/// Where this device is, under the name that was written. Without a name, and where the system does not say, it is asked for
/// on a map.
Future<bool> _place(BuildContext context, WidgetRef ref, String name) async {
  if (name.isEmpty) return goIn(context, ref, DropWay.place);
  final picker = ref.read(pickerProvider);
  var may = await picker.mayLocate;
  if (!may) {
    if (!context.mounted) return false;
    may = await explain(
      context,
      icon: Ph.mapPin,
      title: 'Keep where you are',
      text: 'yfme asks for your place only now. It stays on your devices.',
      no: 'Choose on the map',
    );
  }
  if (!context.mounted) return false;
  final called = _capital(name);
  Place? at;
  if (may) {
    showYfToast(context, 'Looking where you are…');
    try {
      at = (await picker.here()).copyWith(name: called);
    } on AppFailure {
      // Then it is chosen on the map.
    }
    if (!context.mounted) return false;
  }
  var said = (name: called, more: '', place: at);
  if (at == null) {
    final got = await showYfSheet<ChosenSpot>(
      context,
      builder: (_) => SpotSheet(name: called, more: ''),
    );
    if (got == null) return false;
    said = got;
  }
  final tag = tagOf(name);
  final id = await ref.dropNext(
    Drop(
      kind: 'place',
      title: said.name,
      text: said.more.isEmpty ? null : said.more,
      more: {
        if (said.place != null) 'place': said.place!.toJson(),
        if (tag != null) 'tag/$tag': true,
      },
    ),
  );
  if (id == null || !context.mounted) return id != null;
  if (at != null) {
    showYfToast(context, '“$called” is kept, give or take ${at.metres} metres');
  }
  return true;
}

/// Where somebody wants to go and yfme does not know yet. It stays in the chat, for the next time. No map knows whose home is
/// meant, so that is asked for once.
Future<MapSpot?> _new(BuildContext context, WidgetRef ref, String where) async {
  final own = _own.firstMatch(where.trim())?[1];
  ChosenSpot said = (name: _capital(own ?? where.trim()), more: '', place: null);
  if (own != null) {
    final got = await showYfSheet<ChosenSpot>(
      context,
      builder: (_) => SpotSheet(
        title: 'Where is “${said.name}”?',
        button: 'Keep it and go',
        icon: Ph.navigationArrow,
        name: said.name,
        more: '',
      ),
    );
    if (got == null || !context.mounted) return null;
    said = got;
  }
  final tag = own == null ? null : tagOf(own);
  final id = await ref.dropNext(
    Drop(
      kind: 'place',
      title: said.name,
      text: said.more.isEmpty ? null : said.more,
      more: {
        if (said.place != null) 'place': said.place!.toJson(),
        if (tag != null) 'tag/$tag': true,
      },
    ),
  );
  if (id == null) return null;
  return MapSpot(
    lat: said.place?.lat,
    lon: said.place?.lon,
    name: said.name,
    address: said.more.replaceAll('\n', ', '),
  );
}

final _own = RegExp(
  r'^(?:to |my |the )*(home|work|office|school|college|gym|hotel|car)$',
  caseSensitive: false,
);

/// One or two words are a tag too. A sentence is only a name.
String? tagOf(String name) {
  final tag = name.trim().toLowerCase().replaceAll(RegExp(r'[#/,]+'), ' ').trim();
  return tag.isEmpty || tag.split(RegExp(r'\s+')).length > 2 ? null : tag;
}

/// A place in the chat by its name, so that `@directions home` needs no address. The newest one with a pin, or else with words
/// only.
Future<MapSpot?> keptPlace(CoreApi core, String name) async {
  String bare(String s) => s.trim().toLowerCase().replaceFirst(RegExp('^(to |the |my )+'), '');
  final want = bare(name);
  MapSpot? words;
  for (final t in (await core.things(const Query(kinds: {'place'}), limit: 200)).things) {
    final spot = MapSpot.of(t);
    if (bare(spot.name) != want) continue;
    if (spot.hasPoint) return spot;
    // A home without a pin or an address leads nowhere.
    if (spot.address.isNotEmpty || !_own.hasMatch(name.trim())) words ??= spot;
  }
  for (final p in listOf(core.now.settings['places'], object).map(Place.fromJson)) {
    if (bare(p.name) == want) return MapSpot(lat: p.lat, lon: p.lon, name: p.name);
  }
  return words;
}

String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String _inside(String s) => s.startsWith(RegExp('Today|Tomorrow')) ? 't${s.substring(1)}' : s;
