import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/phone_extras.dart';
import 'extras_picture.dart';

/// What a phone can add. On a phone only what this one has; on a computer both, to read about.
class ExtrasPage extends ConsumerStatefulWidget {
  const ExtrasPage({super.key});

  @override
  ConsumerState<ExtrasPage> createState() => _ExtrasPageState();
}

class _ExtrasPageState extends ConsumerState<ExtrasPage> {
  late final PhoneExtras _phone = ref.read(phoneExtrasProvider);
  late final AppLifecycleListener _back;
  Map<Extra, ExtraState> _state = const {};
  bool _android = true;
  Extra? _busy;

  @override
  void initState() {
    super.initState();
    // Permissions are given in the system's settings, outside of yfme.
    _back = AppLifecycleListener(onResume: () => _look().ignore());
    _look().ignore();
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    final s = await _phone.state();
    if (mounted) setState(() => _state = s);
  }

  Future<void> _turn(Extra what, bool on) async {
    setState(() => _busy = what);
    final now = await _phone.turn(what, on: on);
    if (!mounted) return;
    setState(() {
      _busy = null;
      _state = {..._state, what: now};
    });
    final setting = switch (what) {
      Extra.bubble => 'bubble',
      Extra.codes => 'codes_to_pc',
      Extra.background => 'background',
      _ => null,
    };
    if (setting != null && ref.read(coreProvider).now.on(setting) != now.on) {
      await ref.run(Setting(setting, now.on));
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.now((s) => s.me);
    final android = me.kind == DeviceKind.android || !me.phone && !_apple(me) && _android;
    final own = me.phone || _apple(me);
    return YfPage(
      title: 'Phone extras',
      children: [
        if (!own)
          YfSegmented<bool>(
            values: const [true, false],
            labels: const ['Android', 'iPhone'],
            value: _android,
            onChanged: (v) => setState(() => _android = v),
          ),
        ExtrasPicture(android: android),
        ...android ? _onAndroid(own) : _onApple(own, me),
        if (!own)
          Text(
            'You turn these on in yfme on the phone, under Settings, Phone extras.',
            style: YfType.body.copyWith(color: context.yf.inkSoft),
          ),
      ],
    );
  }

  static bool _apple(Device d) => d.kind == DeviceKind.iphone || d.kind == DeviceKind.ipad;

  List<Widget> _onAndroid(bool own) => [
    YfCard.rows([
      for (final (what, icon, title, detail) in const [
        (Extra.bubble, Ph.chatCircle, 'Floating bubble', 'Drop and copy over any app'),
        (Extra.tile, Ph.squaresFour, 'Quick tile', 'Paste to all devices from the top panel'),
        (Extra.codes, Ph.password, 'One-time codes to my PC', 'Copied there, gone in a minute'),
        (
          Extra.background,
          Ph.arrowsClockwise,
          'Keep up in the background',
          'Clipboard, photos, everything',
        ),
      ])
        if (!own)
          YfRow(icon: icon, title: title, detail: detail)
        else
          _Switch(
            icon: icon,
            title: title,
            detail: detail,
            state: _state[what] ?? const ExtraState(),
            onChanged: _busy != null ? null : (v) => _turn(what, v),
            onFix: _fix,
          ),
      _keyboard(own, 'Turn it on in the Android settings'),
      YfRow(
        icon: Ph.squaresFour,
        title: 'Widget',
        detail: 'Drop, find, record',
        onTap: () => _how(
          'Widget',
          'Hold an empty place on the Home screen, tap Widgets, and look for yfme.',
        ),
      ),
    ], gap: 6),
  ];

  List<Widget> _onApple(bool own, Device me) {
    final what = me.kind == DeviceKind.ipad ? 'iPad' : 'iPhone';
    return [
      YfCard.rows([
        _keyboard(own, 'Turn it on in $what Settings'),
        const YfRow(icon: Ph.shareNetwork, title: 'Share sheet', detail: 'Already there'),
        YfRow(
          icon: Ph.squaresFour,
          title: 'Widgets',
          detail: 'Drop, find, record',
          onTap: () => _how(
            'Widgets',
            'Hold an empty place on the Home Screen. Tap Edit, then Add Widget, and look for yfme.',
          ),
        ),
      ]),
      YfCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: YfSpace.m,
          children: [
            Text(
              'On $what, yfme catches up when you open it.',
              style: YfType.strong.copyWith(color: context.yf.ink),
            ),
            Text(
              'Apple doesn’t let apps like this sync all day in the background.',
              style: YfType.body.copyWith(color: context.yf.inkSoft),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _keyboard(bool own, String how) {
    final s = _state[Extra.keyboard];
    final on = s?.on ?? false;
    return YfRow(
      icon: Ph.keyboard,
      title: 'Clipboard keyboard',
      detail: s?.missing?.text ?? (on ? 'On. The globe key brings it up.' : how),
      onTap: own ? () => _phone.settings('keyboard').ignore() : null,
    );
  }

  Future<void> _fix(Missing m) => _phone.settings(m.page);

  void _how(String title, String text) => showYfSheet<void>(
    context,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(title, style: YfType.heading.copyWith(color: context.yf.ink)),
        Text(text, style: YfType.body.copyWith(color: context.yf.inkSoft)),
        YfQuietButton(label: 'Close', onTap: () => Navigator.of(context).pop()),
      ],
    ),
  );
}

/// A switch that says below itself what is missing, with the button that helps.
class _Switch extends StatelessWidget {
  const _Switch({
    required this.icon,
    required this.title,
    required this.detail,
    required this.state,
    required this.onChanged,
    required this.onFix,
  });

  final IconData icon;
  final String title;
  final String detail;
  final ExtraState state;
  final ValueChanged<bool>? onChanged;
  final ValueChanged<Missing> onFix;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final m = state.missing;
    final row = YfSwitchRow(
      icon: icon,
      title: title,
      detail: detail,
      value: state.on,
      onChanged: onChanged,
    );
    if (m == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 52, bottom: YfSpace.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: YfSpace.s,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  m.text,
                  style: YfType.caption.copyWith(color: state.on ? p.inkSoft : p.warn),
                ),
              ),
              if (m.fix != null) YfQuietButton(label: m.fix!, expand: false, onTap: () => onFix(m)),
            ],
          ),
        ),
      ],
    );
  }
}
