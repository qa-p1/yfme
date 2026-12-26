import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/albums.dart';
import '../system/camera_box.dart';
import '../system/camera_roll.dart';
import '../system/codes.dart';
import '../system/next_drop.dart';
import '../system/pick.dart';
import '../system/scanner.dart';
import '../system/screen_recorder.dart';
import '../system/spot_sheet.dart';
import '../system/wifi_sheet.dart';
import '../ui/ask_sheet.dart';
import '../ui/explain.dart';
import '../ui/night.dart';
import '../ui/plain_field.dart';
import '../ui/say.dart';
import 'camera.dart';
import 'keep_here.dart';
import 'new_ways.dart';

/// The ways in on Drop, in the order of the page. The name is what `/drop?way=` takes.
enum DropWay {
  photos('Photos', Ph.image, DropPart.here),
  videos('Videos', Ph.filmStrip, DropPart.here),
  files('Files', Ph.file, DropPart.here),
  folder('Folder', Ph.folder, DropPart.here),
  music('Music', Ph.musicNotes, DropPart.here),
  contact('Contact', Ph.user, DropPart.here),
  camera('Camera', Ph.camera, DropPart.now),
  scan('Scan paper', Ph.scan, DropPart.now),
  code('Scan a code', Ph.qrCode, DropPart.now),
  voice('Voice', Ph.microphone, DropPart.now),
  screen('Record screen', Ph.monitorPlay, DropPart.now),
  place('Place', Ph.mapPin, DropPart.now),
  car('Parked car', Ph.car, DropPart.now),
  card('Shop card', Ph.barcode, DropPart.now),
  note('Note', Ph.notePencil, DropPart.write),
  list('Checklist', Ph.listChecks, DropPart.write),
  drawing('Drawing', Ph.scribbleLoop, DropPart.write),
  reminder('Reminder', Ph.bell, DropPart.write),
  later('For later', Ph.hourglass, DropPart.write),
  wifi('Wi-Fi', Ph.wifiHigh, DropPart.write),
  timer('Timer', Ph.timer, DropPart.write),
  birthday('Birthday', Ph.cake, DropPart.write),
  diary('Diary', Ph.book, DropPart.write),
  spent('Spending', Ph.coins, DropPart.write),
  secret('Secret', Ph.lockKey, DropPart.write);

  const DropWay(this.label, this.icon, this.part);
  final String label;
  final IconData icon;
  final DropPart part;

  static DropWay? of(String? name) => values.where((w) => w.name == name).firstOrNull;
}

/// Where a thing comes from.
enum DropPart {
  here('On this device'),
  now('Take it now'),
  write('Write it down');

  const DropPart(this.label);
  final String label;
}

/// Whether this device can go a way in at all.
bool canGo(WidgetRef ref, DropWay way) => switch (way) {
  DropWay.camera => ref.watch(cameraProvider).canUse,
  DropWay.code => ref.watch(scannerProvider).can,
  DropWay.screen => (ref.watch(screenWayProvider).value ?? ScreenWay.none) != ScreenWay.none,
  _ => true,
};

/// How this device can record its screen, if at all.
final screenWayProvider = FutureProvider<ScreenWay>(
  (ref) => ref.watch(screenRecorderProvider).way(),
);

/// Goes one way in. [note] is what was written on the page already. True when something was dropped.
Future<bool> goIn(BuildContext context, WidgetRef ref, DropWay way, {String note = ''}) async {
  final picker = ref.read(pickerProvider);
  Future<bool> page(String to) async {
    await context.push(to);
    return false;
  }

  try {
    switch (way) {
      case DropWay.photos:
        final got = await picker.photos();
        return context.mounted && await _dropFiles(context, ref, got, note);
      case DropWay.videos:
        final got = await picker.videos();
        return context.mounted && await _dropFiles(context, ref, got, note);
      case DropWay.files:
        final got = await picker.files();
        return context.mounted && await _dropFiles(context, ref, got, note);
      case DropWay.music:
        final got = await picker.music();
        return context.mounted && await _dropFiles(context, ref, got, note);
      case DropWay.folder:
        final folder = await picker.folder();
        if (folder == null || !context.mounted) return false;
        if (folder.uri != null) showYfToast(context, 'Taking the folder in');
        final there = await SystemPicker.readable(folder);
        return context.mounted && await _dropFiles(context, ref, [there], note);
      case DropWay.camera:
        return await _camera(context, ref, note);
      case DropWay.scan:
        return await page('/scan');
      case DropWay.code:
        return await page('/code');
      case DropWay.voice:
        return await page('/voice');
      case DropWay.note:
        return await page('/note');
      case DropWay.list:
        return await page('/note?kind=list');
      case DropWay.reminder || DropWay.later:
        if (!mayWait(context, ref.read(nextDropProvider))) return false;
        return await page(way == DropWay.later ? '/remember?later=' : '/remind');
      case DropWay.wifi:
        return await _wifi(context, ref, note);
      case DropWay.drawing:
        return await page('/draw');
      case DropWay.screen:
        return await _screen(context, ref, note);
      case DropWay.place:
        return await _place(context, ref, note);
      case DropWay.contact:
        return await _contact(context, ref, note);
      case DropWay.car:
        return await keepHere(context, ref, 'car', note: note);
      case DropWay.card:
        return await dropShopCard(context, ref, note);
      case DropWay.timer:
        return mayWait(context, ref.read(nextDropProvider)) && await dropTimer(context, ref, note);
      case DropWay.birthday:
        return mayWait(context, ref.read(nextDropProvider)) &&
            await dropBirthday(context, ref, note);
      case DropWay.diary:
        return await dropDiary(context, ref, note);
      case DropWay.spent:
        return await dropSpent(context, ref, note);
      case DropWay.secret:
        return await dropSecret(context, ref, note);
    }
  } on Object catch (e) {
    if (context.mounted) showFailure(context, e);
    return false;
  }
}

/// What is hidden or gone could not say anything on its day. Says so when that was chosen for the next drop.
bool mayWait(BuildContext context, NextDrop next) {
  if (!next.hide && !next.day) return true;
  showYfToast(
    context,
    'It has to stay until its day. Turn off “${next.hide ? 'Hide it' : 'Remove it after a day'}” on Drop first.',
  );
  return false;
}

/// One file goes in at once. Several become one group, with one note that can be written first.
Future<bool> _dropFiles(
  BuildContext context,
  WidgetRef ref,
  List<DropFile> files,
  String note,
) async {
  if (files.isEmpty || !context.mounted) return false;
  var why = note;
  if (files.length > 1) {
    final said = await showYfSheet<String>(
      context,
      builder: (_) => _GroupSheet(files: files, note: note),
    );
    if (said == null || !context.mounted) return false;
    why = said;
  }
  return await ref.dropNext(Drop(files: files, note: why.trim().isEmpty ? null : why.trim())) !=
      null;
}

Future<bool> _camera(BuildContext context, WidgetRef ref, String note) async {
  if (!await ref.read(cameraProvider).allowed) {
    if (!context.mounted) return false;
    final go = await explain(
      context,
      icon: Ph.camera,
      title: 'Take a photo',
      text: 'yfme uses the camera only while it is open here. What you take goes into your chat.',
    );
    if (!go) return false;
  }
  if (!context.mounted) return false;
  final taken = await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<DropFile>(
      fullscreenDialog: true,
      builder: (_) => const Night(child: CameraPage()),
    ),
  );
  if (taken == null || !context.mounted) return false;
  return _dropFiles(context, ref, [taken], note);
}

Future<bool> _screen(BuildContext context, WidgetRef ref, String note) async {
  final way = await ref.read(screenWayProvider.future);
  if (!context.mounted) return false;
  final next = ref.read(nextDropProvider);
  final into = next.on(Drop(note: note.trim().isEmpty ? null : note.trim()));
  if (way == ScreenWay.system) {
    await showYfSheet<void>(context, builder: (_) => _SystemScreen(into));
    return false;
  }
  await ref.read(screenRecordingProvider.notifier).start(into);
  // The choice was for the film. A hidden one needs yfme unlocked until it is there.
  if (!next.isPlain && !next.hide) ref.read(nextDropProvider.notifier).clear();
  return true;
}

Future<bool> _place(BuildContext context, WidgetRef ref, String note) async {
  var look = await ref.read(pickerProvider).mayLocate;
  if (!look) {
    if (!context.mounted) return false;
    // Without it, the place is chosen on the map.
    look = await explain(
      context,
      icon: Ph.mapPin,
      title: 'Drop where you are',
      text: 'yfme asks for your place only now. It stays on your devices.',
      no: 'Choose on the map',
    );
  }
  if (!context.mounted) return false;
  final got = await showYfSheet<ChosenSpot>(
    context,
    builder: (_) => SpotSheet(more: '', look: look),
  );
  if (got == null) return false;
  return await ref.dropNext(
        Drop(
          kind: 'place',
          title: got.name,
          text: got.more.isEmpty ? null : got.more,
          note: note.trim().isEmpty ? null : note.trim(),
          more: {if (got.place case final at?) 'place': at.toJson()},
        ),
      ) !=
      null;
}

Future<bool> _wifi(BuildContext context, WidgetRef ref, String note) async {
  final got = await showYfSheet<WifiNet>(context, builder: (_) => const WifiSheet());
  if (got == null) return false;
  return await ref.dropNext(
        Drop(
          kind: 'code',
          title: got.name,
          text: got.code,
          note: note.trim().isEmpty ? null : note.trim(),
        ),
      ) !=
      null;
}

Future<bool> _contact(BuildContext context, WidgetRef ref, String note) async {
  final picker = ref.read(pickerProvider);
  final Person? who;
  if (picker.hasContacts) {
    if (!await picker.mayReadContacts) {
      if (!context.mounted) return false;
      final go = await explain(
        context,
        icon: Ph.user,
        title: 'Drop a contact',
        text: 'yfme takes only the one you pick from your contacts.',
      );
      if (!go) return false;
    }
    who = await picker.contact();
  } else {
    who = await showYfSheet<Person>(context, builder: (_) => const _ContactSheet());
  }
  if (who == null) return false;
  DropFile? card;
  if (who.card.isNotEmpty) {
    card = DropFile(
      path: await picker.write(utf8.encode(who.card), 'vcf'),
      name: '${who.name}.vcf',
      take: true,
    );
  }
  return await ref.dropNext(
        Drop(
          kind: 'contact',
          title: who.name,
          text: who.lines.isEmpty ? null : who.lines.join('\n'),
          note: note.trim().isEmpty ? null : note.trim(),
          files: [?card],
        ),
      ) !=
      null;
}

/// Several files, and one note for all of them.
class _GroupSheet extends StatefulWidget {
  const _GroupSheet({required this.files, required this.note});
  final List<DropFile> files;
  final String note;

  @override
  State<_GroupSheet> createState() => _GroupSheetState();
}

class _GroupSheetState extends State<_GroupSheet> {
  late final _note = TextEditingController(text: widget.note);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(context).pop(_note.text);

  @override
  Widget build(BuildContext context) => AskSheet(
    title: '${sayNumber(widget.files.length)} things as one',
    children: [
      PlainField(controller: _note, label: 'Why you keep them', onSubmitted: _done),
      YfPrimaryButton(label: 'Drop them', icon: Ph.arrowUp, onTap: _done),
    ],
  );
}

/// Computers have no address book for apps, so a contact is written down.
class _ContactSheet extends StatefulWidget {
  const _ContactSheet();

  @override
  State<_ContactSheet> createState() => _ContactSheetState();
}

class _ContactSheetState extends State<_ContactSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _mail = TextEditingController();
  bool _missing = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _mail.dispose();
    super.dispose();
  }

  void _done() {
    final (name, phone, mail) = (_name.text.trim(), _phone.text.trim(), _mail.text.trim());
    if (name.isEmpty) return setState(() => _missing = true);
    Navigator.of(context).pop(
      Person(
        name: name,
        lines: [if (phone.isNotEmpty) phone, if (mail.isNotEmpty) mail],
        card: cardOf(name, phone: phone, mail: mail),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AskSheet(
    title: 'A contact',
    children: [
      PlainField(
        controller: _name,
        label: 'Name',
        error: _missing ? 'Give the name' : null,
        autofocus: true,
      ),
      PlainField(controller: _phone, label: 'Phone', keyboard: TextInputType.phone),
      PlainField(
        controller: _mail,
        label: 'E-mail',
        keyboard: TextInputType.emailAddress,
        onSubmitted: _done,
      ),
      YfPrimaryButton(label: 'Drop it', icon: Ph.arrowUp, onTap: _done),
    ],
  );
}

/// Where only the system may record the screen.
class _SystemScreen extends ConsumerStatefulWidget {
  const _SystemScreen(this.into);

  /// How the film goes into the chat.
  final Drop into;

  @override
  ConsumerState<_SystemScreen> createState() => _SystemScreenState();
}

class _SystemScreenState extends ConsumerState<_SystemScreen> {
  bool _refused = false;

  /// An iPhone puts the film among the photos, where yfme looks for it when it is opened again.
  Future<void> _wait() async {
    try {
      await ref.read(cameraRollProvider)?.awaitScreen(widget.into);
      if (mounted) Navigator.of(context).pop();
    } on AppFailure catch (e) {
      if (!mounted) return;
      if (e.code != 'no_permission') return showFailure(context, e);
      setState(() => _refused = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final iphone = ref.now((s) => s.me.kind == DeviceKind.iphone || s.me.kind == DeviceKind.ipad);
    return AskSheet(
      title: 'Record the screen',
      text: iphone ? 'Start it from Control Centre. It lands here when you stop.' : 'This desktop lets only its own recorder see the screen. Drop the film here when it is done.',
      children: [
        if (iphone && _refused) ...[
          Text(
            'yfme may not see your photos, so it cannot take the film from there. Share it to yfme from Photos, or '
            'allow it to see all of them.',
            style: YfType.body.copyWith(color: p.warn),
          ),
          YfPrimaryButton(
            label: 'Open the settings',
            icon: Ph.gearSix,
            onTap: () => ref.read(albumsProvider).openSettings().ignore(),
          ),
          YfQuietButton(label: 'I will share it', onTap: () => Navigator.of(context).pop()),
        ] else if (iphone) ...[
          Text(
            'The film is saved to Photos, so yfme asks to see them. It takes only this film, when you open yfme again.',
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
          YfPrimaryButton(label: 'Got it', onTap: () => _wait().ignore()),
        ] else
          YfPrimaryButton(
            label: 'Open the recorder',
            icon: Ph.monitorPlay,
            onTap: () async {
              try {
                await ref.read(screenRecorderProvider).start();
                if (context.mounted) Navigator.of(context).pop();
              } on Object catch (_) {
                if (!context.mounted) return;
                Navigator.of(context).pop();
                showYfToast(
                  context,
                  'No recorder was found. GNOME has one on the Print key. On Hyprland and Sway, install wf-recorder.',
                );
              }
            },
          ),
      ],
    );
  }
}
