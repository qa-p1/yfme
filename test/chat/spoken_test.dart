import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/chat/at.dart';
import 'package:yfme/chat/spoken.dart';
import 'package:yfme/core/core_api.dart';

const _devices = [
  Device(id: 'phone', name: 'Pixel 9', kind: DeviceKind.android),
  Device(id: 'pc', name: 'Desk PC', kind: DeviceKind.windows),
  Device(id: 'ipad', name: 'iPad', kind: DeviceKind.ipad),
];

/// What a sentence means, in one line: `@place home`, `/settings`, `undo`, or the words in quotes.
String _short(String said) => switch (Spoken.of(said, devices: _devices)) {
  SpokenAt(:final call) => '@${EnumName(call.what).name} ${call.rest}'.trim(),
  SpokenPage(:final path) => path,
  SpokenDeed(:final deed, :final rest, :final device) => [
    deed.name,
    if (device != null) device.id,
    if (rest.isNotEmpty) rest,
  ].join(' '),
  SpokenText(:final text) => '"$text"',
};

void _all(Map<String, String> want) {
  for (final MapEntry(key: said, value: means) in want.entries) {
    expect(_short(said), means, reason: said);
  }
}

void main() {
  test(
    'places',
    () => _all({
      'Save my current location as home.': '@place home',
      'save my location as home please': '@place home',
      'Hey yfme, save this location as the office': '@place office',
      'Can you save where I am as Grandma’s house?': '@place Grandma\'s house',
      'Set my current position as work': '@place work',
      'Save this place as gym.': '@place gym',
      'This is home.': '@place home',
      'Save my location': '@place',
      // As it is sometimes heard.
      'Save my current location is home.': '@place home',
      'Save my location home': '@place home',
      'Save home as my current location': '@place home',
      'Drop a pin here': '@place',
      'Remember this place.': '@place',
      'Remember where I parked.': '@car',
      'I parked on level 3': '@car on level 3',
      'I’ve parked here': '@car',
      'Save my parking spot': '@car',
      'Remember where my car is': '@car',
    }),
  );

  test(
    'the way there',
    () => _all({
      'Take me home.': '@way home',
      'Take me to the car': '@way car',
      'Navigate to 12 Grey Street': '@way 12 Grey Street',
      'Directions to the office': '@way office',
      'Give me directions to the airport': '@way airport',
      'How do I get to the station?': '@way station',
      'Go home': '@way home',
      'Where did I park?': '@way car',
      'Where is my car?': '@way car',
    }),
  );

  test(
    'reminders, alarms and timers',
    () => _all({
      'Remind me to call Mum tomorrow at five.': '@remind call Mum tomorrow at five',
      'Set a reminder.': '@remind',
      'Set a reminder for the dentist on Friday at half past nine':
          '@remind the dentist on Friday at half past nine',
      'Set a reminder to call Sam at 6': '@remind call Sam at 6',
      'Create a reminder for tomorrow at 5 to call Mum': '@remind call Mum tomorrow at 5',
      'Set a reminder at 7:30 to take the bins out': '@remind take the bins out at 7:30',
      'Set an alarm for 7 am': '@remind Alarm at 7 am',
      'Wake me up at 6:30': '@remind Wake up at 6:30',
      'Don’t let me forget to water the plants on Sunday': '@remind water the plants on Sunday',
      'Set a timer for ten minutes.': '@timer ten minutes',
      'Set a 10 minute timer for the pasta': '@timer 10 minute for the pasta',
      'Timer 5 minutes': '@timer 5 minutes',
      'Start a timer': '@timer',
    }),
  );

  test(
    'to-dos, shopping and lists',
    () => _all({
      'Add book the train to my to-do list': '@todo book the train',
      'Add call the bank to my to-dos.': '@todo call the bank',
      'New task: fix the bike': '@todo fix the bike',
      'Add milk, eggs and bread to my shopping list.': '@shopping milk, eggs, bread',
      'Put coffee on the grocery list': '@shopping coffee',
      'Buy milk and eggs': '@shopping milk, eggs',
      'We are out of rice': '@shopping rice',
      'Open my shopping list': '@shopping',
      'What’s on my shopping list?': '@shopping',
      'Make a packing list with tent, torch and rope.': '@list Packing: tent, torch, rope',
      'Create a list called Saturday with bread and jam': '@list Saturday: bread, jam',
      'Make a checklist': '@list',
    }),
  );

  test(
    'notes and the like',
    () => _all({
      'Take a note, the wifi in the office is slow.': '@note the wifi in the office is slow',
      'Take a note': '@note',
      'New note about the trip': '@note the trip',
      'Note to self: water the plants': '@note water the plants',
      'Write this down: the code is 45': '@note the code is 45',
      'Remember that Ana likes tea': '@note Ana likes tea',
      'Dear diary, today I swam': '@diary today I swam',
      'Add we went to the lake to my diary': '@diary we went to the lake',
      'I spent twelve pounds fifty on lunch.': '@spent twelve pounds fifty on lunch',
      'I paid £12.50 for lunch': '@spent £12.50 for lunch',
      'Add an expense': '@spent',
      'Remember Ana’s birthday on 3 May': '@birthday Ana 3 May',
      'Sam\'s birthday is on the 4th of June': '@birthday Sam the 4th of June',
      'Add a birthday': '@birthday',
      'Save a secret': '@secret',
      'Save the wifi': '@wifi',
      'Add a loyalty card': '@card',
      'Write a letter to my future self': '@later',
    }),
  );

  test(
    'starting things',
    () => _all({
      'Start a scan.': '@scan',
      'Scan this letter': '@scan',
      'Scan a document': '@scan',
      'Start scanning': '@scan',
      'Scan a QR code.': '@code',
      'Scan the barcode': '@code',
      'Take a photo.': '@camera',
      'Take a picture of this': '@camera',
      'Open the camera': '@camera',
      'Record a video': '@camera',
      'Record a voice note': '@voice',
      'Start recording': '@voice',
      'Record my screen.': '@screen',
      'Start a screen recording': '@screen',
      'Start a drawing': '@drawing',
      'Add a photo from my gallery': '@photos',
      'Add some files': '@files',
      'Add a folder': '@folder',
      'Save a contact': '@contact',
      'Add a song': '@music',
    }),
  );

  test(
    'finding',
    () => _all({
      'Find the train ticket.': '@find train ticket',
      'Search for pasta': '@find pasta',
      'Show me photos from last week': '@find photos from last week',
      'Where did I put my passport?': '@find passport',
      'Look up the recipe with beans': '@find recipe with beans',
    }),
  );

  test(
    'pages',
    () => _all({
      'Open my clipboard.': '/clipboard',
      'Show me my reminders.': '/remember',
      'What do I have to do today?': '/remember',
      'Open settings': '/settings',
      'Settings': '/settings',
      'Go to my devices': '/devices',
      'Show my photos': '/library?tab=photos',
      'Show my receipts': '/collections/receipts',
      'Open the calendar': '/days',
      'Show hidden things': '/hidden',
      'Open the trash': '/history',
      'Open my places': '/collections/places',
      'Show my storage': '/storage',
      'Open the menu': '/menu',
      'Add a device': '/pair',
      'Connect my new laptop': '/pair',
    }),
  );

  test(
    'deeds',
    () => _all({
      'Undo that.': 'undo',
      'Delete the last one': 'undo',
      'Pin that': 'pin',
      'Lock yfme': 'lock',
      'Lock everything': 'lock',
      'Paste': 'paste',
      'Save what I copied': 'paste',
      'Ring my phone': 'ring phone',
      'Find my phone': 'ring phone',
      'Ring the iPad': 'ring ipad',
      'Ring Desk PC': 'ring pc',
      'Ring my tablet': 'ring ipad',
      'Send hello there to Desk PC': 'send pc hello there',
      'Send the address to my phone': 'send phone the address',
      'Stop the screen recording': 'stopScreen',
      'Stop recording': 'stopScreen',
      'Pause all downloads': 'pause',
      'Resume the transfers': 'resume',
      'What can I say?': 'help',
      'Help': 'help',
      'What is 18 percent of 129?': 'sum 18% of 129',
      'What’s 12 times 7': 'sum 12 * 7',
      'Convert 5 miles to km': 'sum 5 miles to km',
      'How much is 20 dollars in euros': 'sum 20 dollars in euros',
      'Never mind': 'nothing',
      'Cancel': 'nothing',
    }),
  );

  test(
    'as somebody says it who is in a hurry',
    () => _all({
      'yo save this place as home real quick': '@place home',
      'I’m at the gym, save it': '@place gym',
      'This is my home, save it.': '@place home',
      'save my location quick': '@place',
      'Parked my car here. Remember it.': '@car',
      'How do I get home?': '@way home',
      'Navigate home': '@way home',
      'Gonna need a reminder to call the bank tomorrow': '@remind call the bank tomorrow',
      'Reminder buy flowers tonight': '@remind buy flowers tonight',
      'Schedule a meeting with Sam tomorrow at noon': '@remind Meeting with Sam tomorrow at noon',
      'Add lunch with Ana on Friday to my calendar': '@remind lunch with Ana on Friday',
      'I have a flight on Monday, remind me': '@remind I have a flight on Monday',
      'We need milk': '@shopping milk',
      'need to buy eggs and butter': '@shopping eggs, butter',
      'Add bananas to the list': '@shopping bananas',
      'Add fix the bike to my list': '@todo fix the bike',
      'To do fix the bike': '@todo fix the bike',
      'I spent twelve fifty on lunch': '@spent 12.50 on lunch',
      'spent forty on groceries': '@spent 40 on groceries',
      'Just paid thirty bucks for gas': '@spent thirty bucks for gas',
      'What is eighteen percent of two hundred?': 'sum 18% of 200',
    }),
  );

  test(
    'how long is not when',
    () => _all({
      'Set a alarm for 2 hours': '@remind Alarm in 2 hours',
      'Set an alarm for two hours from now': '@remind Alarm two hours from now',
      'Alarm in half an hour': '@remind Alarm in half an hour',
      'Set an alarm for an hour and a half': '@remind Alarm in an hour and a half',
      'Set an alarm for 2': '@remind Alarm at 2',
      'Set an alarm for six thirty': '@remind Alarm at 6:30',
      'Set an alarm for tomorrow at 7': '@remind Alarm tomorrow at 7',
      'Set an alarm for friday at 8': '@remind Alarm friday at 8',
      'Wake me up after 2 hours': '@remind Wake up after 2 hours',
      'Set a reminder for 2 hours': '@remind in 2 hours',
      'Set a reminder for 20 minutes to check the oven': '@remind check the oven in 20 minutes',
      'Remind me 2 hours from now to call Mum': '@remind call Mum 2 hours from now',
      'Remind me in five': '@remind in five minutes',
      'Remind me to walk for 2 hours tomorrow': '@remind walk for 2 hours tomorrow',
      'Set a timer for a couple of minutes': '@timer a couple of minutes',
    }),
  );

  test(
    'what only sounds like it',
    () => _all({
      'They have my location.': '@place',
      'Take this as home.': '@place home',
      'Mind me in twenty minutes to take the pizza out.':
          '@remind take the pizza out in twenty minutes',
      'Get a reminder for the dentist on Friday at three.':
          '@remind the dentist on Friday at three',
      'And an alarm for six thirty.': '@remind Alarm at 6:30',
      'The timer for ten minutes.': '@timer ten minutes',
      'Time of five minutes.': '@timer five minutes',
      'Productions to work.': '@way work',
      'I call the plumber to my to-do list.': '@todo call the plumber',
      'Organic QR code.': '@code',
      'Can this.': '@scan',
      'Under that.': 'undo',
      'and a photo from my gallery.': '@photos',
    }),
  );

  test('the other ways to understand it count when the first makes no sense', () {
    String said(String s, List<String> others, {bool screen = true}) =>
        switch (Spoken.of(s, others: others, screen: screen)) {
          SpokenAt(:final call) => EnumName(call.what).name,
          SpokenDeed(:final deed) => deed.name,
          _ => '-',
        };
    expect(said('It’s my colour.', const []), '-');
    expect(said('It’s my colour.', const ['Where’s my car?']), 'way');
    expect(said('Stop recording.', const ['Start recording.']), 'stopScreen');
    expect(said('Stop recording.', const ['Start recording.'], screen: false), 'voice');
    expect(said('Stop the screen recording.', const [], screen: false), 'stopScreen');
  });

  test('anything else is only words, as they were said', () {
    for (final said in [
      'I had a lovely day at the lake.',
      'Hey Mum, how are you?',
      'I spent the day reading.',
      'We need to talk about the house',
      'Ring Mum later',
      'Home is where the heart is.',
      'The scan was fine',
      'Please.',
      'He sent the file to Sam',
      'Call the dentist on Friday.',
      'An open question',
      // Words of commands in sentences that are none.
      'Scan results came back fine',
      'I spent 2 hours cleaning',
      'I paid 20 minutes ago',
      'I spent 3 days in Rome',
      'Sarah had a great birthday',
      'My birthday is on 3 May',
      'My egg timer broke',
      'Alarm went off at 3',
      'Reminder emails are annoying',
      'Task force meeting went well',
      'To do this we need more time',
      'Journal article about whales',
      'Keep a secret from Ana',
      'Take pictures of the old house tomorrow for the insurance',
      'Send files from Bob to Ana',
      'Where are you now?',
      'Look at this',
      'Take notes in class',
      'Go to bed early',
      'Call Mum',
      'Cancel my subscription',
      'Start the car',
      'Stop the car',
      'Open the window',
      'I cannot agree with you there',
      'You cannot refuse to dance',
      'Did you fix the bike?',
      'We need more time',
      'We need to be there at 5',
      'Get well soon',
      'What is one thing you love?',
      'He was in time for the train',
      'And it was done for the best',
      'It cannot last long',
    ]) {
      expect(_short(said), '"$said"', reason: said);
    }
    expect(_short('  '), '""');
  });

  test('without another device nothing can ring', () {
    final got = Spoken.of('Ring my phone');
    expect(got, isA<SpokenDeed>().having((d) => (d.deed, d.device), 'deed', (Deed.ring, null)));
  });

  test('every example that is shown is understood', () {
    for (final (_, say) in spokenExamples) {
      expect(Spoken.of(say, devices: _devices), isNot(isA<SpokenText>()), reason: say);
    }
    expect(spokenHint, contains('Save my current location as home.'));
    expect(spokenHint.length, lessThan(600));
  });

  test('the test of the real model hears with the same hint, and what it says is understood', () {
    const folder = 'rust/core/tests/commands';
    expect(File('$folder/hint.txt').readAsStringSync().trim(), spokenHint);
    final phrases = {for (final p in spokenPhrases) p.replaceAll('…', '').trim()};
    expect(File('$folder/phrases.txt').readAsLinesSync(), phrases);
    for (final said in File('$folder/said.txt').readAsLinesSync()) {
      expect(Spoken.of(said, devices: _devices), isNot(isA<SpokenText>()), reason: said);
    }
  });

  test(
    'what the model makes of it is understood, too',
    () => _all({
      'Set reminder for the dentist on Friday at half past 9.':
          '@remind the dentist on Friday at half past 9',
      'Show me my reminder.': '/remember',
      'I spent 12.50 on lunch.': '@spent 12.50 on lunch',
      'Set a timer for 10 minutes.': '@timer 10 minutes',
      'Take a note, the Wi-Fi in the office is slow.': '@note the Wi-Fi in the office is slow',
      'Scan the QR code.': '@code',
    }),
  );

  test('a command can be written with an @ again', () {
    expect(const SpokenAt(AtCall(At.timer, 'pasta')).written, '@timer pasta');
    expect(const SpokenAt(AtCall(At.scan, '')).written, '');
  });
}
