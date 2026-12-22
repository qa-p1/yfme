import 'package:flutter_test/flutter_test.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/models.dart';
import 'package:yfme/ui/rule_text.dart';

const names = RuleNames(
  me: Device(id: 'phone', name: 'My phone', kind: DeviceKind.android),
  devices: [
    Device(id: 'pc', name: 'Desk PC', kind: DeviceKind.windows),
    Device(id: 'ipad', name: 'iPad', kind: DeviceKind.ipad),
  ],
  collections: {
    'recipes': {'name': 'Recipes', 'icon': 'cookingPot'},
  },
  steps: {'shout/up': 'Shout it'},
);
const atPc = RuleNames(
  me: Device(id: 'pc', name: 'Desk PC', kind: DeviceKind.windows),
  devices: [Device(id: 'phone', name: 'My phone', kind: DeviceKind.android)],
);
const mb = 1024 * 1024;
const day = Duration.millisecondsPerDay;

void main() {
  test('each “when” reads right', () {
    for (final (w, says) in <(Map<String, Object?>, String)>[
      ({'ext': 'pdf', 'device': 'phone'}, 'A PDF from my phone'),
      ({'shot': true}, 'A screenshot'),
      ({'kind': 'reel', 'fact': 'ingredient'}, 'A cooking reel'),
      ({'kind': 'photo', 'larger': 10 * mb}, 'A photo larger than 10 MB'),
      ({'name': 'invoice'}, 'Anything named invoice'),
      ({'kind': 'any', 'site': 'instagram.com'}, 'Anything from instagram.com'),
      (
        {
          'kind': ['photo', 'video'],
        },
        'A photo or a video',
      ),
      (
        {
          'kind': ['photo', 'video', 'reel'],
        },
        'A photo, a video or a reel',
      ),
      ({'ext': 'mp3'}, 'An MP3 file'),
      ({'ext': 'zip'}, 'A ZIP file'),
      ({'ext': 'xlsx'}, 'An XLSX file'),
      ({'ext': 'numbers'}, 'A .numbers file'),
      ({'kind': 'any', 'collection': 'recipes'}, 'Anything in Recipes'),
      ({'collection': 'x'}, 'Anything in a collection that is gone'),
      ({'device': 'x'}, 'Anything from a device that is gone'),
      ({'kind': 'photo', 'fact': 'ingredient'}, 'A photo with ingredients'),
      for (final f in ruleFacts.entries.where((f) => f.key != 'ingredient'))
        ({'kind': 'file', 'fact': f.key}, 'A file ${f.value}'),
      ({}, 'Nothing yet'),
    ]) {
      expect(ruleWhenText(Rule(when: w), names), says);
    }
  });

  test('each “then” reads right', () {
    for (final (act, says) in <(Map<String, Object?>, String)>[
      (
        {'do': 'folder', 'device': 'pc', 'path': r'C:\Users\me\Documents'},
        'Put it in Documents on Desk PC',
      ),
      ({'do': 'folder', 'path': '/home/me/Papers/'}, 'Put it in Papers here'),
      ({'do': 'collection', 'id': 'recipes'}, 'Put it in Recipes'),
      ({'do': 'tag', 'tag': 'tax'}, 'Tag it “tax”'),
      ({'do': 'pin'}, 'Pin it'),
      ({'do': 'remove', 'ms': 7 * day}, 'Remove it after a week, unless I pin it'),
      ({'do': 'remove', 'ms': 30 * day}, 'Remove it after a month, unless I pin it'),
      ({'do': 'remove', 'ms': 365 * day}, 'Remove it after a year, unless I pin it'),
      ({'do': 'smaller', 'device': 'ipad'}, 'Send a smaller copy to iPad'),
      ({'do': 'smaller'}, 'Send a smaller copy to every device'),
      ({'do': 'print', 'device': 'pc'}, 'Print it on Desk PC'),
      ({'do': 'remind', 'ms': day, 'text': 'pay it'}, 'Remind me after a day, “pay it”'),
      ({'do': 'plugin', 'plugin': 'shout', 'step': 'up'}, 'Shout it'),
      ({'do': 'plugin', 'plugin': 'gone', 'step': 'up'}, 'Run a plugin that is not here'),
      ({'do': 'dance'}, 'Something a newer yfme does'),
    ]) {
      expect(ruleThenText(Rule(then: [act]), names), says);
    }
    final two = Rule(
      then: const [
        {'do': 'tag', 'tag': 'tax'},
        {'do': 'print', 'device': 'pc'},
      ],
    );
    expect(ruleThenText(two, atPc), 'Tag it “tax” and print it');
    expect(ruleThenIcon(two, atPc), Ph.printer);
  });

  test('what went wrong is said in words', () {
    Rule failed(String what, String code) => Rule(
      then: [
        {'do': what, 'path': r'D:\Gone'},
      ],
      problem: {'do': what, 'code': code},
    );
    expect(
      ruleProblem(failed('folder', 'not_found'), names),
      'The folder “Gone” is not there any more',
    );
    expect(ruleProblem(failed('print', 'not_supported'), names), 'It could not be printed');
    expect(ruleProblem(failed('dance', 'unknown'), names), 'The last time it did not work');
    expect(ruleProblem(const Rule(), names), isNull);
  });

  test('how long', () {
    const h = Duration.millisecondsPerHour;
    expect([h, 3 * h, day, 3 * day, 14 * day, 28 * day, 60 * day, 730 * day].map(spanText), [
      'an hour',
      '3 hours',
      'a day',
      '3 days',
      '2 weeks',
      '4 weeks',
      '2 months',
      '2 years',
    ]);
  });
}
