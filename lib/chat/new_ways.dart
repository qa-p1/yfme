import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../system/next_drop.dart';
import '../system/ring.dart';
import '../system/scanner.dart';
import '../ui/ask_sheet.dart';
import '../ui/bar_code.dart';
import '../ui/explain.dart';
import '../ui/plain_field.dart';
import '../ui/say.dart';
import '../ui/when_field.dart';
import 'diary.dart';
import 'keep_here.dart';
import 'said_amounts.dart';
import 'unlock.dart';

// Small things that are kept often. Each takes the words that were written or said, and asks in a sheet for what is missing.
// All give true when something was kept.

/// Asks the system once whether reminders may ring.
Future<void> mayRing(BuildContext context, WidgetRef ref) => askToRing(
  ref,
  explain: () => explain(
    context,
    icon: Ph.bell,
    title: 'Let it ring',
    text: 'yfme shows a notification when a reminder is due, and for nothing you did not ask for.',
  ),
);

/// A reminder in a few minutes.
Future<bool> dropTimer(BuildContext context, WidgetRef ref, String words) async {
  final said =
      timerIn(words) ??
      await showYfSheet<({Duration time, String what})>(
        context,
        builder: (_) => _TimerSheet(words),
      );
  if (said == null || !context.mounted) return false;
  final (:time, :what) = said;
  final long = sayTimer(time);
  final name = what.isEmpty ? 'Timer, $long' : capital(what);
  final id = await ref.dropNext(
    Drop(
      kind: 'event',
      title: name,
      remind: Remind(at: Clock.now().add(time), text: name),
    ),
  );
  if (id == null || !context.mounted) return id != null;
  showYfToast(context, 'It rings in $long');
  await mayRing(context, ref);
  return true;
}

/// `30 seconds`, `10 minutes`, `1 hour 30 minutes`.
String sayTimer(Duration d) => [
  if (d.inHours > 0) sayCount(d.inHours, 'hour'),
  if (d.inMinutes % 60 > 0) sayCount(d.inMinutes % 60, 'minute'),
  if (d.inSeconds % 60 > 0) sayCount(d.inSeconds % 60, 'second'),
].join(' ');

/// A line in the diary of today.
Future<bool> dropDiary(BuildContext context, WidgetRef ref, String words) async {
  var said = words.trim();
  if (said.isEmpty) {
    said =
        await showYfSheet<String>(
          context,
          builder: (_) => const _WordsSheet(
            title: 'Diary',
            text: 'It goes to the note of today, with the time.',
            label: 'What happened?',
            button: 'Write it down',
          ),
        ) ??
        '';
  }
  if (said.trim().isEmpty || !context.mounted) return false;
  // What goes to one device only, or is hidden, gets a note of its own.
  if (!ref.read(nextDropProvider).isPlain) return await ref.dropNext(newDiary(said)) != null;
  final note = await addToDiary(ref.read(coreProvider), said);
  if (!context.mounted) return true;
  showYfToast(
    context,
    'In your diary of today',
    action: 'Open',
    onAction: () => context.push('/thing/$note').ignore(),
  );
  return true;
}

/// What was spent, and on what. It stands under Receipts with its amount.
Future<bool> dropSpent(BuildContext context, WidgetRef ref, String words) async {
  var said = moneyIn(words);
  if (said == null || said.what.isEmpty) {
    said = await showYfSheet<({String amount, String sign, String what})>(
      context,
      builder: (_) => _SpentSheet(
        amount: said == null ? '' : '${said.sign}${said.amount}',
        what: said?.what ?? words.trim(),
      ),
    );
  }
  if (said == null || !context.mounted) return false;
  final what = said.what.isEmpty ? 'Spent' : capital(said.what);
  final id = await ref.dropNext(
    Drop(
      kind: 'note',
      title: what,
      text: '${said.sign}${said.amount}',
      more: {
        'tag/spending': true,
        'facts': [Fact(f: 'total', v: said.amount).toJson()],
      },
    ),
  );
  if (id == null || !context.mounted) return id != null;
  showYfToast(
    context,
    '${said.sign}${said.amount} is under Receipts',
    action: 'Open',
    onAction: () => context.push('/collections/receipts').ignore(),
  );
  return true;
}

/// A day that comes every year.
Future<bool> dropBirthday(BuildContext context, WidgetRef ref, String words) async {
  ({String name, DateTime day})? said;
  var name = words.replaceAll(
    RegExp(r"(['’]s)?\s*\bbirthday\b( (is|on))*", caseSensitive: false),
    ' ',
  );
  name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (name.isNotEmpty) {
    final got = await ref.read(coreProvider).ask(Ask('when', {'text': name}));
    final u = Understood.fromJson(got['when'], name);
    final who = u.text
        .replaceFirst(RegExp(r"(\s+(is|on|the))+$|['’]s$", caseSensitive: false), '')
        .trim();
    if (u.at case final at? when who.isNotEmpty) {
      said = (name: who, day: at);
    } else {
      name = who;
    }
  }
  if (!context.mounted) return false;
  said ??= await showYfSheet<({String name, DateTime day})>(
    context,
    builder: (_) => _BirthdaySheet(name),
  );
  if (said == null || !context.mounted) return false;
  final now = Clock.now();
  var at = DateTime(now.year, said.day.month, said.day.day, 9);
  if (!at.isAfter(now)) at = DateTime(now.year + 1, said.day.month, said.day.day, 9);
  // Counted from the last one, or it would be the 1st of March, or be left out until the next.
  final leap = said.day.month == 2 && said.day.day == 29;
  if (leap) {
    at = [for (var y = now.year; y > now.year - 9; y--) DateTime(y, 2, 29, 9)]
        .firstWhere((d) => d.day == 29 && !d.isAfter(now));
  }
  final who = capital(said.name);
  final title = '$who’s birthday';
  final id = await ref.dropNext(
    Drop(
      kind: 'event',
      title: title,
      remind: Remind(at: at, every: 'year', text: title),
      more: {'tag/birthday': true, if (leap) 'remind_done': now.millisecondsSinceEpoch},
    ),
  );
  if (id == null || !context.mounted) return id != null;
  showYfToast(context, 'It rings every year on ${sayDate(at, year: false)}');
  await mayRing(context, ref);
  return true;
}

/// Words that are sealed from the start, and stand only on the Hidden page. It is unlocked before anything is written, so that
/// a PIN nobody remembers costs no words.
Future<bool> dropSecret(BuildContext context, WidgetRef ref, String words) async {
  final core = ref.read(coreProvider);
  final open = core.now.lock.open;
  if (!await askUnlock(context, ref)) return false;
  String? id;
  try {
    if (!context.mounted) return false;
    final said = await showYfSheet<({String name, String words})>(
      context,
      builder: (_) => _SecretSheet(words.trim()),
    );
    if (said == null || !context.mounted) return false;
    id = await ref.dropNext(
      Drop(
        kind: 'note',
        title: said.name.isEmpty ? 'A secret' : said.name,
        text: said.words,
        hidden: true,
      ),
    );
  } finally {
    // It was unlocked only for this.
    if (!open) await core.run(const LockNow());
  }
  if (id == null || !context.mounted) return id != null;
  showYfToast(
    context,
    'Kept on Hidden',
    action: 'Open',
    onAction: () => context.push('/hidden').ignore(),
  );
  return true;
}

/// The card of a shop. What its till scans shows on the thing's page.
Future<bool> dropShopCard(BuildContext context, WidgetRef ref, String words) async {
  // The number is the last word with figures in it, the name all before.
  final m = RegExp(r'^(.*?)\s*\b([A-Z0-9-]*\d[\d A-Z-]{3,})$').firstMatch(words.trim());
  final said = await showYfSheet<({String name, String code, bool qr})>(
    context,
    builder: (_) => ShopCardSheet(name: m?[1] ?? words.trim(), code: m?[2] ?? ''),
  );
  if (said == null) return false;
  return await ref.dropNext(
        Drop(
          kind: 'code',
          title: said.name,
          text: said.code,
          more: {'card': said.qr ? 'qr' : 'bars'},
        ),
      ) !=
      null;
}

class _TimerSheet extends StatefulWidget {
  const _TimerSheet(this.what);
  final String what;

  @override
  State<_TimerSheet> createState() => _TimerSheetState();
}

class _TimerSheetState extends State<_TimerSheet> {
  late final _what = TextEditingController(text: widget.what);
  final _long = TextEditingController();
  int? _minutes = 10;
  bool _wrong = false;

  @override
  void dispose() {
    _what.dispose();
    _long.dispose();
    super.dispose();
  }

  void _done() {
    final own = _long.text.trim();
    final time = own.isEmpty
        ? (_minutes == null ? null : Duration(minutes: _minutes!))
        : timerIn(own)?.time;
    if (time == null) return setState(() => _wrong = true);
    Navigator.of(context).pop((time: time, what: _what.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AskSheet(
    title: 'A timer',
    children: [
      YfChips<int>(
        inCard: true,
        choices: [
          for (final m in const [1, 3, 5, 10, 15, 30, 60])
            YfChoice(m, sayTimer(Duration(minutes: m))),
        ],
        value: _minutes,
        onChanged: (m) => setState(() {
          _minutes = m;
          _long.clear();
          _wrong = false;
        }),
      ),
      PlainField(
        controller: _long,
        label: 'Or another time, like 25 minutes',
        error: _wrong ? 'Write how long, like 25 minutes' : null,
        onChanged: (x) => setState(() {
          _minutes = x.trim().isEmpty ? 10 : null;
          _wrong = false;
        }),
      ),
      PlainField(controller: _what, label: 'What for', onSubmitted: _done),
      YfPrimaryButton(label: 'Start it', icon: Ph.timer, onTap: _done),
    ],
  );
}

/// One field of words.
class _WordsSheet extends StatefulWidget {
  const _WordsSheet({
    required this.title,
    required this.text,
    required this.label,
    required this.button,
  });
  final String title;
  final String text;
  final String label;
  final String button;

  @override
  State<_WordsSheet> createState() => _WordsSheetState();
}

class _WordsSheetState extends State<_WordsSheet> {
  final _words = TextEditingController();

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AskSheet(
    title: widget.title,
    text: widget.text,
    children: [
      PlainField(
        controller: _words,
        label: widget.label,
        autofocus: true,
        lines: 8,
        onChanged: (_) => setState(() {}),
      ),
      YfPrimaryButton(
        label: widget.button,
        icon: Ph.arrowUp,
        onTap: _words.text.trim().isEmpty ? null : () => Navigator.of(context).pop(_words.text),
      ),
    ],
  );
}

class _SpentSheet extends StatefulWidget {
  const _SpentSheet({required this.amount, required this.what});
  final String amount;
  final String what;

  @override
  State<_SpentSheet> createState() => _SpentSheetState();
}

class _SpentSheetState extends State<_SpentSheet> {
  late final _amount = TextEditingController(text: widget.amount);
  late final _what = TextEditingController(text: widget.what);
  bool _wrong = false;

  @override
  void dispose() {
    _amount.dispose();
    _what.dispose();
    super.dispose();
  }

  void _done() {
    final got = moneyIn(_amount.text);
    if (got == null) return setState(() => _wrong = true);
    Navigator.of(context).pop((amount: got.amount, sign: got.sign, what: _what.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AskSheet(
    title: 'What you spent',
    text: 'It stands under Receipts, in your collections.',
    children: [
      PlainField(
        controller: _amount,
        label: 'How much',
        error: _wrong ? 'Write an amount, like 12.50' : null,
        // Signs like € stand on no number pad.
        keyboard: TextInputType.text,
        autofocus: widget.amount.isEmpty,
      ),
      PlainField(controller: _what, label: 'What for', onSubmitted: _done),
      YfPrimaryButton(label: 'Drop it', icon: Ph.arrowUp, onTap: _done),
    ],
  );
}

class _BirthdaySheet extends StatefulWidget {
  const _BirthdaySheet(this.name);
  final String name;

  @override
  State<_BirthdaySheet> createState() => _BirthdaySheetState();
}

class _BirthdaySheetState extends State<_BirthdaySheet> {
  late final _name = TextEditingController(text: capital(widget.name));
  DateTime? _day;
  bool _missing = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final now = Clock.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _day ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (day != null && mounted) setState(() => _day = day);
  }

  void _done() {
    final (name, day) = (_name.text.trim(), _day);
    if (name.isEmpty || day == null) return setState(() => _missing = true);
    Navigator.of(context).pop((name: name, day: day));
  }

  @override
  Widget build(BuildContext context) => AskSheet(
    title: 'A birthday',
    text: 'It rings every year at 9:00.',
    children: [
      PlainField(
        controller: _name,
        label: 'Whose',
        error: _missing && _name.text.trim().isEmpty ? 'Give the name' : null,
        autofocus: widget.name.isEmpty,
        onChanged: (_) => setState(() {}),
      ),
      YfRow(
        icon: Ph.calendar,
        title: _day == null ? 'Pick the day' : sayDate(_day!, year: false),
        detail: _missing && _day == null ? 'The day is missing' : null,
        onTap: () => _pick().ignore(),
      ),
      YfPrimaryButton(label: 'Drop it', icon: Ph.arrowUp, onTap: _done),
    ],
  );
}

class _SecretSheet extends StatefulWidget {
  const _SecretSheet(this.words);
  final String words;

  @override
  State<_SecretSheet> createState() => _SecretSheetState();
}

class _SecretSheetState extends State<_SecretSheet> {
  final _name = TextEditingController();
  late final _words = TextEditingController(text: widget.words);

  @override
  void dispose() {
    _name.dispose();
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AskSheet(
    title: 'A secret',
    text: 'It is sealed on all your devices and shows only on the Hidden page.',
    children: [
      PlainField(controller: _name, label: 'A name for it', autofocus: true),
      PlainField(
        controller: _words,
        label: 'What to hide',
        lines: 8,
        onChanged: (_) => setState(() {}),
      ),
      YfPrimaryButton(
        label: 'Hide it',
        icon: Ph.lockKey,
        onTap: _words.text.trim().isEmpty
            ? null
            : () => Navigator.of(context).pop((name: _name.text.trim(), words: _words.text.trim())),
      ),
    ],
  );
}

/// The name of a shop and the code on its card, scanned or written.
class ShopCardSheet extends ConsumerStatefulWidget {
  const ShopCardSheet({super.key, this.name = '', this.code = ''});
  final String name;
  final String code;

  @override
  ConsumerState<ShopCardSheet> createState() => _ShopCardSheetState();
}

class _ShopCardSheetState extends ConsumerState<ShopCardSheet> {
  late final _name = TextEditingController(text: widget.name);
  late final _code = TextEditingController(text: widget.code);
  bool _qr = false;
  bool _missing = false;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final got = await context.push<String>('/code?card=1');
    if (got == null || !mounted) return;
    setState(() {
      _code.text = got;
      _qr = barsOf(got) == null;
      _missing = false;
    });
  }

  void _done() {
    var code = _code.text.trim();
    // The gaps between printed figures are only for the eye.
    if (RegExp(r'^[\d ]+$').hasMatch(code)) code = code.replaceAll(' ', '');
    if (code.isEmpty) return setState(() => _missing = true);
    final name = _name.text.trim();
    Navigator.of(context).pop((
      name: name.isEmpty ? 'Shop card' : capital(name),
      code: code,
      qr: _qr || barsOf(code) == null,
    ));
  }

  @override
  Widget build(BuildContext context) => AskSheet(
    title: 'A shop card',
    text: 'yfme shows its code again, for the till to scan.',
    children: [
      PlainField(controller: _name, label: 'Which shop'),
      PlainField(
        controller: _code,
        label: 'The number on it',
        error: _missing ? 'Scan the card, or write its number' : null,
        keyboard: TextInputType.visiblePassword,
        onSubmitted: _done,
      ),
      if (ref.watch(scannerProvider).can)
        YfQuietButton(label: 'Scan the card', icon: Ph.barcode, onTap: () => _scan().ignore()),
      YfChips<bool>(
        inCard: true,
        choices: const [
          YfChoice(false, 'Bars', icon: Ph.barcode),
          YfChoice(true, 'Square code', icon: Ph.qrCode),
        ],
        value: _qr,
        onChanged: (v) => setState(() => _qr = v),
      ),
      YfPrimaryButton(label: 'Drop it', icon: Ph.arrowUp, onTap: _done),
    ],
  );
}
