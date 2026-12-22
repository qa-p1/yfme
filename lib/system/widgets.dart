import 'dart:async';
import 'dart:io';

import 'package:home_widget/home_widget.dart';

import '../core/core_api.dart';
import '../core/log.dart';

/// Hands the widgets what they show: the last copy, and what comes up next. A widget can be seen by everybody who sees the phone, so
/// while yfme is locked they show nothing, and codes never.
class PhoneWidgets {
  PhoneWidgets(
    this._core, {
    Future<String?> Function()? group,
    Future<void> Function(Map<String, String> shown)? give,
    this.together = const Duration(seconds: 2),
  }) : give = give ?? _System(group).give {
    _subs
      ..add(_core.changed.listen((_) => _again()))
      ..add(_core.states.map((s) => s.on('lock')).distinct().skip(1).listen((_) => _again()));
    _again();
  }

  final CoreApi _core;

  /// Puts the values where the widgets read them, and draws them again.
  final Future<void> Function(Map<String, String> shown) give;
  final Duration together;
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _soon;
  Map<String, String>? _was;

  void _again() {
    _soon?.cancel();
    _soon = Timer(together, () => look().ignore());
  }

  Future<void> look() async {
    try {
      final now = await shown(_core);
      final was = _was;
      if (was != null && now.entries.every((e) => was[e.key] == e.value)) return;
      await give(now);
      _was = now;
    } on Object catch (e) {
      Log.error('widgets', e);
    }
  }

  /// `text` and `by` of the last copy, and `next` with `when`, the reminder that rings next. Empty is nothing.
  static Future<Map<String, String>> shown(CoreApi core) async {
    const nothing = {'text': '', 'by': '', 'next': '', 'when': ''};
    final s = core.now;
    if (!s.setUp || s.on('lock')) return nothing;
    final clip = s.clip;
    final thing = clip == null || clip.thing.isEmpty ? null : await core.thing(clip.thing);
    // A code by text message is gone in an hour, and nobody else should read it over a shoulder.
    final code = listOf(thing?.f['facts'], object).any((f) => f['f'] == 'code');
    final show = thing != null && !yes(thing.f['hidden']) && !code;
    final from = clip?.by == s.me.id
        ? s.me.name
        : s.devices.where((d) => d.id == clip?.by).firstOrNull?.name ?? '';
    final words = (clip?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final plan = await core.ask(const Ask('plan'));
    Map<String, Object?>? next;
    for (final r in listOf(plan['rings'], object)) {
      final at = moment(r['at']);
      if (at.isAfter(Clock.now()) && (next == null || at.isBefore(moment(next['at'])))) next = r;
    }
    return {
      'text': !show
          ? ''
          : words.isNotEmpty
          ? String.fromCharCodes(words.runes.take(200))
          : clip!.clip == 'picture'
          ? 'A picture'
          : 'A file',
      'by': show ? from : '',
      'next': str(next?['title']),
      // The widget says it in the words of the phone.
      'when': next == null ? '' : '${moment(next['at']).millisecondsSinceEpoch}',
    };
  }

  Future<void> stop() async {
    _soon?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
  }
}

class _System {
  _System(this.group);
  final Future<String?> Function()? group;
  bool _asked = false;

  Future<void> give(Map<String, String> shown) async {
    if (Platform.isIOS) {
      // An iPhone's widgets run apart from the app and read only what lies in the app group.
      final g = await group?.call();
      if (g == null) return;
      if (!_asked) await HomeWidget.setAppGroupId(g);
      _asked = true;
    }
    for (final e in shown.entries) {
      await HomeWidget.saveWidgetData<String>(e.key, e.value);
    }
    await HomeWidget.updateWidget(androidName: 'LastWidget', iOSName: 'Last');
  }
}
