import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/collection_look.dart';
import '../ui/plain_field.dart';
import '../ui/say.dart';

/// Everything that can be done with a collection itself. [open] is true on its own page, which goes with it.
Future<void> showCollectionMenu(
  BuildContext context,
  WidgetRef ref,
  Map<String, Object?> c, {
  bool open = false,
}) async {
  final what = await showYfSheet<String>(
    context,
    builder: (context) => _sheet(context, str(c['name']), [
      for (final (id, icon, label) in const [
        ('edit', Ph.pencilSimple, 'Name, colour and icon'),
        ('order', Ph.sortAscending, 'Change the order'),
        ('remove', Ph.trash, 'Remove it'),
      ])
        YfRow(
          icon: icon,
          title: label,
          detail: id == 'remove' ? 'Its things stay in the chat' : null,
          onTap: () => Navigator.of(context).pop(id),
        ),
    ]),
  );
  if (what == null || !context.mounted) return;
  switch (what) {
    case 'edit':
      await showYfSheet<String>(context, builder: (_) => EditCollection(of: c));
    case 'order':
      await showYfSheet<void>(context, builder: (_) => const _Order());
    case 'remove':
      final sure = await showYfSheet<bool>(context, builder: (_) => _Remove(c));
      if (sure != true || !context.mounted) return;
      if (await ref.run(RemoveCollection(str(c['id']))) == null || !context.mounted) return;
      showYfToast(context, '${c['name']} is gone. Its things stay.');
      if (!open) return;
      final here = Navigator.of(context);
      here.canPop() ? here.pop() : context.go('/collections');
  }
}

Widget _sheet(BuildContext context, String title, List<Widget> children) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  spacing: YfSpace.m,
  children: [
    Semantics(
      header: true,
      child: Text(title, style: YfType.heading.copyWith(color: context.yf.ink)),
    ),
    ...children,
  ],
);

class _Remove extends StatelessWidget {
  const _Remove(this.c);
  final Map<String, Object?> c;

  @override
  Widget build(BuildContext context) {
    final n = whole(c['count']);
    return _sheet(context, 'Remove ${c['name']}?', [
      Text(
        n == 0
            ? 'Nothing is in it.'
            : n == 1
            ? 'The one thing in it stays in your chat.'
            : 'The ${sayNumber(n)} things in it stay in your chat.',
        style: YfType.body.copyWith(color: context.yf.inkSoft),
      ),
      YfQuietButton(
        label: 'Remove it',
        icon: Ph.trash,
        danger: true,
        onTap: () => Navigator.of(context).pop(true),
      ),
      YfQuietButton(label: 'Keep it', onTap: () => Navigator.of(context).pop(false)),
    ]);
  }
}

/// The name, the colour and the icon, of a new one or of one that is there. Gives the id once it is saved.
class EditCollection extends ConsumerStatefulWidget {
  const EditCollection({super.key, this.of});
  final Map<String, Object?>? of;

  @override
  ConsumerState<EditCollection> createState() => _EditCollectionState();
}

class _EditCollectionState extends ConsumerState<EditCollection> {
  late final _name = TextEditingController(text: str(widget.of?['name']));
  late YfSwatch _color = widget.of == null
      ? YfSwatch.plum
      : collectionSwatch(str(widget.of!['color']));
  late String _icon = widget.of == null ? 'stack' : str(widget.of!['icon']);
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _asked = true);
    final id = str(widget.of?['id']);
    final done = await ref.run(
      SaveCollection({'name': name, 'color': _color.name, 'icon': _icon}, id: id),
    );
    if (done != null && mounted) Navigator.of(context).pop(id.isEmpty ? str(done['value']) : id);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    Widget pick({
      required bool on,
      required String label,
      required VoidCallback onTap,
      required Color color,
      Widget? child,
    }) => YfPress(
      onTap: onTap,
      radius: YfRadii.chip,
      selected: on,
      label: label,
      color: color,
      child: SizedBox.square(dimension: 48, child: Center(child: child)),
    );
    return _sheet(context, widget.of == null ? 'New collection' : 'Name, colour and icon', [
      PlainField(
        controller: _name,
        label: 'Name',
        autofocus: widget.of == null,
        error: _asked && _name.text.trim().isEmpty ? 'It needs a name' : null,
        onSubmitted: _save,
      ),
      Text('Colour', style: YfType.caption.copyWith(color: p.inkSoft)),
      Wrap(
        spacing: YfSpace.s,
        runSpacing: YfSpace.s,
        children: [
          for (final s in YfSwatch.values)
            pick(
              on: s == _color,
              label: s.name,
              color: s.color,
              onTap: () => setState(() => _color = s),
              child: s == _color ? Icon(PhBold.check, size: 20, color: s.on) : null,
            ),
        ],
      ),
      Text('Icon', style: YfType.caption.copyWith(color: p.inkSoft)),
      Wrap(
        spacing: YfSpace.s,
        runSpacing: YfSpace.s,
        children: [
          for (final MapEntry(key: name, value: icon) in collectionIcons.entries)
            pick(
              on: name == _icon,
              label: _words(name),
              color: name == _icon ? _color.color : p.raised,
              onTap: () => setState(() => _icon = name),
              child: Icon(icon, size: 22, color: name == _icon ? _color.on : p.ink),
            ),
        ],
      ),
      YfPrimaryButton(label: widget.of == null ? 'Make it' : 'Save', onTap: _save),
    ]);
  }

  /// `shoppingBag` is read out as "shopping bag".
  static String _words(String name) =>
      name.replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}');
}

/// All collections in a list whose lines are dragged to their places. A screen reader gets "move up" and "move down".
class _Order extends ConsumerStatefulWidget {
  const _Order();

  @override
  ConsumerState<_Order> createState() => _OrderState();
}

class _OrderState extends ConsumerState<_Order> {
  /// What was dragged shows at once, before the core has it.
  List<Map<String, Object?>>? _mine;

  Future<void> _move(int from, int to) async {
    final list = _mine!..insert(to, _mine!.removeAt(from));
    setState(() {});
    // The place between its two neighbours, so only one collection changes.
    double at(int i) => real(list[i]['order']);
    final order = list.length < 2
        ? 0.0
        : to == 0
        ? at(1) - 1
        : to == list.length - 1
        ? at(to - 1) + 1
        : (at(to - 1) + at(to + 1)) / 2;
    list[to] = {...list[to], 'order': order};
    // The core compares a thousandth. Without room between two neighbours all get new places.
    final tight = to > 0 && to < list.length - 1 && (at(to + 1) - at(to - 1)).abs() < .01;
    if (!tight) {
      await ref.run(SaveCollection({'order': order}, id: str(list[to]['id'])));
      return;
    }
    for (final (i, c) in [...list].indexed) {
      list[i] = {...c, 'order': i};
      if (await ref.run(SaveCollection({'order': i}, id: str(c['id']))) == null) return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    _mine ??= switch (ref.watch(askProvider(const Ask('collections'))).value) {
      null => null,
      final a => listOf(a['collections'], object).toList(),
    };
    return _sheet(context, 'Change the order', [
      ReorderableListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        itemCount: _mine?.length ?? 0,
        onReorderItem: (from, to) => _move(from, to).ignore(),
        itemBuilder: (context, i) {
          final c = _mine![i];
          final swatch = collectionSwatch(str(c['color']));
          return ColoredBox(
            key: ValueKey(c['id']),
            color: p.surface,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                spacing: YfSpace.m,
                children: [
                  Container(
                    width: YfSize.badge,
                    height: YfSize.badge,
                    decoration: BoxDecoration(
                      color: swatch.color,
                      borderRadius: BorderRadius.circular(YfRadii.badge),
                    ),
                    child: Icon(collectionIcon(str(c['icon'])), size: 20, color: swatch.on),
                  ),
                  Expanded(
                    child: Text(str(c['name']), style: YfType.strong.copyWith(color: p.ink)),
                  ),
                  // Only the handle drags, so that the sheet can still be scrolled.
                  ReorderableDragStartListener(
                    index: i,
                    child: SizedBox.square(
                      dimension: YfSize.minTap,
                      child: Icon(Ph.dotsSixVertical, size: 20, color: p.inkSoft),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
      YfPrimaryButton(label: 'Done', onTap: () => Navigator.of(context).pop()),
    ]);
  }
}
