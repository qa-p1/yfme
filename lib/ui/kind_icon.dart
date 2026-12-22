import 'package:flutter/widgets.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';

/// The icon of a kind of thing, and for a file the one of its type.
IconData kindIcon(String kind, {String ext = ''}) => switch (kind) {
  'reel' || 'video' => Ph.filmStrip,
  'photo' => Ph.image,
  'folder' => Ph.folder,
  'link' => Ph.link,
  'voice' => Ph.microphone,
  'sound' => Ph.musicNote,
  'note' => Ph.note,
  'list' => Ph.listChecks,
  'drawing' => Ph.scribble,
  'scan' => Ph.scan,
  'contact' => Ph.identificationCard,
  'place' => Ph.mapPin,
  'event' => Ph.calendar,
  'code' => Ph.code,
  'sum' => Ph.calculator,
  'text' => Ph.chatText,
  'clip' => Ph.clipboardText,
  _ => switch (ext) {
    'pdf' => Ph.filePdf,
    'zip' || 'rar' || '7z' || 'gz' => Ph.fileZip,
    'mp3' || 'm4a' || 'wav' || 'flac' || 'ogg' => Ph.musicNote,
    'mp4' || 'mov' || 'mkv' || 'webm' => Ph.filmStrip,
    'jpg' || 'jpeg' || 'png' || 'heic' || 'webp' || 'gif' => Ph.image,
    _ => Ph.file,
  },
};

IconData iconOf(Thing t) => kindIcon(t.kind, ext: t.main?.ext ?? '');
