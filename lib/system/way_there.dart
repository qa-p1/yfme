import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import 'maps.dart';
import 'open_file.dart';

/// The name of the setting that says which maps this device opens. Each device has its own: a phone may have an app that the
/// computer has not.
const mapsSetting = 'maps';

/// The maps this device opens without asking, or null when it asks each time.
MapsApp? mapsOf(CoreState s) {
  final app = MapsApp.of(s.settings[mapsSetting]);
  return MapsApp.on(s.me.kind).contains(app) ? app : null;
}

extension WayThere on WidgetRef {
  /// Shows the way to a place, or only where it is, in the maps the person likes. Asks which ones the first time and keeps the
  /// answer, unless that is turned off. With [ask] it asks again, for this once.
  Future<void> goTo(BuildContext context, MapSpot to, {bool way = true, bool ask = false}) async {
    final now = read(coreProvider).now;
    var app = ask ? null : mapsOf(now);
    if (app == null) {
      final chosen = await showYfSheet<(MapsApp, bool)>(
        context,
        builder: (_) => _MapsSheet(
          apps: MapsApp.on(now.me.kind),
          way: way,
          was: mapsOf(now),
          to: to,
          always: !ask,
        ),
      );
      if (chosen == null) return;
      app = chosen.$1;
      // Before the maps open: yfme sleeps as soon as they do.
      if (chosen.$2 && app != mapsOf(now)) await run(Setting(mapsSetting, app.code));
    }
    try {
      await read(fileOpenerProvider).link(way ? app.way(to) : app.see(to));
    } on Object catch (e) {
      if (context.mounted) showFailure(context, e);
    }
  }
}

IconData iconOfMaps(MapsApp app) => switch (app) {
  MapsApp.google => Ph.googleLogo,
  MapsApp.apple => Ph.appleLogo,
  MapsApp.waze => Ph.car,
  MapsApp.openStreetMap => Ph.mapTrifold,
  MapsApp.other => Ph.dotsThree,
};

class _MapsSheet extends StatefulWidget {
  const _MapsSheet({
    required this.apps,
    required this.way,
    required this.was,
    required this.to,
    required this.always,
  });
  final List<MapsApp> apps;
  final bool way;
  final MapsApp? was;
  final MapSpot to;
  final bool always;

  @override
  State<_MapsSheet> createState() => _MapsSheetState();
}

class _MapsSheetState extends State<_MapsSheet> {
  late bool _always = widget.always;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(
          widget.way ? 'Show me the way in' : 'Open it in',
          style: YfType.heading.copyWith(color: p.ink),
        ),
        if (!widget.to.hasPoint)
          Text(
            'Looks for “${widget.to.words}”',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
        for (final app in widget.apps)
          YfRow(
            icon: iconOfMaps(app),
            title: app.label,
            detail: app == MapsApp.other ? 'Your phone shows what it has' : null,
            trailing: app == widget.was
                ? Icon(PhBold.check, size: 18, color: p.accentText, semanticLabel: 'Used now')
                : null,
            onTap: () => Navigator.of(context).pop((app, _always)),
          ),
        YfSwitchRow(
          icon: Ph.repeat,
          title: 'Always use the one I pick',
          detail: 'You can change it in Settings',
          value: _always,
          onChanged: (v) => setState(() => _always = v),
        ),
      ],
    );
  }
}

/// Which maps to open, on its own, for the settings. Null asks each time. Nothing changes when the sheet is closed.
Future<void> chooseMaps(BuildContext context, WidgetRef ref) async {
  final now = ref.read(coreProvider).now;
  final was = mapsOf(now);
  final got = await showYfSheet<(MapsApp?,)>(
    context,
    builder: (context) {
      final p = context.yf;
      Widget row(MapsApp? app, IconData icon, String title) => YfRow(
        icon: icon,
        title: title,
        trailing: app == was
            ? Icon(PhBold.check, size: 18, color: p.accentText, semanticLabel: 'Used now')
            : const SizedBox.shrink(),
        onTap: () => Navigator.of(context).pop((app,)),
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Text('Show the way in', style: YfType.heading.copyWith(color: p.ink)),
          row(null, Ph.question, 'Ask me each time'),
          for (final app in MapsApp.on(now.me.kind)) row(app, iconOfMaps(app), app.label),
        ],
      );
    },
  );
  if (got != null) await ref.run(Setting(mapsSetting, got.$1?.code));
}
