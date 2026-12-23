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
import '../system/next_drop.dart';
import '../system/pick.dart';
import '../system/screen_recorder.dart';
import '../ui/explain.dart';
import '../ui/night.dart';
import '../ui/plain_field.dart';
import '../ui/say.dart';
import 'camera.dart';

/// The ways in on Drop, in the order of the picture. The name is what `/drop?way=` takes.
enum DropWay {
  photos('Photos', Ph.image),
  videos('Videos', Ph.filmStrip),
  files('Files', Ph.file),
  folder('Folder', Ph.folder),
  camera('Camera', Ph.camera),
  scan('Scan paper', Ph.scan),
  voice('Voice', Ph.microphone),
  note('Note', Ph.notePencil),
  drawing('Drawing', Ph.scribbleLoop),
  screen('Record screen', Ph.monitorPlay),
  place('Place', Ph.mapPin),
  contact('Contact', Ph.user);

  const DropWay(this.label, this.icon);
  final String label;
  final IconData icon;

  static DropWay? of(String? name) => values.where((w) => w.name == name).firstOrNull;
}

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
      case DropWay.voice:
        return await page('/voice');
      case DropWay.note:
        return await page('/note');
      case DropWay.drawing:
        return await page('/draw');
      case DropWay.screen:
        return await _screen(context, ref, note);
      case DropWay.place:
        return await _place(context, ref, note);
      case DropWay.contact:
        return await _contact(context, ref, note);
    }
  } on Object catch (e) {
    if (context.mounted) showFailure(context, e);
    return false;
  }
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
  final picker = ref.read(pickerProvider);
  if (!await picker.mayLocate) {
    if (!context.mounted) return false;
    final go = await explain(
      context,
      icon: Ph.mapPin,
      title: 'Drop where you are',
      text: 'yfme asks for your place only now. It stays on your devices.',
    );
    if (!go) return false;
  }
  Place? at;
  try {
    at = await picker.here();
  } on AppFailure {
    // A place can also be written down.
  }
  if (!context.mounted) return false;
  final said = await showYfSheet<(String, String)>(context, builder: (_) => _PlaceSheet(at: at));
  if (said == null) return false;
  final (name, more) = said;
  return await ref.dropNext(
        Drop(
          kind: 'place',
          title: name,
          text: more.isEmpty ? null : more,
          note: note.trim().isEmpty ? null : note.trim(),
          more: {if (at != null) 'place': at.copyWith(name: name).toJson()},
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
  Widget build(BuildContext context) => _Sheet(
    title: '${sayNumber(widget.files.length)} things as one',
    children: [
      PlainField(controller: _note, label: 'Why you keep them', onSubmitted: _done),
      YfPrimaryButton(label: 'Drop them', icon: Ph.arrowUp, onTap: _done),
    ],
  );
}

class _PlaceSheet extends StatefulWidget {
  const _PlaceSheet({required this.at});
  final Place? at;

  @override
  State<_PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<_PlaceSheet> {
  late final _name = TextEditingController(text: widget.at == null ? '' : 'I was here');
  final _more = TextEditingController();
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    _name.selection = TextSelection(baseOffset: 0, extentOffset: _name.text.length);
  }

  @override
  void dispose() {
    _name.dispose();
    _more.dispose();
    super.dispose();
  }

  void _done() {
    if (_name.text.trim().isEmpty) return setState(() => _missing = true);
    Navigator.of(context).pop((_name.text.trim(), _more.text.trim()));
  }

  @override
  Widget build(BuildContext context) => _Sheet(
    title: 'A place',
    text: widget.at == null
        ? 'This device does not say where it is. Write the place down.'
        : 'Found within ${widget.at!.metres} metres.',
    children: [
      PlainField(
        controller: _name,
        label: 'What is here',
        error: _missing ? 'Give it a name' : null,
        autofocus: true,
      ),
      PlainField(
        controller: _more,
        label: 'More, like the floor or the street',
        onSubmitted: _done,
      ),
      YfPrimaryButton(label: 'Drop it', icon: Ph.arrowUp, onTap: _done),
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
    String safe(String s) => s.replaceAllMapped(RegExp(r'[\\;,]'), (m) => '\\${m.group(0)}');
    Navigator.of(context).pop(
      Person(
        name: name,
        lines: [if (phone.isNotEmpty) phone, if (mail.isNotEmpty) mail],
        card: [
          'BEGIN:VCARD',
          'VERSION:3.0',
          'N:;${safe(name)};;;',
          'FN:${safe(name)}',
          if (phone.isNotEmpty) 'TEL:${safe(phone)}',
          if (mail.isNotEmpty) 'EMAIL:${safe(mail)}',
          'END:VCARD',
          '',
        ].join('\r\n'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _Sheet(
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
    return _Sheet(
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

class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, this.text, required this.children});
  final String title;
  final String? text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(title, style: YfType.heading.copyWith(color: p.ink)),
        if (text != null) Text(text!, style: YfType.body.copyWith(color: p.inkSoft)),
        ...children,
      ],
    );
  }
}
