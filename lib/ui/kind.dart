import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';

/// The icon of a kind of thing.
IconData iconOfKind(String kind) => switch (kind) {
  'reel' || 'video' => Ph.filmStrip,
  'photo' => Ph.image,
  'folder' => Ph.folder,
  'voice' => Ph.microphone,
  'sound' => Ph.musicNotes,
  'link' => Ph.link,
  'note' || 'text' => Ph.note,
  'list' => Ph.listChecks,
  'drawing' => Ph.scribbleLoop,
  'scan' => Ph.scan,
  'contact' => Ph.user,
  'place' => Ph.mapPin,
  'event' => Ph.bell,
  'code' => Ph.code,
  'sum' => Ph.calculator,
  'clip' => Ph.clipboardText,
  _ => Ph.file,
};

/// What one thing of a kind is called, inside a sentence.
String nameOfKind(String kind) => switch (kind) {
  'reel' => 'reel',
  'video' => 'video',
  'photo' => 'photo',
  'folder' => 'folder',
  'voice' => 'voice note',
  'sound' => 'sound',
  'link' => 'page',
  'note' => 'note',
  'text' => 'text',
  'list' => 'list',
  'drawing' => 'drawing',
  'scan' => 'scan',
  'contact' => 'contact',
  'place' => 'place',
  'event' => 'reminder',
  'code' => 'code',
  'sum' => 'sum',
  'clip' => 'copy',
  _ => 'file',
};

/// The icon of a device. The Home device shows as a server, whatever it runs on.
IconData iconOfDevice(DeviceKind kind, {bool home = false}) => switch (kind) {
  _ when home => Ph.hardDrives,
  DeviceKind.android || DeviceKind.iphone => Ph.deviceMobile,
  DeviceKind.ipad => Ph.deviceTablet,
  _ => Ph.desktop,
};

/// The sign of the site a video came from.
IconData iconOfHost(String host) {
  for (final MapEntry(key: name, value: icon) in _hosts.entries) {
    if (host == name || host.endsWith('.$name')) return icon;
  }
  return Ph.filmStrip;
}

const _hosts = {
  'instagram.com': Ph.instagramLogo,
  'youtube.com': Ph.youtubeLogo,
  'youtu.be': Ph.youtubeLogo,
  'tiktok.com': Ph.tiktokLogo,
  'facebook.com': Ph.facebookLogo,
  'x.com': Ph.xLogo,
  'twitter.com': Ph.xLogo,
  'reddit.com': Ph.redditLogo,
  'pinterest.com': Ph.pinterestLogo,
  'vimeo.com': Ph.videoCamera,
  'soundcloud.com': Ph.soundcloudLogo,
  'spotify.com': Ph.spotifyLogo,
};

/// Three letters on a colour: what sort of file it is. Without an ending it is a plain file.
class FileBadge extends StatelessWidget {
  const FileBadge(this.ext, {super.key});

  /// The ending of the name, without its dot.
  final String ext;

  static const size = 44.0;

  @override
  Widget build(BuildContext context) {
    if (ext.isEmpty) return const YfBadge(Ph.file, size: size);
    final p = context.yf;
    final swatch = switch (ext.toLowerCase()) {
      'pdf' || 'epub' => YfSwatch.brick,
      'zip' || 'rar' || '7z' || 'tar' || 'gz' || 'xz' || 'iso' => YfSwatch.plum,
      'xls' || 'xlsx' || 'csv' || 'ods' || 'numbers' => YfSwatch.pine,
      'mp3' || 'm4a' || 'wav' || 'flac' || 'ogg' || 'opus' || 'aac' => null,
      'ppt' || 'pptx' || 'odp' || 'key' => YfSwatch.apricot,
      'apk' || 'exe' || 'msi' || 'dmg' || 'deb' || 'appimage' || 'ipa' => YfSwatch.night,
      _ => YfSwatch.cobalt,
    };
    final short = ext.length > 3 ? ext.substring(0, 3) : ext;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: swatch?.color ?? p.accent,
          borderRadius: BorderRadius.circular(YfRadii.badge),
        ),
        child: Text(
          short.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: YfType.small.weight(700).copyWith(color: swatch?.on ?? p.onAccent),
        ),
      ),
    );
  }
}

/// Whether somebody can look at it.
extension Screened on Device {
  /// A Home device may be a machine that nobody sits at. A yfme with a window says of itself that it has one.
  bool get hasScreen => !home || !computer || wants[screen] == true;

  /// The name under which it says so.
  static const screen = 'screen';
}

/// How a page speaks of the device it is on: `this phone`, `this computer`, `this tablet`.
String sayHere(Device me) => me.phone
    ? 'this phone'
    : me.computer
    ? 'this computer'
    : 'this tablet';
