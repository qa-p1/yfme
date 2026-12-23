import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'amounts.dart';
import 'kind.dart';
import 'say.dart';

/// One device, its state and what it keeps. [wide] is the computer's one, filled with as much tide as it has of the chat.
class DeviceCard extends StatelessWidget {
  const DeviceCard({
    super.key,
    required this.device,
    required this.mine,
    this.things = 0,
    this.all = 0,
    this.wide = false,
    this.onTap,
  });

  final Device device;

  /// This is the device in the person's hand.
  final bool mine;

  /// How many things and bytes there are in the whole chat.
  final int things;
  final int all;
  final bool wide;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final d = device;
    final size = wide ? 52.0 : 48.0;
    final icon = iconOfDevice(d.kind, home: d.home);
    return YfCard(
      onTap: onTap,
      padding: EdgeInsets.all(wide ? 18 : YfSpace.l),
      // Even the little that is there can be seen.
      progress: wide && all > 0 && d.bytes > 0 ? (_whole ? 1 : max(.02, d.bytes / all)) : null,
      active: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: wide ? YfSpace.blocks : YfSpace.m,
        children: [
          Row(
            spacing: YfSpace.m,
            children: [
              YfBadge(icon, size: size, filled: wide && d.home, color: _badge(p)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      mine ? 'This ${thisIs(d)}' : d.name,
                      style: (wide ? YfType.heading : YfType.title).copyWith(color: p.ink),
                    ),
                    Text(
                      wide && mine ? _madeHere : howIs(d, mine: mine),
                      style: YfType.caption.copyWith(color: p.inkSoft),
                    ),
                  ],
                ),
              ),
              if (d.home)
                const HomePill()
              else if (!wide && d.connected)
                Semantics(
                  label: 'Connected',
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
                  ),
                ),
            ],
          ),
          Text(
            wide ? _bytes : _keeps(context),
            style: (wide ? YfType.body : YfType.caption).copyWith(color: p.inkSoft),
          ),
        ],
      ),
    );
  }

  Color? _badge(YfPalette p) => wide ? (device.home ? p.accent : p.surface) : null;

  String get _madeHere {
    final what = switch (device.keep.mode) {
      KeepMode.all => 'keeps all of it',
      KeepMode.recent => 'keeps the last 30 days',
      KeepMode.small => 'keeps what it made',
    };
    return '${kindName(device.kind)}, $what';
  }

  /// Small things beside the files, like where words stand on a picture, are no part that is missing.
  bool get _whole => all > 0 && device.bytes >= all * .995;

  String get _bytes {
    final d = device;
    final here = sizeText(d.bytes);
    // A Home device is what the others count on, so it says when it last looked at its files.
    final at = d.checked;
    if (d.home && at != null && d.bytes > 0) return '$here is here, checked ${_when(at)}';
    if (d.bytes == 0) return 'Nothing is kept here yet';
    if (_whole) return '$here is here, all of it';
    if (mine && all > 0) return '$here of your ${sizeText(all)} is here';
    return d.phone ? '$here is here, the rest opens when tapped' : '$here is here';
  }

  String _keeps(BuildContext context) {
    final d = device;
    if (mine) {
      if (things == 0) return 'Nothing is kept here yet';
      return things <= d.things
          ? 'Keeps all ${sayCount(things, 'thing')} here'
          : 'Shows all ${sayNumber(things)} things, keeps ${sayNumber(d.things)} here';
    }
    if (d.home) return 'Keeps a full copy and sends it to the others';
    if (!d.connected) {
      return d.computer ? 'Catches up when it wakes' : 'Catches up when you open yfme on it';
    }
    final clip = d.takes('clip') ? ', plus your clipboard' : '';
    return switch (d.keep.mode) {
      KeepMode.all => 'Keeps a full copy$clip',
      KeepMode.recent => 'Keeps the last 30 days and what you pin$clip',
      KeepMode.small => 'Keeps everything it made$clip',
    };
  }
}

/// `last night`, `today`, `yesterday`, `3 days ago`.
String _when(DateTime at) => switch (daysAgo(at)) {
  0 => at.hour < 7 ? 'last night' : 'today',
  1 when at.hour >= 20 => 'last night',
  _ => agoText(at),
};

/// This one is a Home device.
class HomePill extends StatelessWidget {
  const HomePill({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(YfRadii.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          Icon(Ph.house, size: 14, color: p.onAccent),
          Text('Home', style: YfType.small.copyWith(color: p.onAccent)),
        ],
      ),
    );
  }
}

/// `Windows, same Wi-Fi`, `Linux, always on`, `Seen 2 hours ago`.
String howIs(Device d, {bool mine = false}) {
  final kind = kindName(d.kind);
  if (mine) return kind;
  if (!d.connected) {
    final seen = d.seen;
    if (seen == null) return '$kind, not seen yet';
    final ago = agoText(seen);
    return ago == 'now' ? 'Seen a moment ago' : 'Seen $ago';
  }
  if (d.home) return '$kind, always on';
  return switch (d.way) {
    LinkWay.direct => '$kind, over the internet',
    LinkWay.relay => '$kind, through a sealed relay',
    _ => '$kind, same Wi-Fi',
  };
}
