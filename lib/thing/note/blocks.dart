import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../ui/kind.dart';
import '../../ui/say.dart';
import '../../ui/thing_picture.dart';
import 'doc.dart';

/// A picture or a drawing inside a note.
class PictureBlock extends StatelessWidget {
  const PictureBlock(this.line, {super.key, required this.onTap, required this.onHold});
  final Line line;
  final VoidCallback onTap;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final f = line.ref ?? const FileRef();
    final drawing = line.t == 'draw';
    return LayoutBuilder(
      builder: (context, box) => YfPress(
        onTap: onTap,
        onLongPress: onHold,
        radius: YfRadii.card,
        label: drawing ? 'Drawing' : 'Picture, ${f.name}',
        child: ThingPicture(
          f.copyWith(mime: ''),
          kind: drawing ? 'drawing' : 'photo',
          height: (box.maxWidth / (f.shape ?? 1.5)).clamp(80, 560).toDouble(),
          radius: YfRadii.card,
          color: drawing ? YfBrand.yfme.light.surface : context.yf.raised,
          fit: drawing ? BoxFit.contain : BoxFit.cover,
        ),
      ),
    );
  }
}

/// A file inside a note.
class FileBlock extends StatelessWidget {
  const FileBlock(this.line, {super.key, required this.onTap, required this.onHold});
  final Line line;
  final VoidCallback onTap;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final f = line.ref ?? const FileRef();
    return YfPress(
      onTap: onTap,
      onLongPress: onHold,
      radius: YfRadii.badge,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: FileBadge.size),
        child: Row(
          spacing: YfSpace.m,
          children: [
            FileBadge(f.ext),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(f.name, style: YfType.strong.copyWith(color: p.ink)),
                  Text(
                    'Attached, ${sayBytes(f.size)}',
                    style: YfType.caption.copyWith(color: p.inkSoft),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small table. Its cells are written in place; below it are its rows and columns while it is in use.
class TableBlock extends StatefulWidget {
  const TableBlock(this.line, {super.key, required this.onChange, required this.onRemove});
  final Line line;
  final void Function(List<List<String>> rows, {bool typed}) onChange;
  final VoidCallback onRemove;

  /// Two by two, to begin with.
  static const empty = [
    ['', ''],
    ['', ''],
  ];

  @override
  State<TableBlock> createState() => _TableBlockState();
}

class _TableBlockState extends State<TableBlock> {
  final _cells = <(int, int), TextEditingController>{};
  final _focus = FocusNode();
  (int, int)? _at;

  List<List<String>> get _rows => widget.line.rows;
  int get _wide => _rows.fold(1, (n, r) => r.length > n ? r.length : n);

  /// Every row equally long.
  List<List<String>> get _even => [
    for (final r in _rows) [...r, for (var i = r.length; i < _wide; i++) ''],
  ];

  @override
  void didUpdateWidget(TableBlock old) {
    super.didUpdateWidget(old);
    for (final MapEntry(key: (r, c), value: cell) in _cells.entries) {
      final now = _rows.elementAtOrNull(r)?.elementAtOrNull(c) ?? '';
      if (cell.text == now) continue;
      cell.value = TextEditingValue(
        text: now,
        selection: TextSelection.collapsed(
          offset: moved(cell.text, now, cell.selection.end.clamp(0, cell.text.length)),
        ),
      );
    }
  }

  @override
  void dispose() {
    for (final c in _cells.values) {
      c.dispose();
    }
    _focus.dispose();
    super.dispose();
  }

  void _write(int r, int c, String text) => widget.onChange(_even..[r][c] = text, typed: true);

  Widget _cell(BuildContext context, int r, int c) {
    final p = context.yf;
    return TextField(
      controller: _cells.putIfAbsent((
        r,
        c,
      ), () => TextEditingController(text: _rows[r].elementAtOrNull(c) ?? '')),
      maxLines: null,
      onTap: () => setState(() => _at = (r, c)),
      onChanged: (text) => _write(r, c, text),
      textInputAction: TextInputAction.newline,
      style: (r == 0 ? YfType.strong : YfType.body).copyWith(color: p.ink),
      decoration: InputDecoration(
        filled: false,
        isDense: true,
        semanticCounterText: '',
        contentPadding: const EdgeInsets.symmetric(horizontal: YfSpace.m, vertical: YfSpace.m),
        border: InputBorder.none,
        focusedBorder: InputBorder.none,
        hint: Semantics(
          label: 'Row ${r + 1}, column ${c + 1}',
          child: Text('', style: YfType.body),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final n = _wide;
    final (r, c) = _at ?? (0, 0);
    Widget button(IconData icon, String label, VoidCallback? onTap) =>
        YfIconButton(icon: icon, label: label, onTap: onTap);
    return Focus(
      focusNode: _focus,
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (_) => setState(() {}),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: p.surface,
            borderRadius: BorderRadius.circular(YfRadii.card),
            clipBehavior: Clip.antiAlias,
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Table(
                  defaultColumnWidth: FixedColumnWidth((box.maxWidth / n).clamp(110, 900)),
                  border: TableBorder.symmetric(inside: BorderSide(color: p.line)),
                  children: [
                    for (var i = 0; i < _rows.length; i++)
                      TableRow(children: [for (var j = 0; j < n; j++) _cell(context, i, j)]),
                  ],
                ),
              ),
            ),
          ),
          if (_focus.hasFocus || _at != null)
            TextFieldTapRegion(
              child: Wrap(
                children: [
                  button(Ph.rowsPlusBottom, 'Add a row', () {
                    widget.onChange([..._even]..insert(r + 1, List.filled(n, '')));
                  }),
                  button(Ph.columnsPlusRight, 'Add a column', () {
                    widget.onChange([for (final x in _even) x..insert(c + 1, '')]);
                  }),
                  button(
                    Ph.rows,
                    'Take out this row',
                    _rows.length < 2
                        ? null
                        : () {
                            _at = (0, 0);
                            widget.onChange(_even..removeAt(r.clamp(0, _rows.length - 1)));
                          },
                  ),
                  button(
                    Ph.columns,
                    'Take out this column',
                    n < 2
                        ? null
                        : () {
                            _at = (0, 0);
                            widget.onChange([
                              for (final x in _even) x..removeAt(c.clamp(0, n - 1)),
                            ]);
                          },
                  ),
                  button(Ph.trash, 'Take out the table', widget.onRemove),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
