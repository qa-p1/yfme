import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../system/next_drop.dart';
import '../system/pick.dart';
import '../system/spot_sheet.dart';
import '../ui/explain.dart';

/// Where this device is, under [name], which is its tag too. Where the system does not say, it is asked for on a map.
Future<bool> keepHere(BuildContext context, WidgetRef ref, String name, {String note = ''}) async {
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
  final called = capital(name);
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
      note: note.trim().isEmpty ? null : note.trim(),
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

/// One or two words are a tag too. A sentence is only a name.
String? tagOf(String name) {
  final tag = name.trim().toLowerCase().replaceAll(RegExp(r'[#/,]+'), ' ').trim();
  return tag.isEmpty || tag.split(RegExp(r'\s+')).length > 2 ? null : tag;
}

String capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
