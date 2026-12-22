part of '../note.dart';

/// The end of a list: one more line.
class _AddLine extends StatelessWidget {
  const _AddLine(this.onTap);
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      YfQuietButton(label: 'Add a line', icon: Ph.plus, onPage: true, onTap: onTap);
}

/// A note that waits for its day.
class _Later extends StatelessWidget {
  const _Later(this.day, {required this.onOpen});
  final DateTime day;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => YfPage(
    title: '',
    children: [
      const SizedBox(height: YfSpace.xxl),
      YfEmpty(
        icon: Ph.envelopeSimple,
        title: 'It opens on ${sayDate(day, year: true)}',
        detail: 'You wrote this for later.',
        action: YfQuietButton(
          label: 'Read it now',
          icon: Ph.envelopeSimpleOpen,
          expand: false,
          onPage: true,
          onTap: onOpen,
        ),
      ),
    ],
  );
}

class _LinkSheet extends StatefulWidget {
  const _LinkSheet({required this.words, required this.url});
  final String words;
  final String url;

  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  late final _words = TextEditingController(text: widget.words);
  late final _url = TextEditingController(text: widget.url);
  String? _wrong;

  @override
  void dispose() {
    _words.dispose();
    _url.dispose();
    super.dispose();
  }

  void _done() {
    var url = _url.text.trim();
    if (!url.contains(':') && url.contains('.')) url = 'https://$url';
    final at = Uri.tryParse(url);
    if (at == null || !const {'http', 'https', 'mailto', 'tel'}.contains(at.scheme)) {
      setState(() => _wrong = 'Write an address, like walks.example');
      return;
    }
    Navigator.of(context).pop((_words.text, url));
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Text('Link', style: YfType.heading.copyWith(color: context.yf.ink)),
      PlainField(controller: _words, label: 'Words'),
      PlainField(
        controller: _url,
        label: 'Address',
        error: _wrong,
        keyboard: TextInputType.url,
        autofocus: true,
        onSubmitted: _done,
      ),
      YfPrimaryButton(label: 'Put it in', icon: Ph.check, onTap: _done),
      if (widget.url.isNotEmpty)
        YfQuietButton(
          label: 'Only words again',
          icon: Ph.linkBreak,
          onTap: () => Navigator.of(context).pop((widget.words, '')),
        ),
    ],
  );
}

/// A picture of a note on the whole screen.
class _PictureAlone extends StatelessWidget {
  const _PictureAlone(this.file);
  final FileRef file;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      fit: StackFit.expand,
      children: [
        InteractiveViewer(
          maxScale: 8,
          child: Semantics(
            label: file.name,
            image: true,
            child: ThingPicture(
              file.copyWith(mime: ''),
              kind: 'photo',
              radius: 0,
              fit: BoxFit.contain,
              color: context.yf.bg,
            ),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: Padding(
              padding: const EdgeInsets.all(YfSpace.cards),
              child: YfIconButton(
                icon: Ph.x,
                label: 'Close',
                color: context.yf.surface,
                onTap: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
