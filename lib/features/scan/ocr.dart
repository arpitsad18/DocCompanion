import 'dart:math';
import 'dart:typed_data';

import 'ort.dart';

/// Reads printed text from a photographed page, on this device, in memory.
///
/// PP-OCRv6 (Apache 2.0): one network finds text runs, a second reads each run.
/// What comes back is always "this is what it looks like", with a confidence
/// and a place on the page. Deciding what may be used is the parsers' job.
class Pixels {
  Pixels(this.rgb, this.width, this.height);
  final Uint8List rgb;
  final int width, height;

  factory Pixels.rgba(Uint8List rgba, int w, int h) {
    final out = Uint8List(w * h * 3);
    for (var i = 0, o = 0; o < out.length; i += 4, o += 3) {
      out[o] = rgba[i];
      out[o + 1] = rgba[i + 1];
      out[o + 2] = rgba[i + 2];
    }
    return Pixels(out, w, h);
  }

  /// Turned clockwise by [quarters].
  Pixels turned(int quarters) {
    final q = quarters % 4;
    if (q == 0) return this;
    final w = q.isOdd ? height : width, h = q.isOdd ? width : height;
    final out = Uint8List(w * h * 3);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final (nx, ny) = switch (q) { 1 => (height - 1 - y, x), 2 => (width - 1 - x, height - 1 - y), _ => (y, width - 1 - x) };
        final s = (y * width + x) * 3, d = (ny * w + nx) * 3;
        out[d] = rgb[s];
        out[d + 1] = rgb[s + 1];
        out[d + 2] = rgb[s + 2];
      }
    }
    return Pixels(out, w, h);
  }
}

/// A tilted rectangle: centre, size along and across the text, and tilt.
class Box {
  const Box(this.cx, this.cy, this.w, this.h, this.angle);
  final double cx, cy, w, h, angle;

  List<double> toJson() => [cx, cy, w, h, angle];
  factory Box.fromJson(List<dynamic> j) => Box((j[0] as num).toDouble(), (j[1] as num).toDouble(), (j[2] as num).toDouble(), (j[3] as num).toDouble(), (j[4] as num).toDouble());

  /// The part of this run between two fractions of its length.
  Box part(double from, double to) {
    final mid = (from + to) / 2 - .5;
    return Box(cx + cos(angle) * mid * w, cy + sin(angle) * mid * w, w * (to - from), h, angle);
  }

  ({double left, double top, double right, double bottom}) get bounds {
    final a = (cos(angle) * w / 2).abs() + (sin(angle) * h / 2).abs();
    final b = (sin(angle) * w / 2).abs() + (cos(angle) * h / 2).abs();
    return (left: cx - a, top: cy - b, right: cx + a, bottom: cy + b);
  }

  static Box around(Iterable<Box> l) {
    var x0 = double.infinity, y0 = double.infinity, x1 = double.negativeInfinity, y1 = double.negativeInfinity;
    for (final b in l) {
      final r = b.bounds;
      x0 = min(x0, r.left);
      y0 = min(y0, r.top);
      x1 = max(x1, r.right);
      y1 = max(y1, r.bottom);
    }
    return Box((x0 + x1) / 2, (y0 + y1) / 2, x1 - x0, y1 - y0, 0);
  }
}

/// One run of text without wide gaps.
class Run {
  Run(this.text, this.box, this.confidence, {this.pen = 0, this.agrees = true, this.alike});
  final String text;
  final Box box;

  /// The least certain character, 0–1. One doubtful digit is a doubtful number.
  final double confidence;

  /// How coloured the ink is, 0–1. Print is black or grey; blue pen is not.
  final double pen;

  /// A number is read twice, the second time from a looser crop. False if the
  /// two readings differ, which is how a lost decimal point shows itself.
  final bool agrees;

  /// How closely its letters match the same letters elsewhere on the page, up
  /// to 1. Print repeats itself; handwriting in black ink doesn't match the
  /// print around it, however easily it reads. Null when there is nothing to
  /// compare with.
  final double? alike;

  Map<String, Object?> toJson() => {if (!agrees) 'n': 1, if (alike != null) 'k': (alike! * 1000).round() / 1000, 't': text, 'b': [for (final v in box.toJson()) (v * 1000).round() / 1000], 'c': (confidence * 1000).round() / 1000, 'p': (pen * 1000).round() / 1000};
  factory Run.fromJson(Map<String, dynamic> j) => Run(j['t'] as String, Box.fromJson(j['b'] as List), (j['c'] as num).toDouble(), pen: (j['p'] as num).toDouble(), agrees: j['n'] == null, alike: (j['k'] as num?)?.toDouble());
}

class PageText {
  PageText(this.runs, this.width, this.height, this.turned);
  final List<Run> runs;

  /// Size of the upright page the boxes refer to.
  final int width, height;

  /// Quarter turns clockwise that made the photo upright.
  final int turned;

  Map<String, Object?> toJson() => {'w': width, 'h': height, 'q': turned, 'runs': [for (final r in runs) r.toJson()]};
  factory PageText.fromJson(Map<String, dynamic> j) =>
      PageText([for (final r in j['runs'] as List) Run.fromJson(r as Map<String, dynamic>)], j['w'] as int, j['h'] as int, j['q'] as int);
}

class Ocr {
  Ocr({required Uint8List detector, required Uint8List reader, required String characters, int threads = 4})
      : _det = OrtModel.load(detector, input: 'x', output: 'fetch_name_0', threads: threads),
        _rec = OrtModel.load(reader, input: 'x', output: 'fetch_name_0', threads: threads),
        _chars = ['', ...characters.split('\n'), ' '];

  final OrtModel _det, _rec;
  final List<String> _chars;

  void close() {
    _det.close();
    _rec.close();
  }

  PageText read(Pixels photo, {void Function(double)? onProgress}) {
    var page = photo, turned = 0;
    var boxes = _find(page);
    onProgress?.call(.25);
    if (boxes.isEmpty) return PageText(const [], page.width, page.height, 0);

    // Sideways: most runs are taller than wide. Their boxes come back tilted a quarter turn.
    final long = boxes.where((b) => b.w > b.h * 2).toList();
    final sideways = long.where((b) => b.angle.abs() > pi / 4).length > long.length / 2;
    if (sideways) {
      page = page.turned(1);
      turned = 1;
      boxes = _find(page);
    }
    // Upside down: read a few long runs both ways and believe the surer one.
    final probe = ([...boxes]..sort((a, b) => b.w.compareTo(a.w))).take(5).toList();
    var seen = {for (final b in probe) b: _readLine(page, b)};
    final up = probe.fold(0.0, (s, b) => s + (seen[b]?.mean ?? 0)), down = probe.fold(0.0, (s, b) => s + (_readLine(page, b, flip: true)?.mean ?? 0));
    if (probe.isNotEmpty && down > up) {
      seen = const {};
      page = page.turned(2);
      turned += 2;
      boxes = [for (final b in boxes) Box(page.width - b.cx, page.height - b.cy, b.w, b.h, b.angle)];
    }
    onProgress?.call(.35);

    final runs = <Run>[], glyphs = <List<_Glyph>>[];
    for (final (i, b) in boxes.indexed) {
      // The long runs were read already, to see which way up the page is.
      final line = seen.containsKey(b) ? seen[b] : _readLine(page, b);
      if (line != null) _split(page, b, line, runs, glyphs);
      onProgress?.call(.35 + .65 * (i + 1) / boxes.length);
    }
    final same = _alike(glyphs);
    final out = [
      for (final (i, r) in runs.indexed) Run(r.text, r.box, r.confidence, pen: r.pen, agrees: r.agrees, alike: same[i])
    ]..sort((a, b) => a.box.cy.compareTo(b.box.cy));
    return PageText(out, page.width, page.height, turned);
  }

  // ---- finding text ----

  static const _side = 1280, _cut = .2, _keep = .45, _grow = 1.5;

  List<Box> _find(Pixels p) {
    final k = min(1.0, _side / max(p.width, p.height));
    final w = max(32, (p.width * k / 32).round() * 32), h = max(32, (p.height * k / 32).round() * 32);
    final sx = p.width / w, sy = p.height / h;
    final x = Float32List(3 * w * h);
    const mean = [.485, .456, .406], sd = [.229, .224, .225];
    // Average over the source area so thin strokes survive shrinking.
    for (var y = 0; y < h; y++) {
      final y0 = (y * sy).floor(), y1 = max(y0 + 1, min(p.height, ((y + 1) * sy).ceil()));
      for (var i = 0; i < w; i++) {
        final x0 = (i * sx).floor(), x1 = max(x0 + 1, min(p.width, ((i + 1) * sx).ceil()));
        var r = 0, g = 0, b = 0;
        for (var v = y0; v < y1; v++) {
          for (var u = x0, o = (v * p.width + x0) * 3; u < x1; u++, o += 3) {
            r += p.rgb[o];
            g += p.rgb[o + 1];
            b += p.rgb[o + 2];
          }
        }
        final n = (y1 - y0) * (x1 - x0) * 255.0, o = y * w + i;
        x[o] = (b / n - mean[0]) / sd[0]; // the network was trained on BGR
        x[o + w * h] = (g / n - mean[1]) / sd[1];
        x[o + 2 * w * h] = (r / n - mean[2]) / sd[2];
      }
    }
    return _det.run(x, [1, 3, h, w], (out, _) => [
          for (final b in blobs(out, w, h, cut: _cut, keep: _keep, grow: _grow))
            Box(b.cx * sx, b.cy * sy, b.w * (cos(b.angle).abs() * sx + sin(b.angle).abs() * sy), b.h * (cos(b.angle).abs() * sy + sin(b.angle).abs() * sx), b.angle)
        ]);
  }

  // ---- reading one run ----

  ({String text, List<double> conf, List<double> at, double mean})? _readLine(Pixels p, Box b, {bool flip = false}) {
    const h = 48;
    if (b.h < 5 || b.w < 5) return null;
    final w = (b.w / b.h * h).round().clamp(16, 2400);
    final x = Float32List(3 * h * w);
    final c = cos(b.angle), s = sin(b.angle), f = flip ? -1 : 1;
    for (var y = 0; y < h; y++) {
      final v = ((y + .5) / h - .5) * b.h * f;
      for (var i = 0; i < w; i++) {
        final u = ((i + .5) / w - .5) * b.w * f;
        final px = b.cx + u * c - v * s - .5, py = b.cy + u * s + v * c - .5;
        final o = y * w + i;
        for (var ch = 0; ch < 3; ch++) {
          x[o + ch * h * w] = _sample(p, px, py, 2 - ch) / 127.5 - 1;
        }
      }
    }
    return _rec.run(x, [1, 3, h, w], (out, shape) {
      final t = shape[1], n = shape[2];
      final text = StringBuffer(), conf = <double>[], at = <double>[];
      var last = 0, sum = 0.0;
      for (var i = 0; i < t; i++) {
        var best = 0, top = out[i * n];
        for (var j = 1, o = i * n + 1; j < n; j++, o++) {
          if (out[o] > top) {
            top = out[o];
            best = j;
          }
        }
        if (best != 0 && best != last && best < _chars.length) {
          text.write(_chars[best]);
          for (var k = 0; k < _chars[best].length; k++) {
            conf.add(top);
            at.add((i + .5) / t);
          }
          sum += top;
        } else if (best != 0 && best == last && conf.isNotEmpty && top > conf.last) {
          conf[conf.length - 1] = top;
        }
        last = best;
      }
      if (conf.isEmpty) return null;
      return (text: text.toString(), conf: conf, at: at, mean: sum / conf.length);
    });
  }

  static double _sample(Pixels p, double x, double y, int ch) {
    final x0 = x.floor(), y0 = y.floor();
    final fx = x - x0, fy = y - y0;
    int px(int u, int v) => p.rgb[(v.clamp(0, p.height - 1) * p.width + u.clamp(0, p.width - 1)) * 3 + ch];
    return (px(x0, y0) * (1 - fx) + px(x0 + 1, y0) * fx) * (1 - fy) + (px(x0, y0 + 1) * (1 - fx) + px(x0 + 1, y0 + 1) * fx) * fy;
  }

  /// Cuts a run at its spaces, so each word keeps its own place, certainty and ink.
  void _split(Pixels p, Box b, ({String text, List<double> conf, List<double> at, double mean}) l, List<Run> out, List<List<_Glyph>> glyphs) {
    final n = l.text.length;
    for (var i = 0; i < n;) {
      if (l.text[i] == ' ') {
        i++;
        continue;
      }
      var j = i;
      while (j < n && l.text[j] != ' ') {
        j++;
      }
      final from = i == 0 ? 0.0 : (l.at[i] + l.at[i - 1]) / 2, to = j >= n ? 1.0 : (l.at[j - 1] + l.at[min(j, n - 1)]) / 2;
      final part = b.part(from, max(to, from + .001));
      final text = l.text.substring(i, j);
      out.add(Run(text, part, l.conf.sublist(i, j).reduce(min), pen: _ink(p, part), agrees: !RegExp(r'\d').hasMatch(text) || _again(p, part, text)));
      glyphs.add(_Glyph.cut(p, part, text));
      i = j;
    }
  }

  static List<double?> _alike(List<List<_Glyph>> all) {
    final by = <String, List<(int, _Glyph)>>{};
    for (final (i, l) in all.indexed) {
      for (final g in l) {
        (by[g.char] ??= []).add((i, g));
      }
    }
    return [
      for (final (i, l) in all.indexed)
        () {
          final s = <double>[];
          for (final g in l) {
            final peers = by[g.char]!.where((x) => x.$1 != i).toList();
            if (peers.isEmpty) continue;
            final m = [for (final p in peers) g.match(p.$2)]..sort((a, b) => b.compareTo(a));
            // Third best: two notes in the same hand must not vouch for each other.
            s.add(m[min(2, m.length - 1)]);
          }
          return s.isEmpty ? null : s.reduce((a, b) => a + b) / s.length;
        }()
    ];
  }

  bool _again(Pixels p, Box b, String text) {
    final pad = b.h * .35;
    final again = _readLine(p, Box(b.cx, b.cy, b.w + pad, b.h * 1.18, b.angle))?.text ?? '';
    // The looser crop can catch the edge of a neighbour, so look for the text
    // inside it, but not as part of a longer number.
    final t = RegExp.escape(text.replaceAll(' ', ''));
    return RegExp('(?<![0-9.,<>])$t(?![0-9]|[.,][0-9])').hasMatch(again.replaceAll(' ', ''));
  }

  /// How blue or red the darkest strokes are compared with the paper beside them.
  static double _ink(Pixels p, Box b) {
    final px = <(int, int, int, int)>[];
    final c = cos(b.angle), s = sin(b.angle);
    final nx = min(90, b.w.round() + 1), ny = min(26, b.h.round() + 1);
    for (var y = 0; y < ny; y++) {
      final v = ((y + .5) / ny - .5) * b.h;
      for (var x = 0; x < nx; x++) {
        final u = ((x + .5) / nx - .5) * b.w;
        final ix = (b.cx + u * c - v * s).round().clamp(0, p.width - 1), iy = (b.cy + u * s + v * c).round().clamp(0, p.height - 1);
        final o = (iy * p.width + ix) * 3;
        px.add((p.rgb[o] * 3 + p.rgb[o + 1] * 6 + p.rgb[o + 2], p.rgb[o], p.rgb[o + 1], p.rgb[o + 2]));
      }
    }
    if (px.length < 20) return 0;
    px.sort((a, b) => a.$1.compareTo(b.$1));
    (double, double, double) avg(Iterable<(int, int, int, int)> l) {
      var r = 0, g = 0, b = 0, n = 0;
      for (final (_, x, y, z) in l) {
        r += x;
        g += y;
        b += z;
        n++;
      }
      return (r / n, g / n, b / n);
    }

    final k = max(4, px.length ~/ 16);
    final (r, g, bl) = avg(px.take(k));
    final (pr, pg, pb) = avg(px.skip(px.length - max(4, px.length ~/ 3)));
    // Relative to the paper, so a yellow lamp doesn't make black ink look coloured.
    final a = [r / max(1, pr), g / max(1, pg), bl / max(1, pb)];
    return a.reduce(max) - a.reduce(min);
  }
}

/// One character's shape, cut out tight and scaled to a fixed patch.
class _Glyph {
  _Glyph(this.char, this.px, this.aspect, this.rise);
  final String char;

  /// Zero mean, unit length.
  final Float32List px;

  /// Width over height, and height over the tallest letter in the word.
  final double aspect, rise;
  static const w = 12, h = 18;

  /// 1 for the same shape.
  double match(_Glyph o) {
    var s = 0.0;
    for (var i = 0; i < px.length; i++) {
      s += px[i] * o.px[i];
    }
    final a = log(aspect / o.aspect).abs();
    return s - max(0, a - .12) * .5;
  }

  /// The letters of a word, if its ink separates into exactly one piece each.
  /// Joined-up or broken letters give nothing.
  static List<_Glyph> cut(Pixels p, Box b, String text) {
    const h = 40;
    final want = [for (var i = 0; i < text.length; i++) if (!'.,:;-–\'"·_'.contains(text[i])) text[i]];
    if (want.isEmpty || b.h < 8) return const [];
    final pad = b.h * .15, bw = b.w + 2 * pad, w = (bw / b.h * h).round();
    if (w > 900) return const [];
    final g = Float32List(w * h), c = cos(b.angle), s = sin(b.angle);
    for (var y = 0; y < h; y++) {
      final v = ((y + .5) / h - .5) * b.h;
      for (var x = 0; x < w; x++) {
        final u = ((x + .5) / w - .5) * bw;
        g[y * w + x] = Ocr._sample(p, b.cx + u * c - v * s - .5, b.cy + u * s + v * c - .5, 1);
      }
    }
    final sorted = Float32List.fromList(g)..sort();
    final ink = sorted[g.length ~/ 50], paper = sorted[g.length * 3 ~/ 4];
    if (paper - ink < 25) return const [];
    final cut = paper - (paper - ink) * .45;
    final seen = Uint8List(w * h);
    final parts = <List<int>>[]; // x0, x1, y0, y1
    for (var i = 0; i < g.length; i++) {
      if (seen[i] == 1 || g[i] > cut) continue;
      final stack = [i];
      seen[i] = 1;
      final r = [w, -1, h, -1];
      var n = 0;
      while (stack.isNotEmpty) {
        final j = stack.removeLast(), x = j % w, y = j ~/ w;
        n++;
        r
          ..[0] = min(r[0], x)
          ..[1] = max(r[1], x)
          ..[2] = min(r[2], y)
          ..[3] = max(r[3], y);
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final u = x + dx, v = y + dy;
            if (u < 0 || v < 0 || u >= w || v >= h) continue;
            final k = v * w + u;
            if (seen[k] == 0 && g[k] <= cut) {
              seen[k] = 1;
              stack.add(k);
            }
          }
        }
      }
      if (n >= 6) parts.add(r);
    }
    if (parts.isEmpty) return const [];
    final tall = parts.map((r) => r[3] - r[2] + 1).reduce(max);
    if (tall < 10) return const [];
    // Dots belong to nothing we compare; a row of ruling isn't a letter.
    final big = parts.where((r) => r[3] - r[2] + 1 > tall * .5).toList()..sort((a, b) => a[0].compareTo(b[0]));
    // Small print often touches: part it where the ink is thinnest.
    while (big.length < want.length) {
      big.sort((a, b) => (b[1] - b[0]).compareTo(a[1] - a[0]));
      final r = big.first, n = r[1] - r[0] + 1;
      if (n < (r[3] - r[2] + 1) * .85) return const [];
      var at = 0, least = double.infinity;
      for (var x = r[0] + (n * .28).floor(); x <= r[1] - (n * .28).floor(); x++) {
        var ink = 0.0;
        for (var y = r[2]; y <= r[3]; y++) {
          ink += max(0, paper - g[y * w + x]);
        }
        if (ink < least) {
          least = ink;
          at = x;
        }
      }
      big
        ..removeAt(0)
        ..add([r[0], at - 1, r[2], r[3]])
        ..add([at + 1, r[1], r[2], r[3]]);
    }
    if (big.length != want.length) return const [];
    big.sort((a, b) => a[0].compareTo(b[0]));
    return [
      for (final (i, r) in big.indexed)
        () {
          final gw = r[1] - r[0] + 1, gh = r[3] - r[2] + 1;
          final px = Float32List(_Glyph.w * _Glyph.h);
          var m = 0.0;
          for (var y = 0; y < _Glyph.h; y++) {
            for (var x = 0; x < _Glyph.w; x++) {
              final fx = r[0] + (x + .5) * gw / _Glyph.w - .5, fy = r[2] + (y + .5) * gh / _Glyph.h - .5;
              final x0 = fx.floor().clamp(0, w - 2), y0 = fy.floor().clamp(0, h - 2);
              final ax = (fx - x0).clamp(0.0, 1.0), ay = (fy - y0).clamp(0.0, 1.0);
              final q = (g[y0 * w + x0] * (1 - ax) + g[y0 * w + x0 + 1] * ax) * (1 - ay) + (g[(y0 + 1) * w + x0] * (1 - ax) + g[(y0 + 1) * w + x0 + 1] * ax) * ay;
              m += px[y * _Glyph.w + x] = q;
            }
          }
          m /= px.length;
          var e = 0.0;
          for (var k = 0; k < px.length; k++) {
            px[k] -= m;
            e += px[k] * px[k];
          }
          e = sqrt(max(e, 1e-6));
          for (var k = 0; k < px.length; k++) {
            px[k] /= e;
          }
          return _Glyph(want[i], px, gw / gh, gh / tall);
        }()
    ];
  }
}

/// Connected regions of a probability map, as tightest tilted rectangles grown
/// back to the full letter height (the network predicts shrunken text).
List<Box> blobs(Float32List prob, int w, int h, {required double cut, required double keep, required double grow}) {
  final seen = Uint8List(w * h);
  final stack = <int>[];
  final out = <Box>[];
  for (var s = 0; s < prob.length; s++) {
    if (seen[s] == 1 || prob[s] <= cut) continue;
    stack.add(s);
    seen[s] = 1;
    var sum = 0.0, n = 0;
    // Only the ends of each row can be on the hull.
    final ends = <int, (int, int)>{};
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      final x = i % w, y = i ~/ w;
      sum += prob[i];
      n++;
      final e = ends[y];
      ends[y] = e == null ? (x, x) : (min(e.$1, x), max(e.$2, x));
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final u = x + dx, v = y + dy;
          if (u < 0 || v < 0 || u >= w || v >= h) continue;
          final j = v * w + u;
          if (seen[j] == 0 && prob[j] > cut) {
            seen[j] = 1;
            stack.add(j);
          }
        }
      }
    }
    if (n < 10 || sum / n < keep) continue;
    final pts = <Point<double>>[
      for (final e in ends.entries)
        for (final x in {e.value.$1.toDouble(), e.value.$2 + 1.0}) ...[Point(x, e.key.toDouble()), Point(x, e.key + 1.0)]
    ];
    final b = tightest(pts);
    final d = b.w * b.h * grow / (2 * (b.w + b.h));
    out.add(Box(b.cx, b.cy, b.w + 2 * d, b.h + 2 * d, b.angle));
  }
  return out;
}

/// Smallest-area rectangle around points. The angle is that of the long side,
/// in (-90°, 90°]; near-square shapes are taken as upright.
Box tightest(List<Point<double>> pts) {
  final p = [...pts]..sort((a, b) => a.x != b.x ? a.x.compareTo(b.x) : a.y.compareTo(b.y));
  double cross(Point<double> o, Point<double> a, Point<double> b) => (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
  List<Point<double>> half(Iterable<Point<double>> l) {
    final r = <Point<double>>[];
    for (final q in l) {
      while (r.length >= 2 && cross(r[r.length - 2], r.last, q) <= 0) {
        r.removeLast();
      }
      r.add(q);
    }
    return r..removeLast();
  }

  final hull = [...half(p), ...half(p.reversed)];
  Box? best;
  for (var i = 0; i < hull.length; i++) {
    final a = hull[i], b = hull[(i + 1) % hull.length];
    final t = atan2(b.y - a.y, b.x - a.x), c = cos(t), s = sin(t);
    var u0 = double.infinity, u1 = double.negativeInfinity, v0 = double.infinity, v1 = double.negativeInfinity;
    for (final q in hull) {
      final u = q.x * c + q.y * s, v = -q.x * s + q.y * c;
      u0 = min(u0, u);
      u1 = max(u1, u);
      v0 = min(v0, v);
      v1 = max(v1, v);
    }
    final bw = u1 - u0, bh = v1 - v0;
    if (best == null || bw * bh < best.w * best.h - 1e-6) {
      final u = (u0 + u1) / 2, v = (v0 + v1) / 2;
      best = Box(u * c - v * s, u * s + v * c, bw, bh, t);
    }
  }
  var Box(:cx, :cy, w: bw, h: bh, angle: t) = best!;
  double fold(double a) {
    while (a > pi / 2) {
      a -= pi;
    }
    while (a <= -pi / 2) {
      a += pi;
    }
    return a;
  }

  t = fold(t);
  if (max(bw, bh) < 1.5 * min(bw, bh)) {
    // A single digit: which side is longer says nothing about reading direction.
    if (t.abs() > pi / 4) (bw, bh, t) = (bh, bw, fold(t + pi / 2));
  } else if (bh > bw) {
    (bw, bh, t) = (bh, bw, fold(t + pi / 2));
  }
  return Box(cx, cy, bw, bh, t);
}
