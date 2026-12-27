/// Something that did not work, in words a person can use. Codes stand in `docs/architecture.md`.
class AppFailure implements Exception {
  const AppFailure(this.code, {this.why = ''});

  /// Why a link was not saved. No connection means the internet then, and not another device.
  const AppFailure.saving(String code) : this(code == 'no_link' ? 'save_waits' : code);

  final String code;

  /// A short word that says more than the code. For the log and for the texts below, never shown as it is.
  final String why;

  /// What to say.
  String get text => _texts[code] ?? _texts['unknown']!;

  /// What the button that helps says, or null if there is nothing to press.
  String? get fix => _fixes[code]?.$1;

  /// Where that button goes.
  String? get fixRoute => _fixes[code]?.$2;

  @override
  bool operator ==(Object other) => other is AppFailure && other.code == code;
  @override
  int get hashCode => code.hashCode;
  @override
  String toString() => 'AppFailure($code)';
}

const _texts = {
  'wrong_code': 'That code is wrong. Check the digits on the other device.',
  'old_code': 'That code is too old. Make a new one on the other device.',
  'not_ours': 'That is not a yfme code.',
  'not_found': 'It is not there any more.',
  'refused': 'That is not allowed here.',
  'gone': 'This device was removed from the chat.',
  'no_link': 'That device cannot be reached now. It goes on by itself when it can.',
  'save_waits': 'There is no connection now. It is saved as soon as there is one.',
  'disk_full': 'The disk is full. It goes on by itself when there is room.',
  'no_disk': 'The disk with the files is not there. Plug it in, and it goes on.',
  'no_copy': 'No connected device has all of it. It comes when one that does wakes up.',
  'changed': 'The original was moved or changed on its computer.',
  'damaged': 'The file is damaged. Get it again from another device.',
  'needs_sign_in': 'The site wants you to sign in first.',
  'cannot_save': 'The site does not let this be saved. The link and your note are kept.',
  'no_permission': 'yfme may not do that yet. Allow it in the system settings.',
  'not_supported': 'This device cannot do that.',
  'no_model': 'This needs a download first. Turn it on in Settings.',
  'wrong_password': 'That password is wrong.',
  'locked': 'It is locked. Unlock it first.',
  'offline': 'There is no internet now.',
  'folder_held': 'Did “Open” do nothing? Hold yfme in LiveContainer, open its settings, turn on “Fix File Picker” and try again.',
  'folder_failed':
      'yfme cannot get into that folder. Pick another one, like a new one under On My iPhone.',
  'unknown': 'That did not work. Try again.',
};

const _fixes = {
  'disk_full': ('Free up space', '/storage'),
  'needs_sign_in': ('Sign in', '/sites'),
  'no_model': ('Open Settings', '/settings'),
  'locked': ('Unlock', '/hidden'),
};

/// The failure behind anything that was thrown.
AppFailure failureOf(Object error) => error is AppFailure ? error : const AppFailure('unknown');
