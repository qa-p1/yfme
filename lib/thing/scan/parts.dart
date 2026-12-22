import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../ui/pictures.dart';

/// The pages as they will be in the PDF, to look at one again or take it out.
class PageStrip extends StatelessWidget {
  const PageStrip({
    super.key,
    required this.pages,
    required this.at,
    required this.onGo,
    required this.onDrop,
  });

  /// The finished picture of each page, or null while it is made.
  final List<String?> pages;
  final int at;
  final ValueChanged<int> onGo;
  final VoidCallback? onDrop;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final source = Pictures.of(context);
    return Row(
      spacing: YfSpace.s,
      children: [
        Expanded(
          child: SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: pages.length,
              separatorBuilder: (_, _) => const SizedBox(width: YfSpace.s),
              itemBuilder: (context, i) {
                final made = pages[i];
                final image = made == null ? null : source.at(made);
                return YfPress(
                  onTap: () => onGo(i),
                  label: 'Page ${i + 1}',
                  selected: i == at,
                  radius: YfRadii.pill,
                  child: Container(
                    width: 58,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: p.raised,
                      borderRadius: BorderRadius.circular(YfRadii.pill),
                    ),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(YfRadii.pill),
                      border: Border.all(
                        color: i == at ? p.accent : p.line,
                        width: i == at ? 4 : 1,
                      ),
                    ),
                    child: image == null
                        ? Icon(Ph.hourglass, size: 18, color: p.inkSoft)
                        : Image(
                            image: ResizeImage.resizeIfNeeded(240, null, image),
                            fit: BoxFit.cover,
                            excludeFromSemantics: true,
                            gaplessPlayback: true,
                          ),
                  ),
                );
              },
            ),
          ),
        ),
        YfIconButton(icon: Ph.trash, label: 'Take page ${at + 1} out', onTap: onDrop),
      ],
    );
  }
}

/// A code that was found on a page. It can be kept beside the scan.
class CodeCard extends StatelessWidget {
  const CodeCard({super.key, required this.code, required this.onKeep});
  final String code;

  /// Null once it is in the chat.
  final VoidCallback? onKeep;

  @override
  Widget build(BuildContext context) {
    final letters = code.characters;
    return YfCard(
      child: YfRow(
        icon: Ph.qrCode,
        title: letters.length > 80 ? '${letters.take(80)}…' : code,
        detail: onKeep == null ? 'In your chat' : 'A code on the page',
        trailing: onKeep == null
            ? Icon(PhBold.check, size: 18, color: context.yf.accentText)
            : YfQuietButton(label: 'Keep', expand: false, onTap: onKeep),
      ),
    );
  }
}

/// Pictures, the camera's own button, and keeping it all.
class ScanButtons extends StatelessWidget {
  const ScanButtons({
    super.key,
    required this.camera,
    required this.looks,
    required this.ready,
    required this.any,
    required this.onPhotos,
    required this.onTake,
    required this.onBack,
    required this.onKeep,
  });

  /// There is a camera at all.
  final bool camera;

  /// It is what is shown, and not a page.
  final bool looks;
  final bool ready;

  /// There are pages.
  final bool any;
  final VoidCallback? onPhotos;
  final VoidCallback onTake;
  final VoidCallback onBack;
  final VoidCallback? onKeep;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final color = ready ? p.accent : p.line;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        YfIconButton(
          icon: Ph.images,
          label: 'From photos',
          size: 56,
          color: p.raised,
          onTap: onPhotos,
        ),
        if (camera)
          YfPress(
            onTap: !ready
                ? null
                : looks
                ? onTake
                : onBack,
            radius: 42,
            label: looks ? 'Take the page' : 'Back to the camera',
            child: Container(
              width: 84,
              height: 84,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: color, width: 4),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: color),
                child: looks ? null : Icon(Ph.camera, size: 30, color: p.onAccent),
              ),
            ),
          ),
        YfIconButton(
          icon: Ph.check,
          label: 'Keep as PDF',
          size: 56,
          filled: any,
          color: any ? null : p.raised,
          onTap: onKeep,
        ),
      ],
    );
  }
}
