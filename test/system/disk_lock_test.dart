import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/system/disk_lock.dart';

void main() {
  final asked = <List<String>>[];
  setUp(asked.clear);

  /// Answers by the program's name. What is not there throws, as the system does.
  DiskLock on(String system, Map<String, String> says) => DiskLock(
    system: system,
    ask: (program, args) async {
      asked.add([program, ...args]);
      final out = says[program.split('/').last];
      if (out == null) throw ProcessException(program, args);
      return ProcessResult(1, out == 'fails' ? 1 : 0, out, '');
    },
  );

  test('Windows: the lock that the file manager shows', () async {
    for (final (said, is_) in const [
      ('1\r\n', true),
      ('2\r\n', false),
      ('3', null),
      ('5', null),
      ('', null),
      ('fails', null),
    ]) {
      expect(await on('windows', {'powershell.exe': said}).encrypted(r'C:\Users\me'), is_);
    }
    expect(asked.first.last, contains("NameSpace('C:')"));
    expect(await on('windows', {'powershell.exe': '2'}).encrypted(r'\\server\share'), isNull);
    // Nothing of the folder's name reaches PowerShell.
    await on('windows', {'powershell.exe': '2'}).encrypted(r"D:\it's; mine");
    expect(asked.last.last, isNot(contains('mine')));
  });

  test('macOS: FileVault', () async {
    for (final (said, is_) in const [
      ('FileVault is On.', true),
      ('FileVault is Off.', false),
      ('FileVault is Off.\nEncryption in progress: Percent completed = 12', null),
      ('something else', null),
    ]) {
      expect(await on('macos', {'fdesetup': said}).encrypted('/Users/me'), is_);
    }
  });

  group('Linux', () {
    const plain =
        '{"blockdevices":[{"name":"nvme0n1p2","type":"part","children":[{"name":"nvme0n1","type":"disk"}]}]}';
    const luks =
        '{"blockdevices":[{"name":"home","type":"lvm","children":[{"name":"root","type":"crypt","children":'
        '[{"name":"sda2","type":"part"}]}]}]}';

    Future<bool?> look(Map<String, String> says) => on('linux', says).encrypted('/home/me/yfme');

    test('a plain disk, and one that lies on an encrypted one', () async {
      expect(await look({'findmnt': '/dev/nvme0n1p2', 'lsblk': plain}), isFalse);
      expect(await look({'findmnt': '/dev/mapper/home[/@home]', 'lsblk': luks}), isTrue);
      expect(asked.last.last, '/dev/mapper/home');
    });

    test('a folder that is locked by itself', () async {
      expect(
        await look({'lsattr': '----E---- /home/me', 'findmnt': '/dev/sda1', 'lsblk': plain}),
        isTrue,
      );
      expect(
        await look({'lsattr': '----e---- /home/mE', 'findmnt': '/dev/sda1', 'lsblk': plain}),
        isFalse,
      );
    });

    test('what cannot be told is not said', () async {
      expect(await look({}), isNull);
      expect(await look({'findmnt': 'rpool/home', 'lsblk': plain}), isNull);
      expect(await look({'findmnt': '/dev/sda1', 'lsblk': 'fails'}), isNull);
      expect(await look({'findmnt': '/dev/sda1', 'lsblk': 'no json'}), isNull);
      expect(
        await look({
          'findmnt': '/dev/loop0',
          'lsblk': '{"blockdevices":[{"name":"loop0","type":"loop"}]}',
        }),
        isNull,
      );
    });
  });

  test('phones lock themselves', () async {
    expect(await on('android', {}).encrypted('/data'), isNull);
    expect(asked, isEmpty);
  });
}
