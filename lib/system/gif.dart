import 'dart:io';
import 'dart:typed_data';

/// Writes a moving GIF, picture after picture, so that only one of them is in memory. For the systems that have no
/// ffmpeg and cannot make one themselves.
class GifWriter {
  GifWriter(this._out, this.w, this.h, {required int fps})
    : _wait = (100 / fps).round().clamp(2, 6000) {
    _out.writeFromSync([
      ...'GIF89a'.codeUnits, ..._two(w), ..._two(h), 0x70, 0, 0, //
      // Plays again and again.
      0x21, 0xff, 11, ...'NETSCAPE2.0'.codeUnits, 3, 1, 0, 0, 0,
    ]);
  }
  final RandomAccessFile _out;
  final int w;
  final int h;

  /// Hundredths of a second for each picture.
  final int _wait;

  void add(Uint8List picture) => _out.writeFromSync(picture);

  void close() {
    _out
      ..writeByteSync(0x3b)
      ..closeSync();
  }

  int get wait => _wait;
}

List<int> _two(int n) => [n & 255, n >> 8 & 255];

/// One picture of a GIF from [rgba], with the 256 colours that suit it best. Slow enough to belong into an isolate.
Uint8List gifPicture(Uint8List rgba, int w, int h, int wait) {
  final colours = _Colours(rgba);
  final out = BytesBuilder(copy: false)
    ..add([0x21, 0xf9, 4, 4, ..._two(wait), 0, 0])
    ..add([0x2c, 0, 0, 0, 0, ..._two(w), ..._two(h), 0x87])
    ..add(colours.table);
  _lzw(colours.dots(rgba, w, h), out);
  return out.takeBytes();
}

/// Median cut over colours of 5 bits a channel.
class _Colours {
  _Colours(Uint8List rgba) {
    final count = Uint32List(1 << 15);
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      count[_key(rgba[i], rgba[i + 1], rgba[i + 2])]++;
    }
    final used = [
      for (var k = 0; k < count.length; k++)
        if (count[k] > 0) k,
    ];
    final boxes = [if (used.isNotEmpty) _Box(used, count)];
    while (boxes.length < 256) {
      _Box? widest;
      for (final b in boxes) {
        if (b.keys.length > 1 && (widest == null || b.worth > widest.worth)) widest = b;
      }
      if (widest == null) break;
      boxes
        ..remove(widest)
        ..addAll(widest.cut());
    }
    for (final (n, b) in boxes.indexed) {
      var (r, g, u, all) = (0, 0, 0, 0);
      for (final k in b.keys) {
        final c = count[k];
        r += (k >> 10) * c;
        g += (k >> 5 & 31) * c;
        u += (k & 31) * c;
        all += c;
        _of[k] = n;
      }
      table[n * 3] = (r * 255 / 31 / all).round();
      table[n * 3 + 1] = (g * 255 / 31 / all).round();
      table[n * 3 + 2] = (u * 255 / 31 / all).round();
    }
  }
  final table = Uint8List(768);
  final _of = Int16List(1 << 15)..fillRange(0, 1 << 15, -1);

  static int _key(int r, int g, int b) => r >> 3 << 10 | g >> 3 << 5 | b >> 3;

  /// The number of the colour for each dot. A small, fixed pattern hides the steps between colours.
  Uint8List dots(Uint8List rgba, int w, int h) {
    const pattern = [0, 4, 1, 5, 6, 2, 7, 3, 1, 5, 0, 4, 7, 3, 6, 2];
    final out = Uint8List(w * h);
    for (var y = 0, i = 0; y < h; y++) {
      for (var x = 0; x < w; x++, i++) {
        final add = pattern[(y & 3) * 4 + (x & 3)] - 3;
        int near(int v) => (v + add).clamp(0, 255);
        final j = i * 4;
        final k = _key(near(rgba[j]), near(rgba[j + 1]), near(rgba[j + 2]));
        // Only colours that are in the picture have a number.
        final n = _of[k];
        out[i] = n >= 0 ? n : _of[_key(rgba[j], rgba[j + 1], rgba[j + 2])];
      }
    }
    return out;
  }
}

class _Box {
  _Box(this.keys, this.count) {
    final low = [31, 31, 31];
    final high = [0, 0, 0];
    for (final k in keys) {
      for (var c = 0; c < 3; c++) {
        final v = k >> (10 - 5 * c) & 31;
        if (v < low[c]) low[c] = v;
        if (v > high[c]) high[c] = v;
      }
      all += count[k];
    }
    for (var c = 0; c < 3; c++) {
      if (high[c] - low[c] > high[side] - low[side]) side = c;
    }
    worth = (high[side] - low[side]) * all;
  }
  final List<int> keys;
  final Uint32List count;
  int all = 0;
  int side = 0;
  late final int worth;

  List<_Box> cut() {
    final shift = 10 - 5 * side;
    keys.sort((a, b) => (a >> shift & 31) - (b >> shift & 31));
    var sum = 0;
    var at = 1;
    for (; at < keys.length - 1; at++) {
      sum += count[keys[at - 1]];
      if (sum * 2 >= all) break;
    }
    return [_Box(keys.sublist(0, at), count), _Box(keys.sublist(at), count)];
  }
}

/// GIF's own packing: a table of runs that grows to 4096 and starts again.
void _lzw(Uint8List dots, BytesBuilder out) {
  const clear = 256;
  const end = 257;
  out.addByte(8);
  final block = <int>[];
  var (hold, bits, width) = (0, 0, 9);
  void byte(int b) {
    block.add(b);
    if (block.length == 255) {
      out
        ..addByte(255)
        ..add([...block]);
      block.clear();
    }
  }

  void write(int code) {
    hold |= code << bits;
    bits += width;
    while (bits >= 8) {
      byte(hold & 255);
      hold >>= 8;
      bits -= 8;
    }
  }

  final next = <int, int>{};
  var free = 258;
  write(clear);
  var run = dots[0];
  for (var i = 1; i < dots.length; i++) {
    final key = run << 8 | dots[i];
    final known = next[key];
    if (known != null) {
      run = known;
      continue;
    }
    write(run);
    if (free < 4096) {
      if (free == 1 << width) width++;
      next[key] = free++;
    } else {
      write(clear);
      next.clear();
      free = 258;
      width = 9;
    }
    run = dots[i];
  }
  write(run);
  if (free == 1 << width && width < 12) width++;
  write(end);
  if (bits > 0) byte(hold & 255);
  if (block.isNotEmpty) {
    out
      ..addByte(block.length)
      ..add([...block]);
  }
  out.addByte(0);
}
