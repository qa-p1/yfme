import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Flutter's binding, with one switch: "Haptics" in Settings. Buttons of the kit and Flutter's own widgets ask the system
/// for a tick directly, so this is the one place where all of them pass.
class YfBinding extends WidgetsFlutterBinding {
  static bool haptics = true;

  static void ensure() {
    if (BindingBase.debugBindingType() == null) YfBinding();
  }

  @override
  BinaryMessenger createBinaryMessenger() =>
      QuietMessenger(super.createBinaryMessenger(), () => haptics);
}

/// Hands everything on, except ticks while they are off.
class QuietMessenger implements BinaryMessenger {
  const QuietMessenger(this.inner, this.on);
  final BinaryMessenger inner;
  final bool Function() on;

  static const _codec = JSONMethodCodec();

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (channel == SystemChannels.platform.name && !on() && message != null) {
      if (_codec.decodeMethodCall(message).method == 'HapticFeedback.vibrate') {
        return SynchronousFuture(_codec.encodeSuccessEnvelope(null));
      }
    }
    return inner.send(channel, message);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      inner.setMessageHandler(channel, handler);

  @override
  // The interface still has it, so it is handed on like the rest.
  // ignore: deprecated_member_use
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
    // ignore: deprecated_member_use
  ) => inner.handlePlatformMessage(channel, data, callback);
}
