import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/more/sites.dart';
import 'package:yfme/saver/saver.dart';
import 'package:yfme/system/site_keeper.dart';

import '../support/pump.dart';
import '../support/shots.dart';
import '../support/sites.dart';
import '../support/told.dart';

void main() {
  late FakeSites sites;
  setUp(() => sites = FakeSites());

  Future<void> open(WidgetTester t, {FakeSites? keeper}) => pumpScreen(
    t,
    behind(const SitesPage()),
    overrides: [siteKeeperProvider.overrideWithValue(keeper ?? sites)],
    size: const Size(390, 1500),
  );

  Future<void> tapText(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await settle(t);
    await t.tap(find.text(text).last);
    await settle(t);
  }

  testWidgets('pictures', (t) async {
    final o = [siteKeeperProvider.overrideWithValue(sites)];
    await shoot(t, 'Sites', behind(const SitesPage()), overrides: o, size: const Size(390, 1080));
  });

  testWidgets('small and large', (t) async {
    final names = t.ensureSemantics();
    for (final linux in [false, true]) {
      sites.overBrowser = linux;
      await squeeze(
        t,
        ({required size, required text, required dark}) => pumpScreen(
          t,
          const SitesPage(),
          overrides: [siteKeeperProvider.overrideWithValue(sites)],
          size: size,
          text: text,
          dark: dark,
        ),
      );
      checkButtons(t);
    }
    names.dispose();
  });

  testWidgets('out and in again', (t) async {
    await open(t);
    expect(find.text('Signed in'), findsOneWidget);
    await tapText(t, 'Sign out');
    expect(sites.signed, isEmpty);
    expect(find.text('Signed in'), findsNothing);
    // Instagram, X and Facebook need it. Instagram is the first.
    await t.tap(find.text('Sign in').first);
    await settle(t);
    expect(find.text('Sign in to Instagram'), findsOneWidget);
    expect(find.text('www.instagram.com'), findsOneWidget);
    // Another site under the same page must be seen.
    sites.host!('login.example.org');
    await settle(t);
    expect(find.text('login.example.org'), findsOneWidget);
    sites.done!();
    await settle(t);
    expect(find.text('Signed in'), findsOneWidget);
    expect(find.textContaining('Signed in to Instagram'), findsOneWidget);
  });

  testWidgets('a site that works without it can be signed in to as well', (t) async {
    await open(t);
    await tapText(t, 'TikTok');
    expect(find.text('Sign in to TikTok'), findsOneWidget);
    await t.tap(iconButton('Close'));
    await settle(t);
    expect(find.text('Sites'), findsOneWidget);
    expect(sites.signed, {'instagram'});
  });

  testWidgets('another site', (t) async {
    sites.there = false;
    await open(t);
    await tapText(t, 'Another site');
    await t.enterText(find.byType(TextField), 'not a site');
    await tapText(t, 'Open it');
    expect(find.text('Which site?'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'https://films.example.org/watch/1');
    await tapText(t, 'Open it');
    expect(find.text('Sign in to example.org'), findsOneWidget);
    await tapText(t, 'I am signed in');
    expect(find.text('The site did not sign you in yet'), findsOneWidget);
    sites.there = true;
    await tapText(t, 'I am signed in');
    expect(sites.others.single.name, 'example.org');
    expect(find.text('example.org'), findsOneWidget);
    expect(find.text('Signed in'), findsNWidgets(2));
  });

  testWidgets('the video saver says how new it is', (t) async {
    await open(t);
    expect(find.text('Updated today'), findsOneWidget);
    for (final (a, says) in [
      (UpdateAnswer.newest, 'It is the newest one'),
      (UpdateAnswer.updated, 'It is new now'),
      (UpdateAnswer.offline, 'There is no internet now'),
    ]) {
      sites.answer = a;
      await tapText(t, 'Check');
      expect(find.text(says), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
      await settle(t);
    }
  });

  testWidgets('Linux takes the sign-in of a browser', (t) async {
    sites.overBrowser = true;
    await open(t);
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('Another site'), findsNothing);
    final MapEntry(key: id, value: name) = SignIns.browsers.entries.first;
    await tapText(t, name);
    expect(sites.browser, id);
    expect(find.text('As you are signed in with $name'), findsNWidgets(sites.sites.length));
    await tapText(t, 'None');
    expect(sites.browser, isNull);
  });

  testWidgets('something fails, or the saver does not run', (t) async {
    sites.fails = const AppFailure('no_space');
    await open(t);
    await tapText(t, 'Sign out');
    expect(find.text(const AppFailure('no_space').text), findsOneWidget);
    expect(find.text('Signed in'), findsOneWidget);
    await pumpScreen(t, const SitesPage());
    expect(find.text('The video saver does not run'), findsOneWidget);
  });
}
