import 'package:flutter/widgets.dart';
import 'package:yf_kit/yf_kit.dart';

/// The icons a collection can have, by the name the core keeps.
const collectionIcons = <String, IconData>{
  'stack': Ph.stack,
  'cookingPot': Ph.cookingPot,
  'mountains': Ph.mountains,
  'barbell': Ph.barbell,
  'shoppingBag': Ph.shoppingBag,
  'house': Ph.house,
  'briefcase': Ph.briefcase,
  'heart': Ph.heart,
  'star': Ph.star,
  'book': Ph.bookOpen,
  'musicNotes': Ph.musicNotes,
  'airplane': Ph.airplane,
  'car': Ph.car,
  'camera': Ph.camera,
  'gameController': Ph.gameController,
  'paintBrush': Ph.paintBrush,
  'plant': Ph.plant,
  'pawPrint': Ph.pawPrint,
  'baby': Ph.baby,
  'gift': Ph.gift,
  'graduationCap': Ph.graduationCap,
  'code': Ph.code,
  'money': Ph.money,
  'firstAid': Ph.firstAid,
};

/// The icon of a collection. One that this version does not know shows as a stack.
IconData collectionIcon(String name) => collectionIcons[name] ?? Ph.stack;

/// The colour of a collection. Cobalt when it has none this version knows.
YfSwatch collectionSwatch(String name) =>
    YfSwatch.values.where((s) => s.name == name).firstOrNull ?? YfSwatch.cobalt;
