import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/saver/saver.dart';
import 'package:yfme/system/site_keeper.dart';

/// The sites as on the picture: signed in at Instagram.
class FakeSites implements SiteKeeper {
  final talk = StreamController<void>.broadcast(sync: true);
  final signed = {'instagram'};
  final others = <Site>[];
  UpdateAnswer answer = UpdateAnswer.newest;
  AppFailure? fails;

  /// Whether the page has a sign-in that can be taken.
  bool there = true;
  VoidCallback? done;
  ValueChanged<String>? host;

  @override
  List<Site> get sites => [...signInSites, ...others];
  @override
  bool signedIn(Site s) => signed.contains(s.id);
  @override
  Future<void> signOut(Site s) async {
    if (fails != null) throw fails!;
    signed.remove(s.id);
    talk.add(null);
  }

  @override
  Stream<void> get changes => talk.stream;
  @override
  bool overBrowser = false;
  @override
  String? browser;
  @override
  Future<void> pickBrowser(String? id) async {
    browser = id;
    talk.add(null);
  }

  @override
  Widget page(
    Site s, {
    required ValueChanged<String> onHost,
    required VoidCallback onDone,
    required Key key,
  }) {
    host = onHost;
    done = () {
      signed.add(s.id);
      talk.add(null);
      onDone();
    };
    return Center(key: key, child: Text('the page of ${s.name}'));
  }

  @override
  Future<bool> take(Site s) async {
    if (fails != null) throw fails!;
    if (!there) return false;
    signed.add(s.id);
    others.add(s);
    talk.add(null);
    return true;
  }

  @override
  DateTime? checked = DateTime(2026, 4, 2, 7);
  @override
  Future<UpdateAnswer> check() async => answer;
}
