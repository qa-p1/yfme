import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/ui/messages.dart';

void main() {
  Future<void> say(WidgetTester t, {bool reader = false}) async {
    await t.pumpWidget(
      MaterialApp(
        theme: yfTheme(YfBrand.yfme.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(accessibleNavigation: reader),
          child: PassingMessages(child: child!),
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showYfToast(context, 'Removed', action: 'Bring back'),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Bring back'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
  }

  testWidgets('a message with a button goes by itself', (t) async {
    await say(t);
    expect(find.text('Removed'), findsNothing);
  });

  testWidgets('with a screen reader it waits', (t) async {
    await say(t, reader: true);
    expect(find.text('Removed'), findsOneWidget);
  });
}
