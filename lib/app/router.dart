import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../chat/box.dart';
import '../chat/chat.dart';
import '../chat/drop.dart';
import '../chat/first.dart';
import '../chat/hold.dart';
import '../chat/menu.dart';
import '../chat/welcome.dart';
import '../core/core_api.dart';
import '../desk/frame.dart';
import '../desk/picker.dart';
import '../desk/popup.dart';
import '../desk/shot.dart';
import '../find/collection.dart';
import '../find/collections.dart';
import '../find/days.dart';
import '../find/library.dart';
import '../find/search.dart';
import '../more/backup.dart';
import '../more/clipboard.dart';
import '../more/device.dart';
import '../more/devices.dart';
import '../more/extras.dart';
import '../more/friend.dart';
import '../more/hidden.dart';
import '../more/history.dart';
import '../more/pair.dart';
import '../more/remember.dart';
import '../more/remind.dart';
import '../more/rules.dart';
import '../more/scan_code.dart';
import '../more/settings.dart';
import '../more/sites.dart';
import '../more/storage.dart';
import '../more/transfers.dart';
import '../thing/draw.dart';
import '../thing/edit.dart';
import '../thing/note.dart';
import '../thing/scan.dart';
import '../thing/share.dart';
import '../thing/thing_page.dart';
import '../thing/voice.dart';
import '../ui/keyboard_away.dart';
import '../ui/kind_chips.dart';
import '../ui/night.dart';

typedef _Make = Widget Function(Map<String, String> path, Map<String, String> query);

/// Pages outside the computer's frame: before there is a chat, over other apps, and in front of the camera.
final _alone = <String, _Make>{
  '/welcome': (_, _) => const WelcomePage(),
  // Dark on a phone, where a camera fills it; the page sees to that itself.
  '/pair': (_, q) => PairPage(tab: q['tab']),
  '/share': (_, _) => const Night(child: SharePage()),
  '/scan': (_, _) => const Night(child: ScanPage()),
  '/code': (_, q) => Night(child: ScanCodePage(only: q['card'] != null)),
  '/popup': (_, _) => const PopupPage(
    things: ChatThings(shelf: Shelf.all, short: true),
    box: ChatBox(paste: false),
  ),
  '/picker': (_, _) => const Night(child: PickerPage()),
  '/shot': (_, _) => const Night(child: ShotPage()),
};

/// Everything else. `:id` is a thing, a device or a collection.
final _framed = <String, _Make>{
  '/first': (_, _) => const FirstPage(),
  '/chat': (_, _) => const ChatPage(),
  '/menu': (_, _) => const MenuPage(),
  '/drop': (_, q) => DropPage(way: q['way']),
  '/hold/:ids': (p, _) => HoldPage(things: p['ids']!.split(',')),
  '/thing/:id': (p, q) => ThingPage(thing: p['id']!, ms: int.tryParse(q['ms'] ?? '')),
  '/edit/:id': (p, q) => Night(
    child: EditPage(thing: p['id']!, tool: q['tool']),
  ),
  '/note': (_, q) => NotePage(list: q['kind'] == 'list'),
  '/draw': (_, _) => const DrawPage(),
  '/voice': (_, _) => const Night(child: VoicePage()),
  '/search': (_, q) => SearchPage(text: q['q']),
  '/library': (_, q) => LibraryPage(tab: q['tab']),
  '/collections': (_, _) => const CollectionsPage(),
  '/collections/:id': (p, _) => CollectionPage(collection: p['id']!),
  '/days': (_, q) => DaysPage(day: DateTime.tryParse(q['day'] ?? '')),
  '/clipboard': (_, _) => const ClipboardPage(),
  '/remember': (_, q) => RememberPage(later: q['later']),
  '/remind': (_, q) => Night(
    child: RemindPage(thing: q['thing'], text: q['text']),
  ),
  '/transfers': (_, _) => const TransfersPage(),
  '/devices': (_, _) => const DevicesPage(),
  '/devices/:id': (p, _) => DevicePage(device: p['id']!),
  '/storage': (_, _) => const StoragePage(),
  '/friend/:id': (p, _) => Night(child: FriendPage(thing: p['id']!)),
  '/rules': (_, _) => const RulesPage(),
  '/hidden': (_, _) => const Night(child: HiddenPage()),
  '/history': (_, q) => HistoryPage(thing: q['thing']),
  '/settings': (_, _) => const SettingsPage(),
  '/sites': (_, _) => const SitesPage(),
  '/backup': (_, q) => BackupPage(tab: q['tab']),
  '/extras': (_, _) => const ExtrasPage(),
};

/// Whether this page stands inside the computer's frame.
bool isFramed(String path) => !_alone.containsKey(path);

/// All paths, for the test that opens every one.
Iterable<String> get allRoutes => [..._alone.keys, ..._framed.keys];

/// What a person without a chat can open: pairing, and bringing a backup back.
const _before = {'/welcome', '/pair', '/backup', '/scan', '/popup', '/picker', '/shot', '/share'};

/// The way to every page. Until yfme is set up it begins at the welcome, then at the chat.
GoRouter makeRouter(CoreApi core, {Listenable? setUp, String? first}) => GoRouter(
  initialLocation: first ?? (core.now.setUp ? '/chat' : '/welcome'),
  refreshListenable: setUp,
  observers: [KeyboardAwayOnPages()],
  redirect: (_, state) {
    final path = state.uri.path;
    if (core.now.setUp) return path == '/' || path == '/welcome' ? '/chat' : null;
    return _before.contains(path) ? null : '/welcome';
  },
  onException: (_, state, router) => router.go('/chat'),
  routes: [
    for (final e in _alone.entries) _route(e.key, e.value),
    ShellRoute(
      observers: [KeyboardAwayOnPages()],
      builder: (_, state, child) => DeskFrame(at: state.uri, child: child),
      routes: [for (final e in _framed.entries) _route(e.key, e.value)],
    ),
  ],
);

GoRoute _route(String path, _Make make) => GoRoute(
  path: path,
  pageBuilder: (context, state) {
    final child = make(state.pathParameters, state.uri.queryParameters);
    // The sidebar changes only the shelf of the library, which keeps what was written there. Any other page begins
    // anew at another address, or it would go on showing the thing or the tab from before.
    final key = path == '/library'
        ? state.pageKey
        : ValueKey('${state.pageKey.value} ${state.uri}');
    // On a computer, and for who wants calm, pages change without sliding.
    return context.yfWide || context.yfCalm
        ? NoTransitionPage(key: key, child: child)
        : MaterialPage(key: key, child: child);
  },
);

/// Tells the router when yfme is set up.
class SetUp extends ChangeNotifier {
  SetUp(CoreApi core) : _was = core.now.setUp {
    _sub = core.states.listen((s) {
      if (s.setUp == _was) return;
      _was = s.setUp;
      notifyListeners();
    });
  }

  bool _was;
  late final StreamSubscription<CoreState> _sub;

  @override
  void dispose() {
    _sub.cancel().ignore();
    super.dispose();
  }
}
