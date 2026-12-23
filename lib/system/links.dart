import 'dart:convert';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:quick_actions/quick_actions.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import 'computer.dart';
import 'share_in.dart';

/// Where a link into yfme leads.
sealed class WayIn {
  const WayIn();

  /// Reads `yfme:` links and the ones of yfme's website. Null for everything else, so that nothing else opens anything.
  static WayIn? of(Uri link) {
    final own =
        link.isScheme('yfme') ||
        link.isScheme('https') &&
            link.host == 'qa-p1.github.io' &&
            link.pathSegments.firstOrNull == 'yfme';
    if (!own) return null;
    final what = link.fragment;
    if (what.startsWith('p=')) return PairWay('$link', name: _nameIn(what.substring(2)));
    if (what.startsWith('g=')) return GiftWay('$link');
    if (!link.isScheme('yfme')) return null;
    // `yfme://thing/pasta` and `yfme:/thing/pasta` mean the same.
    final parts = [if (link.host.isNotEmpty) link.host, ...link.pathSegments];
    if (!_pages.contains(parts.firstOrNull)) return null;
    final q = {
      for (final k in const ['q', 'tab', 'way', 'text']) k: ?link.queryParameters[k],
    };
    return PageWay(
      Uri(pathSegments: ['', ...parts], queryParameters: q.isEmpty ? null : q).toString(),
    );
  }

  /// A link may open these. None of them does anything by itself.
  static const _pages = {
    'chat',
    'clipboard',
    'collections',
    'days',
    'devices',
    'draw',
    'drop',
    'library',
    'note',
    'remember',
    'scan',
    'search',
    'share',
    'thing',
    'transfers',
    'voice',
  };

  /// What the other device calls itself. Only shown, never trusted.
  static String _nameIn(String data) {
    try {
      final j = object(jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(data)))));
      final n = str(j['n']).replaceAll(RegExp(r'\s+'), ' ').trim();
      return n.length > 40 ? '${n.substring(0, 40)}…' : n;
    } on Object {
      return '';
    }
  }
}

final class PageWay extends WayIn {
  const PageWay(this.address);
  final String address;
}

final class PairWay extends WayIn {
  const PairWay(this.link, {this.name = ''});
  final String link;
  final String name;
}

final class GiftWay extends WayIn {
  const GiftWay(this.link);
  final String link;
}

/// What yfme was started with on a computer: a link, or files and folders that "Send to yfme" hands over.
class Given {
  const Given({this.link, this.paths = const []});

  /// Reads the words behind the program's name. What is neither a link into yfme nor a file that is there is left out.
  factory Given.of(List<String> words) => Given(
    link: words
        .where((w) => w.contains(':'))
        .map(Uri.tryParse)
        .nonNulls
        .where((u) => WayIn.of(u) != null)
        .firstOrNull,
    paths: [
      for (final w in words)
        if (!w.startsWith('--'))
          if (_file(w) case final f?
              when FileSystemEntity.typeSync(f) != FileSystemEntityType.notFound)
            path.absolute(f),
    ],
  );

  /// File managers give a path, or a `file:` address.
  static String? _file(String word) {
    if (!word.startsWith('file:')) return word;
    try {
      return Uri.parse(word).toFilePath();
    } on Object {
      return null;
    }
  }

  final Uri? link;
  final List<String> paths;
}

/// The files that yfme was started with.
final givenProvider = Provider<List<String>>((ref) => const []);

/// Links that the system hands to yfme, the one that started it first; and the actions behind a long press on its icon.
abstract interface class LinksIn {
  Stream<Uri> get links;

  /// The addresses of what was chosen there.
  Stream<String> get actions;
}

final linksInProvider = Provider<LinksIn?>((ref) => null);

class SystemLinks implements LinksIn {
  SystemLinks({this.first});

  /// What came with the command line, on computers.
  final Uri? first;

  @override
  Stream<Uri> get links async* {
    if (first case final f?) yield f;
    // Only a yfme that somebody uses: not one that is being written or tested.
    if (kReleaseMode && Platform.environment['YFME_DIR'] == null) {
      SystemComputer().openLinks().ignore();
    }
    try {
      yield* AppLinks().uriLinkStream.map(handOver);
    } on Object catch (e) {
      Log.error('links', e);
    }
  }

  /// The iPhone's share sheet sends words along when it has no other way. The page Share finds them there and asks as always.
  @visibleForTesting
  static Uri handOver(Uri link) {
    final text = link.isScheme('yfme') && link.host == 'share'
        ? link.queryParameters['text']
        : null;
    if (text == null || text.trim().isEmpty) return link;
    ShareIn.hand(text);
    return Uri(scheme: 'yfme', host: 'share');
  }

  static const _actions = [
    ShortcutItem(type: '/drop', localizedTitle: 'Drop something'),
    ShortcutItem(type: '/search', localizedTitle: 'Search'),
    ShortcutItem(type: '/note', localizedTitle: 'Write a note'),
    ShortcutItem(type: '/clipboard', localizedTitle: 'Clipboard'),
  ];

  @override
  Stream<String> get actions => Stream.multi((c) async {
    if (!const {TargetPlatform.android, TargetPlatform.iOS}.contains(defaultTargetPlatform)) return;
    const quick = QuickActions();
    try {
      await quick.initialize((type) {
        if (_actions.any((a) => a.type == type)) c.add(type);
      });
      await quick.setShortcutItems(_actions);
    } on Object catch (e) {
      Log.error('quick actions', e);
    }
  });
}
