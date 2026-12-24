import 'dart:io';

import 'package:tray_manager/tray_manager.dart' as t;

import '../core/log.dart';
import '../system/windows.dart';

/// The tray of the system. On macOS it is the menu bar, which colours the sign itself.
class SystemTray implements Tray {
  t.TrayIcon? _icon;

  /// What the system shows must not be collected while it is shown.
  final _held = <Object>[];

  static const _tip = 'yfme';

  @override
  bool show(List<(String, void Function())?> menu, {required void Function() onTap}) {
    try {
      if (!t.TrayManager.instance.isSupported()) return false;
      final icon = _icon ??= t.TrayIcon.create();
      if (icon == null) return false;
      final path = Platform.isWindows
          ? 'assets/icon/tray.ico'
          : Platform.isMacOS
          ? 'assets/icon/tray_template.png'
          : 'assets/icon/tray.png';
      var picture = t.ImageAsset.fromAsset(path);
      var template = Platform.isMacOS;
      if (picture == null) {
        Log.warn('tray icon missing, falling back to app icon');
        picture = t.ImageAsset.fromAsset('assets/icon/icon.png');
        template = false;
      }
      icon.icon = picture;
      icon
        ..isIconTemplate = template
        ..setTooltip(_tip);
      final m = t.Menu.create();
      if (m == null) return false;
      _held
        ..clear()
        ..add(m);
      for (final entry in menu) {
        if (entry == null) {
          m.addSeparator();
          continue;
        }
        final (label, act) = entry;
        final item = t.MenuItem.createWithLabelAndType(label, t.MenuItemType.normal);
        if (item == null) continue;
        item.addListener((e) {
          if (e is t.MenuItemClickedEvent) act();
        });
        m.addItem(item);
        _held.add(item);
      }
      icon
        ..setContextMenu(m)
        // The other button opens yfme.
        ..setContextMenuTrigger(t.ContextMenuTrigger.rightClicked)
        ..addListener((e) {
          if (e is t.TrayIconClickedEvent) onTap();
        });
      return icon.setVisible(true);
    } on Object catch (e) {
      Log.error('tray', e);
      return false;
    }
  }

  @override
  void remove() {
    _icon?.setVisible(false);
    _icon?.dispose();
    _icon = null;
  }
}
