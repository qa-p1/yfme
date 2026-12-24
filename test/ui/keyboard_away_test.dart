import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/ui/keyboard_away.dart';

void main() {
  Widget app(Widget child) => MaterialApp(
    navigatorObservers: [KeyboardAwayOnPages()],
    builder: (_, page) => KeyboardAway(child: page!),
    home: Scaffold(body: child),
  );
  Widget list({Widget? beside, int maxLines = 1}) => ListView(
    children: [
      TextField(key: const Key('a'), maxLines: maxLines),
      const TextField(key: Key('b')),
      ?beside,
      for (var i = 0; i < 40; i++) SizedBox(height: 60, child: Text('row $i')),
    ],
  );
  bool open(WidgetTester t) => t.testTextInput.isVisible;
  Future<void> write(WidgetTester t, [String key = 'a']) async {
    await t.tap(find.byKey(Key(key)));
    await t.pump();
    expect(open(t), isTrue);
  }

  testWidgets('a tap beside the text puts it away', (t) async {
    await t.pumpWidget(app(list()));
    await write(t);
    await t.tap(find.text('row 3'));
    await t.pump();
    expect(open(t), isFalse);
  }, variant: TargetPlatformVariant.mobile());

  testWidgets('scrolling the page puts it away', (t) async {
    await t.pumpWidget(app(list()));
    await write(t);
    await t.drag(find.text('row 5'), const Offset(0, -120));
    await t.pump();
    expect(open(t), isFalse);
  }, variant: TargetPlatformVariant.mobile());

  testWidgets('scrolling inside a long text does not', (t) async {
    await t.pumpWidget(app(list(maxLines: 3)));
    await t.enterText(find.byKey(const Key('a')), List.filled(20, 'line').join('\n'));
    await write(t);
    await t.drag(find.byKey(const Key('a')), const Offset(0, 30));
    await t.pump();
    expect(open(t), isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('another field, and buttons that belong to the text, leave it', (t) async {
    var pressed = 0;
    final belongs = TextFieldTapRegion(
      child: TextButton(onPressed: () => pressed++, child: const Text('bold')),
    );
    await t.pumpWidget(app(list(beside: belongs)));
    await write(t);
    await write(t, 'b');
    await t.tap(find.text('bold'));
    await t.pump();
    expect((pressed, open(t)), (1, true));
  }, variant: TargetPlatformVariant.mobile());

  testWidgets('a button still works, and the keyboard does not come back with the page', (t) async {
    late BuildContext here;
    final go = Builder(
      builder: (context) {
        here = context;
        return TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('the other page'))),
          ),
          child: const Text('go'),
        );
      },
    );
    await t.pumpWidget(app(list(beside: TextFieldTapRegion(child: go))));
    await write(t);
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('the other page'), findsOneWidget);
    expect(open(t), isFalse);
    Navigator.of(here).pop();
    await t.pumpAndSettle();
    expect(open(t), isFalse);
  }, variant: TargetPlatformVariant.mobile());
}
