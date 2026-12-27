// What the core and the app say to each other. The JSON names are the Dart names in snake_case; the fixtures in
// `test/fixtures` are read by Dart and Rust, so the two sides cannot drift apart.
import 'package:flutter/foundation.dart';

import 'json.dart';

export 'json.dart';

const _same = Object();

/// What a device is.
enum DeviceKind {
  android('android'),
  iphone('iphone'),
  ipad('ipad'),
  windows('windows'),
  macos('macos'),
  linux('linux');

  const DeviceKind(this.code);
  final String code;
  static DeviceKind of(Object? v) =>
      values.firstWhere((x) => x.code == v, orElse: () => DeviceKind.linux);
}

/// How a device is connected right now.
enum LinkWay {
  none('none'),
  nearby('nearby'),
  direct('direct'),
  relay('relay');

  const LinkWay(this.code);
  final String code;
  static LinkWay of(Object? v) => values.firstWhere((x) => x.code == v, orElse: () => LinkWay.none);
}

/// Where a file on its way stands.
enum TransferState {
  moving('moving'),
  waiting('waiting'),
  paused('paused'),
  failed('failed'),
  done('done');

  const TransferState(this.code);
  final String code;
  static TransferState of(Object? v) =>
      values.firstWhere((x) => x.code == v, orElse: () => TransferState.waiting);
}

/// What a device keeps by itself.
enum KeepMode {
  small('small'),
  recent('recent'),
  all('all');

  const KeepMode(this.code);
  final String code;
  static KeepMode of(Object? v) =>
      values.firstWhere((x) => x.code == v, orElse: () => KeepMode.small);
}

/// What a device keeps, how large a small thing may be, and how much space it may use. 0 is no limit.
@immutable
class Keep extends Json {
  const Keep({
    this.mode = KeepMode.small,
    this.upTo = 5 * 1024 * 1024 * 1024,
    this.limit = 0,
    this.auto = false,
  });
  factory Keep.fromJson(Map<String, Object?> j) => Keep(
    mode: j['mode'] == null ? KeepMode.small : KeepMode.of(j['mode']),
    upTo: j['up_to'] == null ? 5 * 1024 * 1024 * 1024 : whole(j['up_to']),
    limit: whole(j['limit']),
    auto: yes(j['auto']),
  );
  final KeepMode mode;
  final int upTo;
  final int limit;

  /// Nobody chose it: a computer keeps everything by itself, as long as its disk has room.
  final bool auto;
  @override
  Map<String, Object?> toJson() => {
    'mode': mode.code,
    'up_to': upTo,
    'limit': limit,
    if (auto) 'auto': true,
  };
  Keep copyWith({KeepMode? mode, int? upTo, int? limit}) =>
      Keep(mode: mode ?? this.mode, upTo: upTo ?? this.upTo, limit: limit ?? this.limit);
}

/// One of the person's devices.
@immutable
class Device extends Json {
  const Device({
    this.id = '',
    this.name = '',
    this.kind = DeviceKind.linux,
    this.way = LinkWay.none,
    this.home = false,
    this.seen,
    this.keep = const Keep(),
    this.things = 0,
    this.bytes = 0,
    this.waiting = 0,
    this.wants = const {},
    this.clock = 0,
    this.checked,
  });
  factory Device.fromJson(Map<String, Object?> j) => Device(
    id: str(j['id']),
    name: str(j['name']),
    kind: j['kind'] == null ? DeviceKind.linux : DeviceKind.of(j['kind']),
    way: j['way'] == null ? LinkWay.none : LinkWay.of(j['way']),
    home: yes(j['home']),
    seen: momentOr(j['seen']),
    keep: j['keep'] == null ? const Keep() : Keep.fromJson(object(j['keep'])),
    things: whole(j['things']),
    bytes: whole(j['bytes']),
    waiting: whole(j['waiting']),
    wants: mapOf(j['wants'], (x) => x),
    clock: whole(j['clock']),
    checked: momentOr(j['checked']),
  );
  final String id;
  final String name;
  final DeviceKind kind;
  final LinkWay way;
  final bool home;
  final DateTime? seen;
  final Keep keep;
  final int things;
  final int bytes;
  final int waiting;
  final Map<String, Object?> wants;
  final int clock;

  /// When it last read all its files again and found them right.
  final DateTime? checked;
  bool get connected => way != LinkWay.none;
  bool get phone => kind == DeviceKind.android || kind == DeviceKind.iphone;
  bool get computer => !phone && kind != DeviceKind.ipad;

  /// Whether it takes copies, codes and so on. Yes until the person says no.
  bool takes(String what) => wants[what] != false;
  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.code,
    'way': way.code,
    if (home) 'home': home,
    if (seen != null) 'seen': seen?.millisecondsSinceEpoch,
    'keep': keep.toJson(),
    'things': things,
    'bytes': bytes,
    'waiting': waiting,
    'wants': wants,
    'clock': clock,
    if (checked != null) 'checked': checked?.millisecondsSinceEpoch,
  };
  Device copyWith({
    String? id,
    String? name,
    DeviceKind? kind,
    LinkWay? way,
    bool? home,
    Object? seen = _same,
    Keep? keep,
    int? things,
    int? bytes,
    int? waiting,
    Map<String, Object?>? wants,
    int? clock,
    Object? checked = _same,
  }) => Device(
    id: id ?? this.id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    way: way ?? this.way,
    home: home ?? this.home,
    seen: identical(seen, _same) ? this.seen : seen as DateTime?,
    keep: keep ?? this.keep,
    things: things ?? this.things,
    bytes: bytes ?? this.bytes,
    waiting: waiting ?? this.waiting,
    wants: wants ?? this.wants,
    clock: clock ?? this.clock,
    checked: identical(checked, _same) ? this.checked : checked as DateTime?,
  );
}

/// A device on this network whose pairing page is open.
@immutable
class Nearby extends Json {
  const Nearby({this.id = '', this.name = '', this.kind = DeviceKind.linux});
  factory Nearby.fromJson(Map<String, Object?> j) => Nearby(
    id: str(j['id']),
    name: str(j['name']),
    kind: j['kind'] == null ? DeviceKind.linux : DeviceKind.of(j['kind']),
  );
  final String id;
  final String name;
  final DeviceKind kind;
  @override
  Map<String, Object?> toJson() => {'id': id, 'name': name, 'kind': kind.code};
  Nearby copyWith({String? id, String? name, DeviceKind? kind}) =>
      Nearby(id: id ?? this.id, name: name ?? this.name, kind: kind ?? this.kind);
}

/// The code this device shows.
@immutable
class PairOffer extends Json {
  const PairOffer({this.code = '', this.link = '', required this.until});
  factory PairOffer.fromJson(Map<String, Object?> j) =>
      PairOffer(code: str(j['code']), link: str(j['link']), until: moment(j['until']));
  final String code;
  final String link;
  final DateTime until;
  @override
  Map<String, Object?> toJson() => {
    'code': code,
    'link': link,
    'until': until.millisecondsSinceEpoch,
  };
  PairOffer copyWith({String? code, String? link, DateTime? until}) =>
      PairOffer(code: code ?? this.code, link: link ?? this.link, until: until ?? this.until);
}

/// A file or a folder on its way.
@immutable
class Transfer extends Json {
  const Transfer({
    this.id = '',
    this.thing = '',
    this.title = '',
    this.to,
    this.from,
    this.done = 0,
    this.size = 0,
    this.speed = 0,
    this.way = LinkWay.none,
    this.state = TransferState.waiting,
    this.why,
    this.files = 0,
  });
  factory Transfer.fromJson(Map<String, Object?> j) => Transfer(
    id: str(j['id']),
    thing: str(j['thing']),
    title: str(j['title']),
    to: j['to'] as String?,
    from: j['from'] as String?,
    done: whole(j['done']),
    size: whole(j['size']),
    speed: whole(j['speed']),
    way: j['way'] == null ? LinkWay.none : LinkWay.of(j['way']),
    state: j['state'] == null ? TransferState.waiting : TransferState.of(j['state']),
    why: j['problem'] as String?,
    files: whole(j['files']),
  );
  final String id;
  final String thing;

  /// A link that is being saved, and not a file between devices.
  bool get saves => id.startsWith('save/');
  final String title;
  final String? to;
  final String? from;
  final int done;
  final int size;
  final int speed;
  final LinkWay way;
  final TransferState state;
  final String? why;
  final int files;
  double get part => size == 0 ? 0 : (done / size).clamp(0, 1).toDouble();
  Duration? get left => speed <= 0 ? null : Duration(seconds: (size - done) ~/ speed);
  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'thing': thing,
    'title': title,
    if (to != null) 'to': to,
    if (from != null) 'from': from,
    'done': done,
    'size': size,
    'speed': speed,
    'way': way.code,
    'state': state.code,
    if (why != null) 'problem': why,
    'files': files,
  };
  Transfer copyWith({
    String? id,
    String? thing,
    String? title,
    Object? to = _same,
    Object? from = _same,
    int? done,
    int? size,
    int? speed,
    LinkWay? way,
    TransferState? state,
    Object? why = _same,
    int? files,
  }) => Transfer(
    id: id ?? this.id,
    thing: thing ?? this.thing,
    title: title ?? this.title,
    to: identical(to, _same) ? this.to : to as String?,
    from: identical(from, _same) ? this.from : from as String?,
    done: done ?? this.done,
    size: size ?? this.size,
    speed: speed ?? this.speed,
    way: way ?? this.way,
    state: state ?? this.state,
    why: identical(why, _same) ? this.why : why as String?,
    files: files ?? this.files,
  );
}

/// How many things there are.
@immutable
class Counts extends Json {
  const Counts({
    this.things = 0,
    this.kinds = const {},
    this.collections = 0,
    this.reminders = 0,
    this.removed = 0,
    this.hidden = 0,
    this.versions = 0,
  });
  factory Counts.fromJson(Map<String, Object?> j) => Counts(
    things: whole(j['things']),
    kinds: mapOf(j['kinds'], (x) => whole(x)),
    collections: whole(j['collections']),
    reminders: whole(j['reminders']),
    removed: whole(j['removed']),
    hidden: whole(j['hidden']),
    versions: whole(j['versions']),
  );
  final int things;
  final Map<String, int> kinds;
  final int collections;
  final int reminders;
  final int removed;
  final int hidden;
  final int versions;
  int of(String kind) => kinds[kind] ?? 0;
  @override
  Map<String, Object?> toJson() => {
    'things': things,
    'kinds': kinds,
    'collections': collections,
    'reminders': reminders,
    'removed': removed,
    'hidden': hidden,
    'versions': versions,
  };
  Counts copyWith({
    int? things,
    Map<String, int>? kinds,
    int? collections,
    int? reminders,
    int? removed,
    int? hidden,
    int? versions,
  }) => Counts(
    things: things ?? this.things,
    kinds: kinds ?? this.kinds,
    collections: collections ?? this.collections,
    reminders: reminders ?? this.reminders,
    removed: removed ?? this.removed,
    hidden: hidden ?? this.hidden,
    versions: versions ?? this.versions,
  );
}

/// The newest copy, on any device.
@immutable
class ClipNow extends Json {
  const ClipNow({
    this.thing = '',
    this.at,
    this.by = '',
    this.clip = '',
    this.text = '',
    this.colour,
    this.problem,
    this.order = 0,
  });
  factory ClipNow.fromJson(Map<String, Object?> j) => ClipNow(
    thing: str(j['thing']),
    at: momentOr(j['at']),
    by: str(j['by']),
    clip: str(j['clip']),
    text: str(j['text']),
    colour: j['colour'] as String?,
    problem: j['problem'] as String?,
    order: whole(j['order']),
  );
  final String thing;
  final DateTime? at;
  final String by;
  final String clip;
  final String text;
  final String? colour;
  final String? problem;
  final int order;
  @override
  Map<String, Object?> toJson() => {
    'thing': thing,
    if (at != null) 'at': at?.millisecondsSinceEpoch,
    'by': by,
    'clip': clip,
    'text': text,
    if (colour != null) 'colour': colour,
    if (problem != null) 'problem': problem,
    'order': order,
  };
  ClipNow copyWith({
    String? thing,
    Object? at = _same,
    String? by,
    String? clip,
    String? text,
    Object? colour = _same,
    Object? problem = _same,
    int? order,
  }) => ClipNow(
    thing: thing ?? this.thing,
    at: identical(at, _same) ? this.at : at as DateTime?,
    by: by ?? this.by,
    clip: clip ?? this.clip,
    text: text ?? this.text,
    colour: identical(colour, _same) ? this.colour : colour as String?,
    problem: identical(problem, _same) ? this.problem : problem as String?,
    order: order ?? this.order,
  );
}

/// A feature that needs a model: is it on, how large, how much of it is here.
@immutable
class JobState extends Json {
  const JobState({
    this.on = false,
    this.size = 0,
    this.here = 0,
    this.works = false,
    this.getting = false,
    this.busy = false,
    this.problem,
  });
  factory JobState.fromJson(Map<String, Object?> j) => JobState(
    on: yes(j['on']),
    size: whole(j['size']),
    here: whole(j['here']),
    works: yes(j['works']),
    getting: yes(j['getting']),
    busy: yes(j['busy']),
    problem: j['problem'] as String?,
  );
  final bool on;
  final int size;
  final int here;

  /// It can be used already, while something better for it is not here yet.
  final bool works;
  final bool getting;
  final bool busy;
  final String? problem;
  bool get ready => size == 0 || here >= size;
  bool get usable => ready || works;
  double get part => size == 0 ? 1 : (here / size).clamp(0, 1).toDouble();
  @override
  Map<String, Object?> toJson() => {
    'on': on,
    'size': size,
    'here': here,
    if (works) 'works': true,
    'getting': getting,
    'busy': busy,
    if (problem != null) 'problem': problem,
  };
  JobState copyWith({
    bool? on,
    int? size,
    int? here,
    bool? works,
    bool? getting,
    bool? busy,
    Object? problem = _same,
  }) => JobState(
    on: on ?? this.on,
    size: size ?? this.size,
    here: here ?? this.here,
    works: works ?? this.works,
    getting: getting ?? this.getting,
    busy: busy ?? this.busy,
    problem: identical(problem, _same) ? this.problem : problem as String?,
  );
}

/// What is being given to a friend.
@immutable
class GiftNow extends Json {
  const GiftNow({
    this.thing = '',
    this.far = false,
    this.url = '',
    this.sent = 0,
    this.size = 0,
    this.done = 0,
    this.seen = 0,
    this.until,
  });
  factory GiftNow.fromJson(Map<String, Object?> j) => GiftNow(
    thing: str(j['thing']),
    far: yes(j['far']),
    url: str(j['url']),
    sent: whole(j['sent']),
    size: whole(j['size']),
    done: whole(j['done']),
    seen: whole(j['seen']),
    until: momentOr(j['until']),
  );
  final String thing;
  final bool far;
  final String url;
  final int sent;
  final int size;
  final int done;
  final int seen;
  final DateTime? until;
  @override
  Map<String, Object?> toJson() => {
    'thing': thing,
    'far': far,
    'url': url,
    'sent': sent,
    'size': size,
    'done': done,
    'seen': seen,
    if (until != null) 'until': until?.millisecondsSinceEpoch,
  };
  GiftNow copyWith({
    String? thing,
    bool? far,
    String? url,
    int? sent,
    int? size,
    int? done,
    int? seen,
    Object? until = _same,
  }) => GiftNow(
    thing: thing ?? this.thing,
    far: far ?? this.far,
    url: url ?? this.url,
    sent: sent ?? this.sent,
    size: size ?? this.size,
    done: done ?? this.done,
    seen: seen ?? this.seen,
    until: identical(until, _same) ? this.until : until as DateTime?,
  );
}

/// The lock before hidden things.
@immutable
class LockState extends Json {
  const LockState({this.pin = false, this.open = true, this.wait = 0});
  factory LockState.fromJson(Map<String, Object?> j) => LockState(
    pin: yes(j['pin']),
    open: j['open'] == null ? true : yes(j['open']),
    wait: whole(j['wait']),
  );
  final bool pin;
  final bool open;
  final int wait;
  @override
  Map<String, Object?> toJson() => {'pin': pin, 'open': open, 'wait': wait};
  LockState copyWith({bool? pin, bool? open, int? wait}) =>
      LockState(pin: pin ?? this.pin, open: open ?? this.open, wait: wait ?? this.wait);
}

/// How far something long is.
@immutable
class Steps extends Json {
  const Steps({this.done = 0, this.of = 0});
  factory Steps.fromJson(Map<String, Object?> j) =>
      Steps(done: whole(j['done']), of: whole(j['of']));
  final int done;
  final int of;
  double get part => of == 0 ? 0 : (done / of).clamp(0, 1).toDouble();
  @override
  Map<String, Object?> toJson() => {'done': done, 'of': of};
  Steps copyWith({int? done, int? of}) => Steps(done: done ?? this.done, of: of ?? this.of);
}

/// Everything that changes by itself.
@immutable
class CoreState extends Json {
  const CoreState({
    this.me = const Device(),
    this.devices = const [],
    this.nearby = const [],
    this.offer,
    this.transfers = const [],
    this.paused = false,
    this.counts = const Counts(),
    this.taking = const {},
    this.clip,
    this.jobs = const {},
    this.settings = const {},
    this.lock = const LockState(),
    this.gift,
    this.backup,
    this.problem,
  });
  factory CoreState.fromJson(Map<String, Object?> j) => CoreState(
    me: j['me'] == null ? const Device() : Device.fromJson(object(j['me'])),
    devices: listOf(j['devices'], (x) => Device.fromJson(object(x))),
    nearby: listOf(j['nearby'], (x) => Nearby.fromJson(object(x))),
    offer: j['offer'] == null ? null : PairOffer.fromJson(object(j['offer'])),
    transfers: listOf(j['transfers'], (x) => Transfer.fromJson(object(x))),
    paused: yes(j['paused']),
    counts: j['counts'] == null ? const Counts() : Counts.fromJson(object(j['counts'])),
    taking: mapOf(j['taking'], (x) => listOf(x, (x) => whole(x))),
    clip: j['clip'] == null ? null : ClipNow.fromJson(object(j['clip'])),
    jobs: mapOf(j['jobs'], (x) => JobState.fromJson(object(x))),
    settings: object(j['settings']),
    lock: j['lock'] == null ? const LockState() : LockState.fromJson(object(j['lock'])),
    gift: j['gift'] == null ? null : GiftNow.fromJson(object(j['gift'])),
    backup: j['backup'] == null ? null : Steps.fromJson(object(j['backup'])),
    problem: j['problem'] as String?,
  );
  final Device me;
  final List<Device> devices;
  final List<Nearby> nearby;
  final PairOffer? offer;
  final List<Transfer> transfers;
  final bool paused;
  final Counts counts;
  final Map<String, List<int>> taking;
  final ClipNow? clip;
  final Map<String, JobState> jobs;
  final Map<String, Object?> settings;
  final LockState lock;
  final GiftNow? gift;
  final Steps? backup;
  final String? problem;
  bool get setUp => counts.things > 0 || devices.isNotEmpty || settings['set_up'] == true;
  Iterable<Device> get all => [me, ...devices];
  Device? device(String? id) => all.where((d) => d.id == id).firstOrNull;
  String nameOf(String? id) => id == me.id ? me.name : device(id)?.name ?? '';
  bool get moving => transfers.any((t) => t.state == TransferState.moving);
  bool on(String setting) => settings[setting] == true;
  JobState job(String name) => jobs[name] ?? const JobState();
  @override
  Map<String, Object?> toJson() => {
    'me': me.toJson(),
    'devices': [for (final x in devices) x.toJson()],
    'nearby': [for (final x in nearby) x.toJson()],
    if (offer != null) 'offer': offer?.toJson(),
    'transfers': [for (final x in transfers) x.toJson()],
    'paused': paused,
    'counts': counts.toJson(),
    'taking': {for (final x in taking.entries) x.key: x.value},
    if (clip != null) 'clip': clip?.toJson(),
    'jobs': {for (final x in jobs.entries) x.key: x.value.toJson()},
    'settings': settings,
    'lock': lock.toJson(),
    if (gift != null) 'gift': gift?.toJson(),
    if (backup != null) 'backup': backup?.toJson(),
    if (problem != null) 'problem': problem,
  };
  CoreState copyWith({
    Device? me,
    List<Device>? devices,
    List<Nearby>? nearby,
    Object? offer = _same,
    List<Transfer>? transfers,
    bool? paused,
    Counts? counts,
    Map<String, List<int>>? taking,
    Object? clip = _same,
    Map<String, JobState>? jobs,
    Map<String, Object?>? settings,
    LockState? lock,
    Object? gift = _same,
    Object? backup = _same,
    Object? problem = _same,
  }) => CoreState(
    me: me ?? this.me,
    devices: devices ?? this.devices,
    nearby: nearby ?? this.nearby,
    offer: identical(offer, _same) ? this.offer : offer as PairOffer?,
    transfers: transfers ?? this.transfers,
    paused: paused ?? this.paused,
    counts: counts ?? this.counts,
    taking: taking ?? this.taking,
    clip: identical(clip, _same) ? this.clip : clip as ClipNow?,
    jobs: jobs ?? this.jobs,
    settings: settings ?? this.settings,
    lock: lock ?? this.lock,
    gift: identical(gift, _same) ? this.gift : gift as GiftNow?,
    backup: identical(backup, _same) ? this.backup : backup as Steps?,
    problem: identical(problem, _same) ? this.problem : problem as String?,
  );
}

/// A place on the map, with a circle around it.
@immutable
class Place extends Json {
  const Place({
    this.lat = 0,
    this.lon = 0,
    this.metres = 150,
    this.name = '',
    this.leaving = false,
  });
  factory Place.fromJson(Map<String, Object?> j) => Place(
    lat: real(j['lat']),
    lon: real(j['lon']),
    metres: j['metres'] == null ? 150 : whole(j['metres']),
    name: str(j['name']),
    leaving: yes(j['leaving']),
  );
  final double lat;
  final double lon;
  final int metres;
  final String name;
  final bool leaving;
  @override
  Map<String, Object?> toJson() => {
    'lat': lat,
    'lon': lon,
    'metres': metres,
    'name': name,
    if (leaving) 'leaving': leaving,
  };
  Place copyWith({double? lat, double? lon, int? metres, String? name, bool? leaving}) => Place(
    lat: lat ?? this.lat,
    lon: lon ?? this.lon,
    metres: metres ?? this.metres,
    name: name ?? this.name,
    leaving: leaving ?? this.leaving,
  );
}

/// When to say something: at a time, at a place, or when somebody sits down at a device.
@immutable
class Remind extends Json {
  const Remind({this.at, this.every, this.place, this.on, this.text = ''});
  factory Remind.fromJson(Map<String, Object?> j) => Remind(
    at: momentOr(j['at']),
    every: j['every'] as String?,
    place: j['place'] == null ? null : Place.fromJson(object(j['place'])),
    on: j['on'] as String?,
    text: str(j['text']),
  );
  final DateTime? at;
  final String? every;
  final Place? place;
  final String? on;
  final String text;
  @override
  Map<String, Object?> toJson() => {
    if (at != null) 'at': at?.millisecondsSinceEpoch,
    if (every != null) 'every': every,
    if (place != null) 'place': place?.toJson(),
    if (on != null) 'on': on,
    'text': text,
  };
  Remind copyWith({
    Object? at = _same,
    Object? every = _same,
    Object? place = _same,
    Object? on = _same,
    String? text,
  }) => Remind(
    at: identical(at, _same) ? this.at : at as DateTime?,
    every: identical(every, _same) ? this.every : every as String?,
    place: identical(place, _same) ? this.place : place as Place?,
    on: identical(on, _same) ? this.on : on as String?,
    text: text ?? this.text,
  );
}

/// A file about to be dropped. `uri` is Android's `content://` address. `take` moves it instead of copying it.
@immutable
class DropFile extends Json {
  const DropFile({
    this.path,
    this.uri,
    this.name,
    this.folder = false,
    this.take = false,
    this.role,
  });
  factory DropFile.fromJson(Map<String, Object?> j) => DropFile(
    path: j['path'] as String?,
    uri: j['uri'] as String?,
    name: j['name'] as String?,
    folder: yes(j['folder']),
    take: yes(j['take']),
    role: j['role'] as String?,
  );
  final String? path;
  final String? uri;
  final String? name;
  final bool folder;
  final bool take;
  final String? role;
  @override
  Map<String, Object?> toJson() => {
    if (path != null) 'path': path,
    if (uri != null) 'uri': uri,
    if (name != null) 'name': name,
    if (folder) 'folder': folder,
    if (take) 'take': take,
    if (role != null) 'role': role,
  };
  DropFile copyWith({
    Object? path = _same,
    Object? uri = _same,
    Object? name = _same,
    bool? folder,
    bool? take,
    Object? role = _same,
  }) => DropFile(
    path: identical(path, _same) ? this.path : path as String?,
    uri: identical(uri, _same) ? this.uri : uri as String?,
    name: identical(name, _same) ? this.name : name as String?,
    folder: folder ?? this.folder,
    take: take ?? this.take,
    role: identical(role, _same) ? this.role : role as String?,
  );
}

/// Something about to be put in the chat.
@immutable
class Drop extends Json {
  const Drop({
    this.kind = '',
    this.text,
    this.title,
    this.note,
    this.to,
    this.files = const [],
    this.collections = const [],
    this.remind,
    this.hidden = false,
    this.until,
    this.at,
    this.more = const {},
  });
  factory Drop.fromJson(Map<String, Object?> j) => Drop(
    kind: str(j['kind']),
    text: j['text'] as String?,
    title: j['title'] as String?,
    note: j['note'] as String?,
    to: j['to'] as String?,
    files: listOf(j['files'], (x) => DropFile.fromJson(object(x))),
    collections: listOf(j['collections'], (x) => str(x)),
    remind: j['remind'] == null ? null : Remind.fromJson(object(j['remind'])),
    hidden: yes(j['hidden']),
    until: spanOr(j['until']),
    at: momentOr(j['at']),
    more: object(j['more']),
  );
  final String kind;
  final String? text;
  final String? title;
  final String? note;
  final String? to;
  final List<DropFile> files;
  final List<String> collections;
  final Remind? remind;
  final bool hidden;
  final Duration? until;
  final DateTime? at;
  final Map<String, Object?> more;
  bool get isEmpty => files.isEmpty && (text ?? '').trim().isEmpty && more.isEmpty && title == null;
  @override
  Map<String, Object?> toJson() => {
    'kind': kind,
    if (text != null) 'text': text,
    if (title != null) 'title': title,
    if (note != null) 'note': note,
    if (to != null) 'to': to,
    if (files.isNotEmpty) 'files': [for (final x in files) x.toJson()],
    if (collections.isNotEmpty) 'collections': collections,
    if (remind != null) 'remind': remind?.toJson(),
    if (hidden) 'hidden': hidden,
    if (until != null) 'until': until?.inMilliseconds,
    if (at != null) 'at': at?.millisecondsSinceEpoch,
    if (more.isNotEmpty) 'more': more,
  };
  Drop copyWith({
    String? kind,
    Object? text = _same,
    Object? title = _same,
    Object? note = _same,
    Object? to = _same,
    List<DropFile>? files,
    List<String>? collections,
    Object? remind = _same,
    bool? hidden,
    Object? until = _same,
    Object? at = _same,
    Map<String, Object?>? more,
  }) => Drop(
    kind: kind ?? this.kind,
    text: identical(text, _same) ? this.text : text as String?,
    title: identical(title, _same) ? this.title : title as String?,
    note: identical(note, _same) ? this.note : note as String?,
    to: identical(to, _same) ? this.to : to as String?,
    files: files ?? this.files,
    collections: collections ?? this.collections,
    remind: identical(remind, _same) ? this.remind : remind as Remind?,
    hidden: hidden ?? this.hidden,
    until: identical(until, _same) ? this.until : until as Duration?,
    at: identical(at, _same) ? this.at : at as DateTime?,
    more: more ?? this.more,
  );
}

/// When this arrives, do that.
@immutable
class Rule extends Json {
  const Rule({
    this.id = '',
    this.when = const {},
    this.then = const [],
    this.on = false,
    this.ran = 0,
    this.problem,
  });
  factory Rule.fromJson(Map<String, Object?> j) => Rule(
    id: str(j['id']),
    when: object(j['when']),
    then: listOf(j['then'], (x) => object(x)),
    on: yes(j['on']),
    ran: whole(j['ran']),
    problem: j['problem'] == null ? null : object(j['problem']),
  );
  final String id;
  final Map<String, Object?> when;
  final List<Map<String, Object?>> then;
  final bool on;
  final int ran;
  final Map<String, Object?>? problem;
  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'when': when,
    'then': then,
    'on': on,
    if (ran != 0) 'ran': ran,
    if (problem != null) 'problem': problem,
  };
  Rule copyWith({
    String? id,
    Map<String, Object?>? when,
    List<Map<String, Object?>>? then,
    bool? on,
    int? ran,
    Object? problem = _same,
  }) => Rule(
    id: id ?? this.id,
    when: when ?? this.when,
    then: then ?? this.then,
    on: on ?? this.on,
    ran: ran ?? this.ran,
    problem: identical(problem, _same) ? this.problem : problem as Map<String, Object?>?,
  );
}

/// One file of a thing. `role` is `main`, `thumb`, `sound`, `page` or `part`.
@immutable
class FileRef extends Json {
  const FileRef({
    this.role = '',
    this.name = '',
    this.root = '',
    this.size = 0,
    this.mime = '',
    this.w,
    this.h,
    this.ms,
    this.tree = false,
    this.count,
    this.all,
    this.sealed = false,
  });
  factory FileRef.fromJson(Map<String, Object?> j) => FileRef(
    role: str(j['role']),
    name: str(j['name']),
    root: str(j['root']),
    size: whole(j['size']),
    mime: str(j['mime']),
    w: wholeOr(j['w']),
    h: wholeOr(j['h']),
    ms: wholeOr(j['ms']),
    tree: yes(j['tree']),
    count: wholeOr(j['count']),
    all: wholeOr(j['all']),
    sealed: yes(j['sealed']),
  );
  final String role;
  final String name;
  final String root;
  final int size;
  final String mime;
  final int? w;
  final int? h;
  final int? ms;
  final bool tree;
  final int? count;
  final int? all;
  final bool sealed;

  /// The size of all of it, for a folder too.
  int get total => all ?? size;
  double? get shape => w == null || h == null || h == 0 ? null : w! / h!;
  String get ext {
    final dot = name.lastIndexOf('.');
    return dot <= 0 || name.length - dot > 9 ? '' : name.substring(dot + 1).toLowerCase();
  }

  @override
  Map<String, Object?> toJson() => {
    'role': role,
    'name': name,
    'root': root,
    'size': size,
    if (mime.isNotEmpty) 'mime': mime,
    if (w != null) 'w': w,
    if (h != null) 'h': h,
    if (ms != null) 'ms': ms,
    if (tree) 'tree': tree,
    if (count != null) 'count': count,
    if (all != null) 'all': all,
    if (sealed) 'sealed': sealed,
  };
  FileRef copyWith({
    String? role,
    String? name,
    String? root,
    int? size,
    String? mime,
    Object? w = _same,
    Object? h = _same,
    Object? ms = _same,
    bool? tree,
    Object? count = _same,
    Object? all = _same,
    bool? sealed,
  }) => FileRef(
    role: role ?? this.role,
    name: name ?? this.name,
    root: root ?? this.root,
    size: size ?? this.size,
    mime: mime ?? this.mime,
    w: identical(w, _same) ? this.w : w as int?,
    h: identical(h, _same) ? this.h : h as int?,
    ms: identical(ms, _same) ? this.ms : ms as int?,
    tree: tree ?? this.tree,
    count: identical(count, _same) ? this.count : count as int?,
    all: identical(all, _same) ? this.all : all as int?,
    sealed: sealed ?? this.sealed,
  );
}

/// Something found in words: a total, a date, an ingredient.
@immutable
class Fact extends Json {
  const Fact({this.f = '', this.v = '', this.ms});
  factory Fact.fromJson(Map<String, Object?> j) =>
      Fact(f: str(j['f']), v: str(j['v']), ms: wholeOr(j['ms']));
  final String f;
  final String v;
  final int? ms;
  @override
  Map<String, Object?> toJson() => {'f': f, 'v': v, if (ms != null) 'ms': ms};
  Fact copyWith({String? f, String? v, Object? ms = _same}) =>
      Fact(f: f ?? this.f, v: v ?? this.v, ms: identical(ms, _same) ? this.ms : ms as int?);
}

/// Words said at a time.
@immutable
class Said extends Json {
  const Said({this.ms = 0, this.text = ''});
  factory Said.fromJson(Map<String, Object?> j) => Said(ms: whole(j['ms']), text: str(j['text']));
  final int ms;
  final String text;
  @override
  Map<String, Object?> toJson() => {'ms': ms, 'text': text};
  Said copyWith({int? ms, String? text}) => Said(ms: ms ?? this.ms, text: text ?? this.text);
}

/// Where a link leads and what the site said about it.
@immutable
class LinkInfo extends Json {
  const LinkInfo({
    this.url = '',
    this.host = '',
    this.creator = '',
    this.caption = '',
    this.sound = '',
    this.posted = '',
    this.canonical = '',
  });
  factory LinkInfo.fromJson(Map<String, Object?> j) => LinkInfo(
    url: str(j['url']),
    host: str(j['host']),
    creator: str(j['creator']),
    caption: str(j['caption']),
    sound: str(j['sound']),
    posted: str(j['posted']),
    canonical: str(j['canonical']),
  );
  final String url;
  final String host;
  final String creator;
  final String caption;
  final String sound;
  final String posted;
  final String canonical;
  @override
  Map<String, Object?> toJson() => {
    'url': url,
    if (host.isNotEmpty) 'host': host,
    if (creator.isNotEmpty) 'creator': creator,
    if (caption.isNotEmpty) 'caption': caption,
    if (sound.isNotEmpty) 'sound': sound,
    if (posted.isNotEmpty) 'posted': posted,
    if (canonical.isNotEmpty) 'canonical': canonical,
  };
  LinkInfo copyWith({
    String? url,
    String? host,
    String? creator,
    String? caption,
    String? sound,
    String? posted,
    String? canonical,
  }) => LinkInfo(
    url: url ?? this.url,
    host: host ?? this.host,
    creator: creator ?? this.creator,
    caption: caption ?? this.caption,
    sound: sound ?? this.sound,
    posted: posted ?? this.posted,
    canonical: canonical ?? this.canonical,
  );
}

/// One thing in the chat.
@immutable
class Thing extends Json {
  const Thing({
    this.id = '',
    this.kind = '',
    required this.at,
    this.by = '',
    this.f = const {},
    this.devices = 1,
    this.here = 0,
  });
  factory Thing.fromJson(Map<String, Object?> j) => Thing(
    id: str(j['id']),
    kind: str(j['kind']),
    at: moment(j['at']),
    by: str(j['by']),
    f: object(j['f']),
    devices: j['devices'] == null ? 1 : whole(j['devices']),
    here: real(j['here']),
  );
  final String id;
  final String kind;
  final DateTime at;
  final String by;
  final Map<String, Object?> f;
  final int devices;
  final double here;
  String text(String field) => str(f[field]);
  bool yes(String field) => truthy(f[field]);
  String get title => text('title');
  String get note => text('note');
  String get words => text('text');
  List<FileRef> get files => listOf(f['files'], (x) => FileRef.fromJson(object(x)));
  Iterable<FileRef> get mains => files.where((x) => x.role == 'main');
  FileRef? get main => mains.firstOrNull;

  /// The small picture that belongs to a file, or the first one there is.
  FileRef? thumb([FileRef? of]) {
    final all = files.where((x) => x.role == 'thumb');
    return all.where((x) => of != null && x.name == of.name).firstOrNull ??
        (of == null || mains.length < 2 ? all.firstOrNull : null);
  }

  LinkInfo? get link => f['link'] is Map ? LinkInfo.fromJson(object(f['link'])) : null;
  List<Fact> get facts => listOf(f['facts'], (x) => Fact.fromJson(object(x)));
  String? fact(String name) => facts.where((x) => x.f == name).firstOrNull?.v;
  List<Said> get said => listOf(f['said'], (x) => Said.fromJson(object(x)));
  Remind? get remind => f['remind'] is Map ? Remind.fromJson(object(f['remind'])) : null;
  Place? get place => f['place'] is Map ? Place.fromJson(object(f['place'])) : null;
  Set<String> marks(String prefix) => {
    for (final e in f.entries)
      if (e.key.startsWith(prefix) && truthy(e.value)) e.key.substring(prefix.length),
  };
  Set<String> get collections => marks('in/');
  Set<String> get tags => marks('tag/');
  bool get pinned => yes('pinned');
  bool get isHere => here >= 1;

  /// `wait`, `saving`, `failed`, or nothing when all is well.
  String get saveState => str(object(f['save'])['state']);
  String get saveCode => str(object(f['save'])['code']);
  int get size => mains.fold(0, (n, x) => n + x.total);

  /// What a person would call it.
  String get name {
    if (title.trim().isNotEmpty) return title.trim();
    final m = main;
    if (m != null && m.name.isNotEmpty) return m.name;
    final t = words.trim().isNotEmpty ? words.trim() : note.trim();
    if (t.isNotEmpty) return t.split('\n').first;
    return link?.host ?? '';
  }

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    'at': at.millisecondsSinceEpoch,
    'by': by,
    'f': f,
    'devices': devices,
    'here': here,
  };
  Thing copyWith({
    String? id,
    String? kind,
    DateTime? at,
    String? by,
    Map<String, Object?>? f,
    int? devices,
    double? here,
  }) => Thing(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    at: at ?? this.at,
    by: by ?? this.by,
    f: f ?? this.f,
    devices: devices ?? this.devices,
    here: here ?? this.here,
  );
}

/// One page of a list. Hand `before` back for what comes after it.
@immutable
class Page extends Json {
  const Page({this.things = const [], this.before});
  factory Page.fromJson(Map<String, Object?> j) => Page(
    things: listOf(j['things'], (x) => Thing.fromJson(object(x))),
    before: j['before'] as String?,
  );
  final List<Thing> things;
  final String? before;
  @override
  Map<String, Object?> toJson() => {
    'things': [for (final x in things) x.toJson()],
    if (before != null) 'before': before,
  };
  Page copyWith({List<Thing>? things, Object? before = _same}) => Page(
    things: things ?? this.things,
    before: identical(before, _same) ? this.before : before as String?,
  );
}

/// What to show, in lists and in search.
@immutable
class Query extends Json {
  const Query({
    this.kinds = const {},
    this.collection,
    this.tag,
    this.from,
    this.since,
    this.until,
    this.pinned,
    this.opened,
    this.host,
    this.ext,
    this.fact,
    this.words = false,
    this.hidden = false,
    this.removed = false,
    this.clips = false,
    this.sort = '',
  });
  factory Query.fromJson(Map<String, Object?> j) => Query(
    kinds: listOf(j['kinds'], (x) => str(x)).toSet(),
    collection: j['collection'] as String?,
    tag: j['tag'] as String?,
    from: j['from'] as String?,
    since: momentOr(j['since']),
    until: momentOr(j['until']),
    pinned: j['pinned'] as bool?,
    opened: j['opened'] as bool?,
    host: j['host'] as String?,
    ext: j['ext'] as String?,
    fact: j['fact'] as String?,
    words: yes(j['words']),
    hidden: yes(j['hidden']),
    removed: yes(j['removed']),
    clips: yes(j['clips']),
    sort: str(j['sort']),
  );
  final Set<String> kinds;
  final String? collection;
  final String? tag;
  final String? from;
  final DateTime? since;
  final DateTime? until;
  final bool? pinned;
  final bool? opened;
  final String? host;
  final String? ext;
  final String? fact;

  /// Only things with words that were read or heard.
  final bool words;
  final bool hidden;
  final bool removed;
  final bool clips;
  final String sort;
  bool get isEmpty => toJson().isEmpty;
  @override
  Map<String, Object?> toJson() => {
    if (kinds.isNotEmpty) 'kinds': (kinds.toList()..sort()),
    if (collection != null) 'collection': collection,
    if (tag != null) 'tag': tag,
    if (from != null) 'from': from,
    if (since != null) 'since': since?.millisecondsSinceEpoch,
    if (until != null) 'until': until?.millisecondsSinceEpoch,
    if (pinned != null) 'pinned': pinned,
    if (opened != null) 'opened': opened,
    if (host != null) 'host': host,
    if (ext != null) 'ext': ext,
    if (fact != null) 'fact': fact,
    if (words) 'words': words,
    if (hidden) 'hidden': hidden,
    if (removed) 'removed': removed,
    if (clips) 'clips': clips,
    if (sort.isNotEmpty) 'sort': sort,
  };
  Query copyWith({
    Set<String>? kinds,
    Object? collection = _same,
    Object? tag = _same,
    Object? from = _same,
    Object? since = _same,
    Object? until = _same,
    Object? pinned = _same,
    Object? opened = _same,
    Object? host = _same,
    Object? ext = _same,
    Object? fact = _same,
    bool? words,
    bool? hidden,
    bool? removed,
    bool? clips,
    String? sort,
  }) => Query(
    kinds: kinds ?? this.kinds,
    collection: identical(collection, _same) ? this.collection : collection as String?,
    tag: identical(tag, _same) ? this.tag : tag as String?,
    from: identical(from, _same) ? this.from : from as String?,
    since: identical(since, _same) ? this.since : since as DateTime?,
    until: identical(until, _same) ? this.until : until as DateTime?,
    pinned: identical(pinned, _same) ? this.pinned : pinned as bool?,
    opened: identical(opened, _same) ? this.opened : opened as bool?,
    host: identical(host, _same) ? this.host : host as String?,
    ext: identical(ext, _same) ? this.ext : ext as String?,
    fact: identical(fact, _same) ? this.fact : fact as String?,
    words: words ?? this.words,
    hidden: hidden ?? this.hidden,
    removed: removed ?? this.removed,
    clips: clips ?? this.clips,
    sort: sort ?? this.sort,
  );
}

/// One result, and why it was found.
@immutable
class Hit extends Json {
  const Hit({
    required this.thing,
    this.field = '',
    this.before = '',
    this.match = '',
    this.after = '',
    this.ms,
  });
  factory Hit.fromJson(Map<String, Object?> j) => Hit(
    thing: Thing.fromJson(object(j['thing'])),
    field: str(j['field']),
    before: str(j['before']),
    match: str(j['match']),
    after: str(j['after']),
    ms: wholeOr(j['ms']),
  );
  final Thing thing;
  final String field;
  final String before;
  final String match;
  final String after;
  final int? ms;
  @override
  Map<String, Object?> toJson() => {
    'thing': thing.toJson(),
    'field': field,
    'before': before,
    'match': match,
    'after': after,
    if (ms != null) 'ms': ms,
  };
  Hit copyWith({
    Thing? thing,
    String? field,
    String? before,
    String? match,
    String? after,
    Object? ms = _same,
  }) => Hit(
    thing: thing ?? this.thing,
    field: field ?? this.field,
    before: before ?? this.before,
    match: match ?? this.match,
    after: after ?? this.after,
    ms: identical(ms, _same) ? this.ms : ms as int?,
  );
}

/// What a search gives. `understood` is what became a filter.
@immutable
class Found extends Json {
  const Found({
    this.words = const [],
    this.meaning = const [],
    this.understood = const Query(),
    this.text = '',
    this.ms = 0,
  });
  factory Found.fromJson(Map<String, Object?> j) => Found(
    words: listOf(j['words'], (x) => Hit.fromJson(object(x))),
    meaning: listOf(j['meaning'], (x) => Hit.fromJson(object(x))),
    understood: j['understood'] == null ? const Query() : Query.fromJson(object(j['understood'])),
    text: str(j['text']),
    ms: whole(j['ms']),
  );
  final List<Hit> words;
  final List<Hit> meaning;
  final Query understood;
  final String text;
  final int ms;
  @override
  Map<String, Object?> toJson() => {
    'words': [for (final x in words) x.toJson()],
    'meaning': [for (final x in meaning) x.toJson()],
    'understood': understood.toJson(),
    'text': text,
    'ms': ms,
  };
  Found copyWith({
    List<Hit>? words,
    List<Hit>? meaning,
    Query? understood,
    String? text,
    int? ms,
  }) => Found(
    words: words ?? this.words,
    meaning: meaning ?? this.meaning,
    understood: understood ?? this.understood,
    text: text ?? this.text,
    ms: ms ?? this.ms,
  );
}
