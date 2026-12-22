import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../system/look_at.dart';
import '../system/share_in.dart';
import '../ui/kind.dart';
import '../ui/pictures.dart';
import '../ui/say.dart';
import 'share/choices.dart';

/// Opens over the app something is shared from, with what is known at once. The title, the picture and the size come after.
/// Nothing is kept before "Keep it".
class SharePage extends ConsumerStatefulWidget {
  const SharePage({super.key});

  @override
  ConsumerState<SharePage> createState() => _SharePageState();
}

class _SharePageState extends ConsumerState<SharePage> {
  late final ShareIn _in = ref.read(shareInProvider)..now.addListener(_came);
  Shared? _shared;
  LinkLook? _look;
  StreamSubscription<LinkLook>? _looks;
  final _note = TextEditingController();
  final _collections = <String>{};
  Remind? _remind;

  /// Null is all devices.
  String? _to;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _came();
    WidgetsBinding.instance.addPostFrameCallback((_) => _in.shown().ignore());
  }

  /// Something was shared, also while the page is open already.
  void _came() {
    final s = _in.now.value;
    if (s == null || s == _shared) return;
    _looks?.cancel().ignore();
    final (d, plain) = (s.drop, ShareIn.take(s.items, subject: s.subject));
    _shared = s;
    _look = null;
    _gone = false;
    _note.text = d?.note ?? plain.note ?? '';
    _collections
      ..clear()
      ..addAll(d?.collections ?? const []);
    _remind = d?.remind;
    _to = d?.to;
    final link = s.link;
    if (link != null) {
      _looks = ref
          .read(lookAtProvider)(link)
          .listen(
            (l) => mounted ? setState(() => _look = l) : null,
            // Then it stays the link that it is.
            onError: (Object _) {},
          );
    }
    if (mounted) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) => _in.shown().ignore());
    }
  }

  @override
  void dispose() {
    _in.now.removeListener(_came);
    _looks?.cancel().ignore();
    _note.dispose();
    super.dispose();
  }

  Future<void> _leave({required bool kept}) async {
    // The window over the other app closes first, so that nobody sees the page below this one.
    if (await _in.done(kept: kept)) await Future<void>.delayed(YfMotion.standard);
    if (!mounted) return;
    final router = GoRouter.of(context);
    router.canPop() ? router.pop() : router.go('/chat');
  }

  void _keep() {
    final s = _shared;
    if (s == null || _gone) return;
    setState(() => _gone = true);
    final plain = ShareIn.take(s.items, subject: s.subject);
    final note = _note.text.trim();
    final l = _look;
    // It goes on by itself. What does not work brings the page back.
    _in
        .keep(
          s,
          plain.copyWith(
            // What the look found out already is not asked again.
            kind: switch (l?.kind) {
              'video' when !_What.reel(s.link!) => 'video',
              'sound' => 'sound',
              _ => plain.kind,
            },
            title: plain.title ?? (l == null || l.title.isEmpty ? null : l.title),
            note: note.isEmpty ? null : note,
            collections: _collections.toList(),
            remind: _remind,
            to: _to,
          ),
        )
        .ignore();
    _leave(kept: true).ignore();
  }

  void _close() {
    final s = _shared;
    if (s != null && !_gone) _in.forget(s).ignore();
    _gone = true;
    _leave(kept: false).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final s = _shared;
    if (s == null) {
      return YfPage(
        title: '',
        back: false,
        actions: [YfIconButton(icon: Ph.x, label: 'Close', onTap: _close)],
        children: const [
          YfEmpty(
            icon: Ph.shareNetwork,
            title: 'Nothing to keep yet',
            detail: 'Open another app, press Share there and pick yfme.',
          ),
        ],
      );
    }
    final l = _look;
    final what = _What.of(s, l);
    final problem = s.problem ?? l?.problem;
    final size = l?.size ?? what.size;
    return PopScope(
      onPopInvokedWithResult: (gone, _) {
        if (gone && !_gone) {
          _gone = true;
          _in.forget(s).ignore();
          _in.done(kept: false).ignore();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: YfSpace.m,
                        children: [
                          _Preview(what, s, picture: l?.picture, onClose: _close),
                          Semantics(
                            header: true,
                            child: Text(what.title, style: YfType.headline.copyWith(color: p.ink)),
                          ),
                          if (what.name.isNotEmpty)
                            Text(
                              what.name,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: YfType.body.copyWith(color: p.inkSoft),
                            ),
                          Row(
                            spacing: YfSpace.s,
                            children: [
                              Icon(
                                problem == null ? PhFill.checkCircle : Ph.warning,
                                size: 20,
                                color: problem == null ? p.accent : p.warn,
                              ),
                              Expanded(
                                child: Text(
                                  problem == null
                                      ? what.promise
                                      : s.problem != null
                                      ? problem.text
                                      : '${problem.text} You can keep the link and your note now, '
                                            'and try again later.',
                                  style: YfType.caption.copyWith(color: p.inkSoft),
                                ),
                              ),
                            ],
                          ),
                          _Why(_note, onChanged: () => setState(() {})),
                          const SizedBox(height: 0),
                          Semantics(
                            header: true,
                            child: Text('Put it in', style: YfType.title.copyWith(color: p.ink)),
                          ),
                          PutIn(
                            chosen: _collections,
                            onTurn: (id) => setState(
                              () => _collections.contains(id)
                                  ? _collections.remove(id)
                                  : _collections.add(id),
                            ),
                          ),
                          YfCard.rows(gap: 6, [
                            RemindRow(
                              note: _note.text,
                              name: what.name,
                              remind: _remind,
                              onChanged: (r) => setState(() => _remind = r),
                            ),
                            ToRow(to: _to, size: size, onChanged: (id) => setState(() => _to = id)),
                          ]),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, YfSpace.s, 20, YfSpace.xxl),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
                    child: YfPrimaryButton(
                      label: 'Keep it',
                      icon: Ph.arrowDown,
                      trailing: size == null ? null : sayBytes(size),
                      onTap: _keep,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What is being kept, in words.
class _What {
  const _What({
    required this.kind,
    required this.title,
    required this.name,
    required this.promise,
    this.size,
    this.host = '',
  });

  factory _What.of(Shared s, LinkLook? l) {
    final files = s.files.toList();
    if (files.isNotEmpty) {
      final sorts = {for (final f in files) f.sort};
      final one = files.length == 1;
      final word = files.first.folder
          ? 'folder'
          : sorts.length > 1
          ? 'thing'
          : switch (sorts.single) {
              'image' => 'photo',
              'video' => 'video',
              'audio' => 'sound',
              _ => 'file',
            };
      final sizes = files.map((f) => f.size);
      return _What(
        kind: word == 'thing' ? 'file' : word,
        title: one ? 'Keep this $word' : 'Keep ${sayCount(files.length, word)}',
        name: one ? files.first.fileName : s.subject,
        promise: 'It comes in as it is, in full quality. The original stays where it is.',
        size: sizes.contains(null) ? null : sizes.nonNulls.fold<int>(0, (a, b) => a + b),
      );
    }
    final link = s.link;
    if (link == null) {
      return _What(
        kind: 'text',
        title: 'Keep this text',
        name: s.words,
        promise: 'It is on all your devices, and you find it by any word in it.',
      );
    }
    final host = siteOf(link);
    final film = reel(link);
    final word = switch (l?.kind) {
      'video' => film ? 'reel' : 'video',
      'photo' => 'photo',
      'sound' => 'sound',
      'file' => 'file',
      _ => film ? 'reel' : 'page',
    };
    final words = s.words.replaceFirst(link, '').trim();
    final name = [l?.title ?? '', s.subject, words, link].firstWhere((x) => x.trim().isNotEmpty);
    return _What(
      kind: switch (word) {
        'page' => 'link',
        final w => w,
      },
      title: 'Keep this $word',
      name: name,
      host: host,
      promise: switch (word) {
        'page' =>
          'The page is saved as text with its pictures, so it stays even if the site goes away.',
        'sound' => 'The sound and its name will be saved, so it stays even if it is deleted there.',
        'photo' =>
          'The pictures and the caption will be saved, so they stay even if the post is deleted.',
        'file' => 'The file itself will be saved, so it stays even if the site goes away.',
        _ => 'Video, caption and sound will be saved, so it stays even if the post is deleted.',
      },
    );
  }

  /// Whether an address leads to a short video, before anything was asked.
  static bool reel(String url) => RegExp(
    r'(instagram\.com/(reel|reels|p|tv)/|tiktok\.com|youtu\.be/|youtube\.com/(watch|shorts)|/reel/|vimeo\.com/\d)',
  ).hasMatch(url);

  final String kind;
  final String title;
  final String name;
  final String promise;
  final int? size;
  final String host;
}

/// The picture above, or while there is none the sign of what it is. Also the way out.
class _Preview extends StatelessWidget {
  const _Preview(this.what, this.shared, {required this.picture, required this.onClose});
  final _What what;
  final Shared shared;
  final String? picture;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final shown = shared.files.where((f) => f.sort == 'image' && f.path != null).firstOrNull?.path;
    final at = picture ?? shown;
    final image = at == null
        ? null
        : at.startsWith('http')
        ? NetworkImage(at)
        : Pictures.of(context).at(at);
    final icon = Center(child: Icon(iconOfKind(what.kind), size: 56, color: p.accentText));
    final text = what.kind == 'text';
    return ClipRRect(
      borderRadius: BorderRadius.circular(YfRadii.picture),
      child: ColoredBox(
        color: p.surface,
        child: SizedBox(
          height: image == null ? 150 : 300,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (image == null || text)
                icon
              else
                Image(
                  image: image,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => icon,
                ),
              PositionedDirectional(
                start: YfSpace.m,
                top: YfSpace.m,
                child: YfPill(
                  switch (what.kind) {
                    'reel' => 'Reel',
                    'link' => what.host.length > 30 ? 'Page' : what.host,
                    final k => '${nameOfKind(k)[0].toUpperCase()}${nameOfKind(k).substring(1)}',
                  },
                  icon: what.kind == 'reel' ? iconOfHost(what.host) : iconOfKind(what.kind),
                  onPicture: true,
                ),
              ),
              PositionedDirectional(
                end: YfSpace.xs,
                top: YfSpace.xs,
                child: YfIconButton(
                  icon: Ph.x,
                  label: 'Close without keeping it',
                  color: p.bg.withValues(alpha: .7),
                  onTap: onClose,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Why extends StatelessWidget {
  const _Why(this.text, {required this.onChanged});
  final TextEditingController text;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.blocks),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          ExcludeSemantics(
            child: Text(
              'Why are you keeping it?',
              style: YfType.caption.copyWith(color: p.inkSoft),
            ),
          ),
          Semantics(
            label: 'Why are you keeping it?',
            child: TextField(
              controller: text,
              minLines: 1,
              maxLines: 5,
              onChanged: (_) => onChanged(),
              textCapitalization: TextCapitalization.sentences,
              style: YfType.body.copyWith(color: p.ink),
              decoration: InputDecoration(
                hintText: 'A few words help you find it',
                hintStyle: YfType.body.copyWith(color: p.inkSoft),
                filled: false,
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
