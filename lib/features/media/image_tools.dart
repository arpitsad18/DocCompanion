import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import '../../core/session.dart';
import '../../core/crypto.dart';
import '../../data/models.dart';

/// Removes EXIF (GPS, device, time), XMP, IPTC and comments from a JPEG
/// without re-compressing it. Orientation is kept: losing it would show
/// films sideways.
Uint8List stripJpeg(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return b;
  final out = BytesBuilder(copy: false)..add([0xFF, 0xD8]);
  final orientation = jpegOrientation(b);
  if (orientation > 1) out.add(_orientationSegment(orientation));
  var i = 2;
  while (i + 4 <= b.length && b[i] == 0xFF) {
    final m = b[i + 1];
    if (m == 0xDA) {
      out.add(Uint8List.sublistView(b, i));
      return out.takeBytes();
    }
    if (m == 0xFF) {
      i++;
      continue;
    }
    final len = (b[i + 2] << 8) | b[i + 3];
    if (len < 2 || i + 2 + len > b.length) break;
    // APP0 (JFIF), APP2 (colour profile) and APP14 (Adobe transform) affect how
    // the picture looks. Every other APPn and COM is about where it came from.
    final drop = (m >= 0xE0 && m <= 0xEF && m != 0xE0 && m != 0xE2 && m != 0xEE) || m == 0xFE;
    if (!drop) out.add(Uint8List.sublistView(b, i, i + 2 + len));
    i += 2 + len;
  }
  // Structure we don't understand: leave the bytes alone and let the caller re-encode.
  return b;
}

/// EXIF orientation 1–8, or 1 when absent.
int jpegOrientation(Uint8List b) {
  var i = 2;
  while (i + 4 <= b.length && b[i] == 0xFF && b[i + 1] != 0xDA) {
    final len = (b[i + 2] << 8) | b[i + 3];
    if (len < 2 || i + 2 + len > b.length) return 1;
    if (b[i + 1] == 0xE1 && len > 16 && String.fromCharCodes(b.sublist(i + 4, i + 8)) == 'Exif') {
      final t = i + 10;
      final d = ByteData.sublistView(b, t, i + 2 + len);
      final e = b[t] == 0x49 ? Endian.little : Endian.big;
      final ifd = d.getUint32(4, e);
      if (ifd + 2 > d.lengthInBytes) return 1;
      final n = d.getUint16(ifd, e);
      for (var k = 0; k < n; k++) {
        final o = ifd + 2 + k * 12;
        if (o + 12 > d.lengthInBytes) return 1;
        if (d.getUint16(o, e) == 0x0112) {
          final v = d.getUint16(o + 8, e);
          return v >= 1 && v <= 8 ? v : 1;
        }
      }
    }
    i += 2 + len;
  }
  return 1;
}

List<int> _orientationSegment(int o) => [
      0xFF, 0xE1, 0x00, 0x22, 0x45, 0x78, 0x69, 0x66, 0, 0, // APP1, length 34, "Exif\0\0"
      0x4D, 0x4D, 0, 0x2A, 0, 0, 0, 8, // big-endian TIFF, IFD at 8
      0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, o, 0, 0, // one entry: Orientation
      0, 0, 0, 0,
    ];

bool _isJpeg(Uint8List b) => b.length > 3 && b[0] == 0xFF && b[1] == 0xD8;
bool _isPng(Uint8List b) => b.length > 8 && b[0] == 0x89 && b[1] == 0x50;

/// Decodes with the platform codec (fast, honours orientation) at a bounded size.
Future<ui.Image> decodeBounded(Uint8List bytes, {int? maxSide}) async {
  final buf = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(buf, getTargetSize: (w, h) {
    if (maxSide == null || max(w, h) <= maxSide) return ui.TargetImageSize(width: w, height: h);
    final k = maxSide / max(w, h);
    return ui.TargetImageSize(width: max(1, (w * k).round()), height: max(1, (h * k).round()));
  });
  final f = await codec.getNextFrame();
  codec.dispose();
  return f.image;
}

Future<Uint8List> encodeJpeg(ui.Image im, {int quality = 85}) async {
  final d = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
  final w = im.width, h = im.height;
  final t = TransferableTypedData.fromList([d!.buffer.asUint8List()]);
  return Isolate.run(() {
    final rgba = t.materialize();
    final x = img.Image.fromBytes(width: w, height: h, bytes: rgba, numChannels: 4);
    return img.encodeJpg(x, quality: quality);
  });
}

class Prepared {
  Prepared(this.full, this.thumb, this.width, this.height, this.suggestions);
  final Uint8List full, thumb;
  final int width, height;
  final List<Category> suggestions;
}

/// Everything done to a picture before it is encrypted.
Future<Prepared> prepare(Uint8List raw) async {
  var full = raw;
  if (_isJpeg(raw)) {
    full = stripJpeg(raw);
  }
  final converted = !_isJpeg(raw) && !_isPng(raw); // HEIC, WebP…
  final big = await decodeBounded(full, maxSide: converted ? 4096 : null);
  final w = big.width, h = big.height;
  if (converted || identical(full, raw) && _isJpeg(raw)) full = await encodeJpeg(big, quality: 92);
  big.dispose();
  final small = await decodeBounded(full, maxSide: 420);
  final thumb = await encodeJpeg(small, quality: 78);
  final probe = await decodeBounded(thumb, maxSide: 112);
  final px = (await probe.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
  final s = suggestCategories(px, probe.width, probe.height);
  small.dispose();
  probe.dispose();
  return Prepared(full, thumb, w, h, s);
}

/// Strips, thumbnails, encrypts and files one picture.
Future<({String id, List<Category> suggestions})> addImage(
  Session s,
  Uint8List raw, {
  Category? category,
  String? patientId,
  DateTime? taken,
  String? title,
  bool consent = false,
}) async {
  final p = await prepare(raw);
  final id = newId();
  await s.vault.write(id, p.full);
  await s.vault.write('$id.t', p.thumb);
  s.db.put('media', {
    'id': id,
    'category': (category ?? p.suggestions.first).name,
    'patient_id': patientId,
    'title': title,
    'taken': taken ?? DateTime.now(),
    'width': p.width,
    'height': p.height,
    'bytes': p.full.length,
    'consent': consent,
  });
  return (id: id, suggestions: p.suggestions);
}

Future<void> deleteImage(Session s, String id) async {
  s.db.delete('media', id);
  await s.vault.delete(id);
  await s.vault.delete('$id.t');
}

/// Colour statistics behind the sorting suggestion.
class Look {
  Look(this.grey, this.dark, this.white, this.edgeDark, this.purple, this.pink, this.red, this.skin, this.mean, this.pinkPaper);

  /// Fractions of pixels, 0–1.
  final double grey, dark, white, edgeDark, purple, pink, red, skin, mean, pinkPaper;

  factory Look.of(Uint8List rgba, int w, int h) {
    var grey = 0, dark = 0, white = 0, edge = 0, edgeDark = 0, purple = 0, pink = 0, red = 0, skin = 0, paper = 0;
    var sum = 0.0;
    final n = w * h;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final o = (y * w + x) * 4;
        final r = rgba[o] / 255, g = rgba[o + 1] / 255, b = rgba[o + 2] / 255;
        final hi = max(r, max(g, b)), lo = min(r, min(g, b)), c = hi - lo;
        final sat = hi == 0 ? 0.0 : c / hi;
        final lum = .299 * r + .587 * g + .114 * b;
        sum += lum;
        if (c < .09) grey++;
        if (lum < .12) dark++;
        if (lum > .72 && sat < .16) white++;
        if (x < w * .06 || x > w * .94 || y < h * .06 || y > h * .94) {
          edge++;
          if (lum < .12) edgeDark++;
        }
        if (c >= .06) {
          var hue = hi == r ? ((g - b) / c) % 6 : (hi == g ? (b - r) / c + 2 : (r - g) / c + 4);
          hue *= 60;
          if (hue >= 235 && hue < 300 && sat > .12) purple++;
          if (hue >= 300 && hue < 350 && sat > .12) pink++;
          if ((hue >= 350 || hue < 14) && sat > .45) red++;
          if (hue >= 8 && hue < 45 && sat > .18 && sat < .72 && lum > .2) skin++;
          if ((hue >= 330 || hue < 28) && sat > .05 && sat < .42 && lum > .66) paper++;
        }
      }
    }
    double f(int k) => k / n;
    return Look(f(grey), f(dark), f(white), edge == 0 ? 0 : edgeDark / edge, f(purple), f(pink), f(red), f(skin), sum / n, f(paper));
  }
}

/// A best guess at what kind of investigation this is, most likely first.
/// It only looks at colour and tone, never at findings, and the user always
/// sees it as a suggestion they can change with one tap.
List<Category> suggestCategories(Uint8List rgba, int w, int h) {
  final k = Look.of(rgba, w, h);
  final score = <Category, double>{for (final c in Category.values) c: 0};
  void add(Category c, double v) => score[c] = score[c]! + v;

  final film = k.grey > .82 && k.white < .45;
  if (film) {
    // Slices float on black; a plain film fills the frame with mid-greys.
    final slice = (k.edgeDark * .7 + k.dark * .6);
    add(Category.ct, slice + .12);
    add(Category.mri, slice + .06);
    add(Category.xray, 1.05 - slice);
    add(Category.ultrasound, slice * .75 + (k.mean < .2 ? .15 : 0));
  }
  if (k.grey > .6 && k.white >= .45) {
    add(Category.document, .7 + k.white * .4);
    add(Category.bloods, .66 + k.white * .4);
    add(Category.ecg, .4);
  }
  add(Category.ecg, k.pinkPaper > .45 ? .5 + k.pinkPaper : 0);
  final stain = k.purple + k.pink;
  add(Category.microscopy, stain > .3 ? .5 + stain : stain);
  add(Category.pathology, stain > .3 ? .42 + stain : stain * .8);
  add(Category.endoscopy, (k.red > .3 ? .35 + k.red * .7 : 0) + (k.red > .3 && k.edgeDark > .35 ? .5 : 0));
  add(Category.clinical, .3 + k.skin * .9);

  final order = [...Category.values]..sort((a, b) => score[b]!.compareTo(score[a]!));
  return order.take(4).toList();
}
