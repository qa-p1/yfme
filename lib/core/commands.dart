// What a person can do, as the core understands it. The tags stand in `docs/architecture.md`.
import 'package:flutter/foundation.dart';

import 'models.dart';

sealed class Command extends Json {
  const Command();
  static Command fromJson(Map<String, Object?> j) => switch (j['t']) {
    'set' => SetField.fromJson(j),
    'put' => SetFields.fromJson(j),
    'remove' => Remove.fromJson(j),
    'back' => BringBack.fromJson(j),
    'empty' => const EmptyRemoved(),
    'hide' => Hide.fromJson(j),
    'show' => Show.fromJson(j),
    'get' => Get.fromJson(j),
    'let_go' => LetGo.fromJson(j),
    'free' => const FreeUp(),
    'move.pause' => PauseMove.fromJson(j),
    'move.retry' => RetryMove.fromJson(j),
    'move.anyway' => SendAnyway.fromJson(j),
    'pair.show' => const ShowOffer(),
    'pair.hide' => const HideOffer(),
    'pair.join' => Join.fromJson(j),
    'pair.code' => JoinCode.fromJson(j),
    'pair.answer' => AnswerJoin.fromJson(j),
    'device.rename' => RenameDevice.fromJson(j),
    'device.remove' => RemoveDevice.fromJson(j),
    'device.home' => MakeHome.fromJson(j),
    'device.keep' => SetKeep.fromJson(j),
    'device.wants' => Wants.fromJson(j),
    'do' => DoOn.fromJson(j),
    'coll.put' => SaveCollection.fromJson(j),
    'coll.remove' => RemoveCollection.fromJson(j),
    'rule.put' => SaveRule.fromJson(j),
    'rule.remove' => RemoveRule.fromJson(j),
    'version.back' => Restore.fromJson(j),
    'clip.copy' => CopyThing.fromJson(j),
    'clip.order' => PasteInOrder.fromJson(j),
    'clip.paste' => PasteThing.fromJson(j),
    'clip.take' => TakeCopy.fromJson(j),
    'clip.next' => const NextCopy(),
    'clip.keys' => const SetShortcuts(),
    'remind.done' => RemindDone.fromJson(j),
    'remind.later' => RemindLater.fromJson(j),
    'lock.pin' => SetPin.fromJson(j),
    'lock.open' => Unlock.fromJson(j),
    'lock.close' => const LockNow(),
    'backup.run' => Backup.fromJson(j),
    'backup.set' => BackupSet.fromJson(j),
    'backup.restore' => RestoreBackup.fromJson(j),
    'copy.on' => CopyOn.fromJson(j),
    'copy.off' => const CopyOff(),
    'copy.now' => CopyNow(again: yes(j['again'])),
    'device.same' => SameDevice(str(j['id'])),
    'bring' => Bring.fromJson(j),
    'bring.undo' => UndoBring.fromJson(j),
    'take_out' => TakeOut.fromJson(j),
    'long.stop' => const StopLong(),
    'gift.start' => Give.fromJson(j),
    'gift.stop' => const StopGiving(),
    'gift.take' => TakeGift.fromJson(j),
    'job.on' => JobOn.fromJson(j),
    'playing' => Playing.fromJson(j),
    'using' => const Using(),
    'read' => ReadLines.fromJson(j),
    'frames' => Frames.fromJson(j),
    'attach' => Attach.fromJson(j),
    'page.save' => SavePage.fromJson(j),
    'edit.keep' => KeepEdit.fromJson(j),
    'print' => PrintThing.fromJson(j),
    'plugin.add' => AddPlugin.fromJson(j),
    'plugin.allow' => AllowPlugin.fromJson(j),
    'plugin.on' => SwitchPlugin.fromJson(j),
    'plugin.remove' => RemovePlugin.fromJson(j),
    'plugin.secret' => PluginSecret.fromJson(j),
    'plugin.run' => RunPlugin.fromJson(j),
    'setting' => Setting.fromJson(j),
    'saved' => Saved.fromJson(j),
    'near' => Near.fromJson(j),
    'around' => Around.fromJson(j),
    'resume' => const Resume(),
    'pause' => const Pause(),
    'quit' => const Quit(),
    _ => throw FormatException('unknown command: ${j['t']}'),
  };
}

/// One field of a thing. `null` takes it away.
@immutable
final class SetField extends Command {
  const SetField(this.thing, this.field, this.value);
  factory SetField.fromJson(Map<String, Object?> j) =>
      SetField(str(j['thing']), str(j['field']), j['value']);
  final String thing;
  final String field;
  final Object? value;
  @override
  Map<String, Object?> toJson() => {'t': 'set', 'thing': thing, 'field': field, 'value': value};
}

/// Several fields of one thing at once, as when a note is written.
@immutable
final class SetFields extends Command {
  const SetFields(this.thing, this.fields);
  factory SetFields.fromJson(Map<String, Object?> j) =>
      SetFields(str(j['thing']), object(j['fields']));
  final String thing;
  final Map<String, Object?> fields;
  @override
  Map<String, Object?> toJson() => {'t': 'put', 'thing': thing, 'fields': fields};
}

/// To Removed, for 30 days.
@immutable
final class Remove extends Command {
  const Remove(this.ids);
  factory Remove.fromJson(Map<String, Object?> j) => Remove(listOf(j['ids'], (x) => str(x)));
  final List<String> ids;
  @override
  Map<String, Object?> toJson() => {'t': 'remove', 'ids': ids};
}

@immutable
final class BringBack extends Command {
  const BringBack(this.ids);
  factory BringBack.fromJson(Map<String, Object?> j) => BringBack(listOf(j['ids'], (x) => str(x)));
  final List<String> ids;
  @override
  Map<String, Object?> toJson() => {'t': 'back', 'ids': ids};
}

@immutable
final class EmptyRemoved extends Command {
  const EmptyRemoved();
  @override
  Map<String, Object?> toJson() => {'t': 'empty'};
}

/// Seals things on every device.
@immutable
final class Hide extends Command {
  const Hide(this.ids);
  factory Hide.fromJson(Map<String, Object?> j) => Hide(listOf(j['ids'], (x) => str(x)));
  final List<String> ids;
  @override
  Map<String, Object?> toJson() => {'t': 'hide', 'ids': ids};
}

@immutable
final class Show extends Command {
  const Show(this.ids);
  factory Show.fromJson(Map<String, Object?> j) => Show(listOf(j['ids'], (x) => str(x)));
  final List<String> ids;
  @override
  Map<String, Object?> toJson() => {'t': 'show', 'ids': ids};
}

/// Fetches what is not here. `path` is one file of a folder.
@immutable
final class Get extends Command {
  const Get(this.thing, {this.path});
  factory Get.fromJson(Map<String, Object?> j) => Get(str(j['thing']), path: j['path'] as String?);
  final String thing;
  final String? path;
  @override
  Map<String, Object?> toJson() => {'t': 'get', 'thing': thing, if (path != null) 'path': path};
}

/// Takes the files off this device, when another one is sure to have them.
@immutable
final class LetGo extends Command {
  const LetGo(this.thing);
  factory LetGo.fromJson(Map<String, Object?> j) => LetGo(str(j['thing']));
  final String thing;
  @override
  Map<String, Object?> toJson() => {'t': 'let_go', 'thing': thing};
}

@immutable
final class FreeUp extends Command {
  const FreeUp();
  @override
  Map<String, Object?> toJson() => {'t': 'free'};
}

@immutable
final class PauseMove extends Command {
  const PauseMove({this.id, this.paused = true});
  factory PauseMove.fromJson(Map<String, Object?> j) =>
      PauseMove(id: j['id'] as String?, paused: j['paused'] == null ? true : yes(j['paused']));
  final String? id;
  final bool paused;
  @override
  Map<String, Object?> toJson() => {'t': 'move.pause', if (id != null) 'id': id, 'paused': paused};
}

@immutable
final class RetryMove extends Command {
  const RetryMove(this.id);
  factory RetryMove.fromJson(Map<String, Object?> j) => RetryMove(str(j['id']));
  final String id;
  @override
  Map<String, Object?> toJson() => {'t': 'move.retry', 'id': id};
}

@immutable
final class SendAnyway extends Command {
  const SendAnyway(this.id);
  factory SendAnyway.fromJson(Map<String, Object?> j) => SendAnyway(str(j['id']));
  final String id;
  @override
  Map<String, Object?> toJson() => {'t': 'move.anyway', 'id': id};
}

@immutable
final class ShowOffer extends Command {
  const ShowOffer();
  @override
  Map<String, Object?> toJson() => {'t': 'pair.show'};
}

@immutable
final class HideOffer extends Command {
  const HideOffer();
  @override
  Map<String, Object?> toJson() => {'t': 'pair.hide'};
}

@immutable
final class Join extends Command {
  const Join(this.link);
  factory Join.fromJson(Map<String, Object?> j) => Join(str(j['link']));
  final String link;
  @override
  Map<String, Object?> toJson() => {'t': 'pair.join', 'link': link};
}

@immutable
final class JoinCode extends Command {
  const JoinCode(this.device, this.code);
  factory JoinCode.fromJson(Map<String, Object?> j) => JoinCode(str(j['device']), str(j['code']));
  final String device;
  final String code;
  @override
  Map<String, Object?> toJson() => {'t': 'pair.code', 'device': device, 'code': code};
}

@immutable
final class AnswerJoin extends Command {
  const AnswerJoin(this.together);
  factory AnswerJoin.fromJson(Map<String, Object?> j) => AnswerJoin(yes(j['together']));
  final bool together;
  @override
  Map<String, Object?> toJson() => {'t': 'pair.answer', 'together': together};
}

@immutable
final class RenameDevice extends Command {
  const RenameDevice(this.id, this.name);
  factory RenameDevice.fromJson(Map<String, Object?> j) =>
      RenameDevice(str(j['id']), str(j['name']));
  final String id;
  final String name;
  @override
  Map<String, Object?> toJson() => {'t': 'device.rename', 'id': id, 'name': name};
}

@immutable
final class RemoveDevice extends Command {
  const RemoveDevice(this.id);
  factory RemoveDevice.fromJson(Map<String, Object?> j) => RemoveDevice(str(j['id']));
  final String id;
  @override
  Map<String, Object?> toJson() => {'t': 'device.remove', 'id': id};
}

@immutable
final class MakeHome extends Command {
  const MakeHome(this.id, {this.on = true});
  factory MakeHome.fromJson(Map<String, Object?> j) =>
      MakeHome(str(j['id']), on: j['on'] == null ? true : yes(j['on']));
  final String id;
  final bool on;
  @override
  Map<String, Object?> toJson() => {'t': 'device.home', 'id': id, 'on': on};
}

@immutable
final class SetKeep extends Command {
  const SetKeep(this.id, this.keep);
  factory SetKeep.fromJson(Map<String, Object?> j) =>
      SetKeep(str(j['id']), Keep.fromJson(object(j['keep'])));
  final String id;
  final Keep keep;
  @override
  Map<String, Object?> toJson() => {'t': 'device.keep', 'id': id, 'keep': keep.toJson()};
}

/// What goes to a device: `clip`, `codes`, `rings`.
@immutable
final class Wants extends Command {
  const Wants(this.id, this.what, this.on);
  factory Wants.fromJson(Map<String, Object?> j) =>
      Wants(str(j['id']), str(j['what']), yes(j['on']));
  final String id;
  final String what;
  final bool on;
  @override
  Map<String, Object?> toJson() => {'t': 'device.wants', 'id': id, 'what': what, 'on': on};
}

/// `open`, `ring`, `print` or `done` on another device.
@immutable
final class DoOn extends Command {
  const DoOn(this.device, this.what);
  factory DoOn.fromJson(Map<String, Object?> j) => DoOn(str(j['device']), object(j['what']));
  final String device;
  final Map<String, Object?> what;
  @override
  Map<String, Object?> toJson() => {'t': 'do', 'device': device, 'what': what};
}

/// Without an id it is a new one.
@immutable
final class SaveCollection extends Command {
  const SaveCollection(this.fields, {this.id = ''});
  factory SaveCollection.fromJson(Map<String, Object?> j) =>
      SaveCollection(object(j['fields']), id: str(j['id']));
  final String id;
  final Map<String, Object?> fields;
  @override
  Map<String, Object?> toJson() => {'t': 'coll.put', if (id.isNotEmpty) 'id': id, 'fields': fields};
}

@immutable
final class RemoveCollection extends Command {
  const RemoveCollection(this.id);
  factory RemoveCollection.fromJson(Map<String, Object?> j) => RemoveCollection(str(j['id']));
  final String id;
  @override
  Map<String, Object?> toJson() => {'t': 'coll.remove', 'id': id};
}

@immutable
final class SaveRule extends Command {
  const SaveRule(this.rule);
  factory SaveRule.fromJson(Map<String, Object?> j) => SaveRule(Rule.fromJson(object(j['rule'])));
  final Rule rule;
  @override
  Map<String, Object?> toJson() => {'t': 'rule.put', 'rule': rule.toJson()};
}

@immutable
final class RemoveRule extends Command {
  const RemoveRule(this.id);
  factory RemoveRule.fromJson(Map<String, Object?> j) => RemoveRule(str(j['id']));
  final String id;
  @override
  Map<String, Object?> toJson() => {'t': 'rule.remove', 'id': id};
}

@immutable
final class Restore extends Command {
  const Restore(this.thing, this.version);
  factory Restore.fromJson(Map<String, Object?> j) => Restore(str(j['thing']), str(j['version']));
  final String thing;
  final String version;
  @override
  Map<String, Object?> toJson() => {'t': 'version.back', 'thing': thing, 'version': version};
}

/// Puts it on the clipboard. Phones do that themselves with what comes back.
@immutable
final class CopyThing extends Command {
  const CopyThing(this.id, {this.plain = false});
  factory CopyThing.fromJson(Map<String, Object?> j) =>
      CopyThing(str(j['id']), plain: yes(j['plain']));
  final String id;
  final bool plain;
  @override
  Map<String, Object?> toJson() => {'t': 'clip.copy', 'id': id, if (plain) 'plain': plain};
}

@immutable
final class PasteInOrder extends Command {
  const PasteInOrder(this.ids);
  factory PasteInOrder.fromJson(Map<String, Object?> j) =>
      PasteInOrder(listOf(j['ids'], (x) => str(x)));
  final List<String> ids;
  @override
  Map<String, Object?> toJson() => {'t': 'clip.order', 'ids': ids};
}

/// Pastes into the app that was in front before.
@immutable
final class PasteThing extends Command {
  const PasteThing(this.id, {this.plain = false});
  factory PasteThing.fromJson(Map<String, Object?> j) =>
      PasteThing(str(j['id']), plain: yes(j['plain']));
  final String id;
  final bool plain;
  @override
  Map<String, Object?> toJson() => {'t': 'clip.paste', 'id': id, if (plain) 'plain': plain};
}

/// What this phone's clipboard holds.
@immutable
final class TakeCopy extends Command {
  const TakeCopy(this.copied);
  factory TakeCopy.fromJson(Map<String, Object?> j) => TakeCopy(object(j['copied']));
  final Map<String, Object?> copied;
  @override
  Map<String, Object?> toJson() => {'t': 'clip.take', 'copied': copied};
}

@immutable
final class NextCopy extends Command {
  const NextCopy();
  @override
  Map<String, Object?> toJson() => {'t': 'clip.next'};
}

@immutable
final class SetShortcuts extends Command {
  const SetShortcuts();
  @override
  Map<String, Object?> toJson() => {'t': 'clip.keys'};
}

@immutable
final class RemindDone extends Command {
  const RemindDone(this.thing);
  factory RemindDone.fromJson(Map<String, Object?> j) => RemindDone(str(j['thing']));
  final String thing;
  @override
  Map<String, Object?> toJson() => {'t': 'remind.done', 'thing': thing};
}

@immutable
final class RemindLater extends Command {
  const RemindLater(this.thing, this.at);
  factory RemindLater.fromJson(Map<String, Object?> j) =>
      RemindLater(str(j['thing']), moment(j['at']));
  final String thing;
  final DateTime at;
  @override
  Map<String, Object?> toJson() => {
    't': 'remind.later',
    'thing': thing,
    'at': at.millisecondsSinceEpoch,
  };
}

@immutable
final class SetPin extends Command {
  const SetPin(this.pin);
  factory SetPin.fromJson(Map<String, Object?> j) => SetPin(str(j['pin']));
  final String pin;
  @override
  Map<String, Object?> toJson() => {'t': 'lock.pin', 'pin': pin};
}

@immutable
final class Unlock extends Command {
  const Unlock({this.pin, this.key});
  factory Unlock.fromJson(Map<String, Object?> j) =>
      Unlock(pin: j['pin'] as String?, key: j['key'] as String?);
  final String? pin;
  final String? key;
  @override
  Map<String, Object?> toJson() => {
    't': 'lock.open',
    if (pin != null) 'pin': pin,
    if (key != null) 'key': key,
  };
}

@immutable
final class LockNow extends Command {
  const LockNow();
  @override
  Map<String, Object?> toJson() => {'t': 'lock.close'};
}

@immutable
final class Backup extends Command {
  const Backup(this.folder, {this.password});
  factory Backup.fromJson(Map<String, Object?> j) =>
      Backup(str(j['folder']), password: j['password'] as String?);
  final String folder;
  final String? password;
  @override
  Map<String, Object?> toJson() => {
    't': 'backup.run',
    'folder': folder,
    if (password != null) 'password': password,
  };
}

@immutable
final class BackupSet extends Command {
  const BackupSet({this.nightly, this.written, this.folder});
  factory BackupSet.fromJson(Map<String, Object?> j) => BackupSet(
    nightly: j['nightly'] as bool?,
    written: j['written'] as bool?,
    folder: j['folder'] as String?,
  );
  final bool? nightly;
  final bool? written;

  /// Where the same backup is now. A folder without it changes nothing.
  final String? folder;
  @override
  Map<String, Object?> toJson() => {
    't': 'backup.set',
    if (nightly != null) 'nightly': nightly,
    if (written != null) 'written': written,
    if (folder != null) 'folder': folder,
  };
}

@immutable
final class RestoreBackup extends Command {
  const RestoreBackup(
    this.folder, {
    this.password,
    this.words,
    this.here = false,
    this.stays = false,
    this.same,
  });
  factory RestoreBackup.fromJson(Map<String, Object?> j) => RestoreBackup(
    str(j['folder']),
    password: j['password'] as String?,
    words: j['words'] as String?,
    here: yes(j['here']),
    stays: yes(j['stays']),
    same: j['same'] as bool?,
  );
  final String folder;
  final String? password;
  final String? words;

  /// It is the folder where this phone keeps its files and its copy. The files stay there, and the copy goes on.
  final bool here;

  /// The copy goes on in it, as on an iPhone, where the files are in yfme as well.
  final bool stays;

  /// Whether this is the device that wrote it. Null where nobody has to be asked.
  final bool? same;
  @override
  Map<String, Object?> toJson() => {
    't': 'backup.restore',
    'folder': folder,
    if (password != null) 'password': password,
    if (words != null) 'words': words,
    if (here) 'here': true,
    if (stays) 'stays': true,
    'same': ?same,
  };
}

/// Keeps a copy of the chat outside of the app, which stays when yfme is deleted. `{folder, other}`: `other` when the chat of an
/// earlier yfme lies in [folder] already. Then nothing happens, or with [beside] a folder next to it is taken.
@immutable
final class CopyOn extends Command {
  const CopyOn(
    this.folder, {
    this.files = false,
    this.sees = false,
    this.beside = false,
    this.inside = false,
  });
  factory CopyOn.fromJson(Map<String, Object?> j) => CopyOn(
    str(j['folder']),
    files: yes(j['files']),
    sees: yes(j['sees']),
    beside: yes(j['beside']),
    inside: yes(j['inside']),
  );
  final String folder;

  /// The files of the chat live there too, so that nothing takes room twice.
  final bool files;

  /// yfme may read what others wrote there: what it does not see is not there.
  final bool sees;
  final bool beside;

  /// yfme may write in this folder alone. Where something else lies in it, the copy gets a folder of its own there.
  final bool inside;
  @override
  Map<String, Object?> toJson() => {
    't': 'copy.on',
    'folder': folder,
    'files': files,
    'sees': sees,
    'beside': beside,
    if (inside) 'inside': true,
  };
}

/// Brings the files back into the app and takes the copy away.
@immutable
final class CopyOff extends Command {
  const CopyOff();
  @override
  Map<String, Object?> toJson() => {'t': 'copy.off'};
}

/// Copies what is not copied yet at once: the app goes to the back.
@immutable
final class CopyNow extends Command {
  const CopyNow({this.again = false});

  /// The person asked for it, so it is done also when nothing is new.
  final bool again;
  @override
  Map<String, Object?> toJson() => {'t': 'copy.now', if (again) 'again': true};
}

/// A device on the list is this one, from before yfme was installed again.
@immutable
final class SameDevice extends Command {
  const SameDevice(this.id);
  final String id;
  @override
  Map<String, Object?> toJson() => {'t': 'device.same', 'id': id};
}

/// A chat export, bookmarks, or a folder.
@immutable
final class Bring extends Command {
  const Bring(this.path);
  factory Bring.fromJson(Map<String, Object?> j) => Bring(str(j['path']));
  final String path;
  @override
  Map<String, Object?> toJson() => {'t': 'bring', 'path': path};
}

@immutable
final class UndoBring extends Command {
  const UndoBring(this.batch);
  factory UndoBring.fromJson(Map<String, Object?> j) => UndoBring(str(j['batch']));
  final String batch;
  @override
  Map<String, Object?> toJson() => {'t': 'bring.undo', 'batch': batch};
}

@immutable
final class TakeOut extends Command {
  const TakeOut(this.to, {this.hidden = false});
  factory TakeOut.fromJson(Map<String, Object?> j) =>
      TakeOut(str(j['to']), hidden: yes(j['hidden']));
  final String to;
  final bool hidden;
  @override
  Map<String, Object?> toJson() => {'t': 'take_out', 'to': to, if (hidden) 'hidden': hidden};
}

/// Stops a backup, an import or a taking out.
@immutable
final class StopLong extends Command {
  const StopLong();
  @override
  Map<String, Object?> toJson() => {'t': 'long.stop'};
}

@immutable
final class Give extends Command {
  const Give(this.thing, {this.far = false});
  factory Give.fromJson(Map<String, Object?> j) => Give(str(j['thing']), far: yes(j['far']));
  final String thing;
  final bool far;
  @override
  Map<String, Object?> toJson() => {'t': 'gift.start', 'thing': thing, if (far) 'far': far};
}

@immutable
final class StopGiving extends Command {
  const StopGiving();
  @override
  Map<String, Object?> toJson() => {'t': 'gift.stop'};
}

@immutable
final class TakeGift extends Command {
  const TakeGift(this.link);
  factory TakeGift.fromJson(Map<String, Object?> j) => TakeGift(str(j['link']));
  final String link;
  @override
  Map<String, Object?> toJson() => {'t': 'gift.take', 'link': link};
}

/// Words said, meaning, pictures, or `translate:de-en`.
@immutable
final class JobOn extends Command {
  const JobOn(this.job, {this.on = true});
  factory JobOn.fromJson(Map<String, Object?> j) =>
      JobOn(str(j['job']), on: j['on'] == null ? true : yes(j['on']));
  final String job;
  final bool on;
  @override
  Map<String, Object?> toJson() => {'t': 'job.on', 'job': job, 'on': on};
}

@immutable
final class Playing extends Command {
  const Playing(this.on);
  factory Playing.fromJson(Map<String, Object?> j) => Playing(yes(j['on']));
  final bool on;
  @override
  Map<String, Object?> toJson() => {'t': 'playing', 'on': on};
}

@immutable
final class Using extends Command {
  const Using();
  @override
  Map<String, Object?> toJson() => {'t': 'using'};
}

/// What the system's own reader found on a picture.
@immutable
final class ReadLines extends Command {
  const ReadLines(this.thing, this.lines);
  factory ReadLines.fromJson(Map<String, Object?> j) =>
      ReadLines(str(j['thing']), listOf(j['lines'], (x) => object(x)));
  final String thing;
  final List<Map<String, Object?>> lines;
  @override
  Map<String, Object?> toJson() => {'t': 'read', 'thing': thing, 'lines': lines};
}

@immutable
final class Frames extends Command {
  const Frames(this.thing, this.paths);
  factory Frames.fromJson(Map<String, Object?> j) =>
      Frames(str(j['thing']), listOf(j['paths'], (x) => str(x)));
  final String thing;
  final List<String> paths;
  @override
  Map<String, Object?> toJson() => {'t': 'frames', 'thing': thing, 'paths': paths};
}

@immutable
final class Attach extends Command {
  const Attach(this.thing, this.files);
  factory Attach.fromJson(Map<String, Object?> j) =>
      Attach(str(j['thing']), listOf(j['files'], (x) => DropFile.fromJson(object(x))));
  final String thing;
  final List<DropFile> files;
  @override
  Map<String, Object?> toJson() => {
    't': 'attach',
    'thing': thing,
    'files': [for (final x in files) x.toJson()],
  };
}

@immutable
final class SavePage extends Command {
  const SavePage(this.thing, this.url);
  factory SavePage.fromJson(Map<String, Object?> j) => SavePage(str(j['thing']), str(j['url']));
  final String thing;
  final String url;
  @override
  Map<String, Object?> toJson() => {'t': 'page.save', 'thing': thing, 'url': url};
}

@immutable
final class KeepEdit extends Command {
  const KeepEdit(this.thing, this.path, this.name, {this.version = false});
  factory KeepEdit.fromJson(Map<String, Object?> j) =>
      KeepEdit(str(j['thing']), str(j['path']), str(j['name']), version: yes(j['version']));
  final String thing;
  final String path;
  final String name;
  final bool version;
  @override
  Map<String, Object?> toJson() => {
    't': 'edit.keep',
    'thing': thing,
    'path': path,
    'name': name,
    if (version) 'version': version,
  };
}

@immutable
final class PrintThing extends Command {
  const PrintThing(this.thing);
  factory PrintThing.fromJson(Map<String, Object?> j) => PrintThing(str(j['thing']));
  final String thing;
  @override
  Map<String, Object?> toJson() => {'t': 'print', 'thing': thing};
}

@immutable
final class AddPlugin extends Command {
  const AddPlugin(this.path);
  factory AddPlugin.fromJson(Map<String, Object?> j) => AddPlugin(str(j['path']));
  final String path;
  @override
  Map<String, Object?> toJson() => {'t': 'plugin.add', 'path': path};
}

@immutable
final class AllowPlugin extends Command {
  const AllowPlugin(this.id, this.permissions);
  factory AllowPlugin.fromJson(Map<String, Object?> j) =>
      AllowPlugin(str(j['id']), listOf(j['permissions'], (x) => str(x)));
  final String id;
  final List<String> permissions;
  @override
  Map<String, Object?> toJson() => {'t': 'plugin.allow', 'id': id, 'permissions': permissions};
}

@immutable
final class SwitchPlugin extends Command {
  const SwitchPlugin(this.id, this.on);
  factory SwitchPlugin.fromJson(Map<String, Object?> j) => SwitchPlugin(str(j['id']), yes(j['on']));
  final String id;
  final bool on;
  @override
  Map<String, Object?> toJson() => {'t': 'plugin.on', 'id': id, 'on': on};
}

@immutable
final class RemovePlugin extends Command {
  const RemovePlugin(this.id);
  factory RemovePlugin.fromJson(Map<String, Object?> j) => RemovePlugin(str(j['id']));
  final String id;
  @override
  Map<String, Object?> toJson() => {'t': 'plugin.remove', 'id': id};
}

@immutable
final class PluginSecret extends Command {
  const PluginSecret(this.id, this.name, this.value);
  factory PluginSecret.fromJson(Map<String, Object?> j) =>
      PluginSecret(str(j['id']), str(j['name']), str(j['value']));
  final String id;
  final String name;
  final String value;
  @override
  Map<String, Object?> toJson() => {'t': 'plugin.secret', 'id': id, 'name': name, 'value': value};
}

@immutable
final class RunPlugin extends Command {
  const RunPlugin(this.id, this.button, this.thing);
  factory RunPlugin.fromJson(Map<String, Object?> j) =>
      RunPlugin(str(j['id']), str(j['button']), str(j['thing']));
  final String id;
  final String button;
  final String thing;
  @override
  Map<String, Object?> toJson() => {'t': 'plugin.run', 'id': id, 'button': button, 'thing': thing};
}

@immutable
final class Setting extends Command {
  const Setting(this.name, this.value);
  factory Setting.fromJson(Map<String, Object?> j) => Setting(str(j['name']), j['value']);
  final String name;
  final Object? value;
  @override
  Map<String, Object?> toJson() => {'t': 'setting', 'name': name, 'value': value};
}

@immutable
final class Saved extends Command {
  const Saved(this.thing, this.result);
  factory Saved.fromJson(Map<String, Object?> j) => Saved(str(j['thing']), object(j['result']));
  final String thing;
  final Map<String, Object?> result;
  @override
  Map<String, Object?> toJson() => {'t': 'saved', 'thing': thing, 'result': result};
}

@immutable
final class Near extends Command {
  const Near(this.list);
  factory Near.fromJson(Map<String, Object?> j) => Near(listOf(j['list'], (x) => object(x)));
  final List<Map<String, Object?>> list;
  @override
  Map<String, Object?> toJson() => {'t': 'near', 'list': list};
}

@immutable
final class Around extends Command {
  const Around(this.wifi, this.battery, this.charging);
  factory Around.fromJson(Map<String, Object?> j) =>
      Around(yes(j['wifi']), whole(j['battery']), yes(j['charging']));
  final bool wifi;
  final int battery;
  final bool charging;
  @override
  Map<String, Object?> toJson() => {
    't': 'around',
    'wifi': wifi,
    'battery': battery,
    'charging': charging,
  };
}

@immutable
final class Resume extends Command {
  const Resume();
  @override
  Map<String, Object?> toJson() => {'t': 'resume'};
}

@immutable
final class Pause extends Command {
  const Pause();
  @override
  Map<String, Object?> toJson() => {'t': 'pause'};
}

@immutable
final class Quit extends Command {
  const Quit();
  @override
  Map<String, Object?> toJson() => {'t': 'quit'};
}
