import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/chat/beside.dart';
import 'package:yfme/chat/picked.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/find/tiles.dart';
import 'package:yfme/system/open_file.dart';

import '../support/pump.dart';
import '../support/stand_ins.dart';

void main() {
  const words = 'WIFI:T:WPA;S:Guests;P:open sesame;;';

  testWidgets('the password of a Wi-Fi stands on no tile and not beside the chat', (t) async {
    final core = FakeCore.full()..still();
    final id = await core.drop(const Drop(kind: 'code', title: 'Guests', text: words));
    final wifi = (await core.thing(id))!;
    for (final page in [
      Center(child: SizedBox.square(dimension: 200, child: PictureTile(wifi))),
      _Beside(id),
    ]) {
      await pumpScreen(
        t,
        Scaffold(body: page),
        core: core,
        size: const Size(600, 900),
      );
      expect(find.text('Guests'), findsOneWidget);
      expect(find.textContaining('sesame'), findsNothing);
      expect(find.text('Wi-Fi, with a code to join'), findsOneWidget);
    }
  });

  testWidgets('beside the chat a place shows the way too', (t) async {
    final core = FakeCore.full(on: 'pc')..still();
    await core.run(const Setting('maps', 'google'));
    final opener = FakeOpener();
    await pumpScreen(
      t,
      const Scaffold(body: _Beside('parked')),
      core: core,
      size: const Size(600, 900),
      overrides: [fileOpenerProvider.overrideWithValue(opener)],
    );
    await t.tap(find.text('Show me the way'));
    await settle(t);
    expect(opener.did.last, contains('google.com/maps/dir'));
  });
}

/// The panel with [id] open in it.
class _Beside extends ConsumerStatefulWidget {
  const _Beside(this.id);
  final String id;
  @override
  ConsumerState<_Beside> createState() => _BesideState();
}

class _BesideState extends ConsumerState<_Beside> {
  @override
  void initState() {
    super.initState();
    Future(() => ref.read(besideProvider.notifier).open(widget.id)).ignore();
  }

  @override
  Widget build(BuildContext context) => const BesidePanel();
}
