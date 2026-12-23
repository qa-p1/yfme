import 'package:flutter_test/flutter_test.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/core/fake_core.dart';

import '../support/pump.dart';

void main() {
  FakeCore noted(String what) =>
      FakeCore.full()..become((s) => s.copyWith(settings: {...s.settings, 'note': what}));

  testWidgets('one copy of everything is said, and gone once it was read', (t) async {
    final core = noted('one_copy');
    await pumpScreen(t, const ChatPage(), core: core);
    expect(find.textContaining('on this device only'), findsOneWidget);
    await t.tap(find.byIcon(Ph.x).first);
    await settle(t);
    expect(find.textContaining('on this device only'), findsNothing);
    expect(core.now.settings['note'], isNull);
  });

  testWidgets('an old backup leads to the page of backups', (t) async {
    await pumpScreen(t, const ChatPage(), core: noted('old_backup'));
    await t.tap(find.textContaining('more than two weeks old'));
    await settle(t);
    expect(find.text('/backup'), findsOneWidget);
  });
}
