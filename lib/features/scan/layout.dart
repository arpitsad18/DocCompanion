import 'dart:math';

import '../../data/lab_names.dart';
import 'ocr.dart';

/// A run with its place in the page once the tilt of the photo is taken out.
class Word {
  Word(this.run, this.text, this.box, this.x0, this.x1, this.y);
  final Run run;
  final String text;
  final Box box;

  /// Left, right and row position on the levelled page.
  final double x0, x1, y;
  double get h => run.box.h;
}

class Line {
  Line(this.words);
  final List<Word> words;
  double get y => words.fold(0.0, (s, w) => s + w.y) / words.length;
  String get text => words.map((w) => w.text).join(' ');
}

/// Puts runs back into rows. A photo taken at an angle makes rows tilt, and by
/// a different amount at the top and bottom of the page, so tilt is fitted as
/// a straight function of height rather than one number for the page.
class Layout {
  Layout._(this.lines, this.height, this.page);
  final List<Line> lines;

  /// Usual text height on this page, in pixels.
  final double height;
  final PageText page;

  factory Layout(PageText page) {
    if (page.runs.isEmpty) return Layout._(const [], 1, page);
    final hs = [for (final r in page.runs) r.box.h]..sort();
    final height = hs[hs.length ~/ 2];
    final (a, b) = _tilt([for (final r in page.runs) if (r.box.w > 2.2 * r.box.h && r.box.angle.abs() < .6) r.box]);
    final cx = page.width / 2;
    final words = <Word>[];
    for (final r in page.runs) {
      for (final (text, from, to) in _pieces(r.text)) {
        final box = from == 0 && to == 1 ? r.box : r.box.part(from, to);
        final y = (box.cy - a * (box.cx - cx)) / (1 + b * (box.cx - cx));
        words.add(Word(r, text, box, box.cx - box.w / 2, box.cx + box.w / 2, y));
      }
    }
    words.sort((p, q) => p.y.compareTo(q.y));
    final rows = <List<Word>>[];
    var mean = double.negativeInfinity;
    for (final w in words) {
      if (rows.isEmpty || w.y - mean > height * .55) {
        rows.add([w]);
        mean = w.y;
      } else {
        rows.last.add(w);
        mean += (w.y - mean) / rows.last.length;
      }
    }
    return Layout._([for (final r in rows) Line(r..sort((p, q) => p.x0.compareTo(q.x0)))], height, page);
  }

  /// Slope at height y is a + b·y; the worst quarter of boxes is ignored on a second fit.
  static (double, double) _tilt(List<Box> l) {
    if (l.isEmpty) return (0, 0);
    (double, double) fit(List<Box> l) {
      final n = l.fold(0.0, (s, x) => s + x.w);
      final my = l.fold(0.0, (s, x) => s + x.cy * x.w) / n, mt = l.fold(0.0, (s, x) => s + tan(x.angle) * x.w) / n;
      var sxx = 0.0, sxy = 0.0;
      for (final x in l) {
        sxx += x.w * pow(x.cy - my, 2);
        sxy += x.w * (x.cy - my) * (tan(x.angle) - mt);
      }
      // Too few rows, or all at one height: one tilt for the page.
      final b = l.length < 8 || sxx / n < 100 * 100 ? 0.0 : sxy / sxx;
      return (mt - b * my, b);
    }

    final (a, b) = fit(l);
    if (l.length < 12) return (a, b);
    double off(Box x) => (tan(x.angle) - a - b * x.cy).abs();
    return fit(([...l]..sort((p, q) => off(p).compareTo(off(q)))).take(l.length * 3 ~/ 4).toList());
  }

  /// "Sodium........137" is a name, a leader and a value.
  static Iterable<(String, double, double)> _pieces(String s) sync* {
    final n = s.length;
    var at = 0;
    for (final m in RegExp(r'[.…·_]{3,}').allMatches(s)) {
      if (m.start > at) yield (s.substring(at, m.start), at / n, m.start / n);
      at = m.end;
    }
    if (at >= n) return;
    final rest = s.substring(at), end = RegExp(r'(?<=[A-Za-z)]{2})\.{2}$').firstMatch(rest)?.start ?? rest.length;
    var from = 0;
    for (final cut in [..._joins(rest.substring(0, end)), end]) {
      yield (rest.substring(from, cut), (at + from) / n, (at + cut) / n);
      from = cut;
    }
  }

  /// Where print set close together was read as one word: "ALP124",
  /// "mmol/L(2.1-2.6)", "TEST-9685DOB:". Only at joins that mean one thing.
  /// "CA125" and "B12" are names, and stay whole.
  static List<int> _joins(String s) {
    final out = <int>{};
    if (RegExp(r'^([A-Za-z]{3,})\d').firstMatch(s) case final m? when labByName.containsKey(foldName(m[1]!)) || RegExp(r'^(?:collected|taken|drawn|born|seen)$', caseSensitive: false).hasMatch(m[1]!)) {
      out.add(m[1]!.length);
    }
    if (RegExp(r'[A-Za-z%\d](?=\(\d)').firstMatch(s) case final m?) out.add(m.end);
    if (RegExp(r'\d\)(?=[HL]{1,2}$)').firstMatch(s) case final m?) out.add(m.end);
    if (RegExp(r'\d(?=D\.?[O0]\.?B\.?:?$)').firstMatch(s) case final m?) out.add(m.end);
    return out.toList()..sort();
  }
}

/// A date as printed, and whether day and month could be the other way round.
typedef PrintedDate = ({DateTime date, bool hasTime, bool ambiguous});

const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
final _numeric = RegExp(r'(?<![\d.])(\d{1,2})\s?[/.-]\s?(\d{1,2})\s?[/.-]\s?(\d{4})(?!\d)');
final _iso = RegExp(r'(?<!\d)(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?!\d)');
final _named = RegExp(r'(?<!\d)(\d{1,2})[\s-]*([A-Za-z]{3})[a-z]*[\s,-]*(\d{4})(?!\d)');
final _time = RegExp(r'^\s*,?\s*(?:at\s*)?([01]?\d|2[0-3])[:.]([0-5]\d)(?!\d)');

/// true: some date on the page can only be day first. false: only month first. null: can't tell.
bool? dayFirst(String page) {
  bool? r;
  for (final m in _numeric.allMatches(page)) {
    final a = int.parse(m[1]!), b = int.parse(m[2]!);
    if (a > 12 && b <= 12) r = r == false ? null : true;
    if (b > 12 && a <= 12) r = r == true ? null : false;
  }
  return r;
}

/// The first date in [s]. Two-digit years are not read: 03/04/05 has no safe meaning.
PrintedDate? readDate(String s, {bool? dayFirst}) {
  s = s.replaceAll(RegExp(r'(?<![\d])0(?=ct)', caseSensitive: false), 'O'); // 14-0ct-1938
  s = s.replaceAllMapped(RegExp(r'(\d{4}|[-./]\d{2})(?=\d{2}:\d{2})'), (m) => '${m[1]} '); // 12.11.202602:10
  DateTime? real(int y, int m, int d) {
    final x = DateTime(y, m, d);
    return m >= 1 && m <= 12 && x.month == m && x.day == d && y >= 1890 && y <= 2200 ? x : null;
  }

  final hits = <(int, int, DateTime, bool)>[];
  if (_iso.firstMatch(s) case final m?) {
    if (real(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)) case final d?) hits.add((m.start, m.end, d, false));
  }
  if (_named.firstMatch(s) case final m?) {
    final mo = _months.indexOf(m[2]!.toLowerCase()) + 1;
    if (real(int.parse(m[3]!), mo, int.parse(m[1]!)) case final d?) hits.add((m.start, m.end, d, false));
  }
  if (_numeric.firstMatch(s) case final m?) {
    final a = int.parse(m[1]!), b = int.parse(m[2]!), y = int.parse(m[3]!);
    final either = a <= 12 && b <= 12 && a != b;
    final first = either ? dayFirst ?? true : a > 12 || a == b;
    if (first ? real(y, b, a) : real(y, a, b) case final d?) hits.add((m.start, m.end, d, either && dayFirst == null));
  }
  if (hits.isEmpty) return null;
  hits.sort((a, b) => a.$1.compareTo(b.$1));
  final (_, end, d, ambiguous) = hits.first;
  final t = _time.firstMatch(s.substring(end));
  return (date: t == null ? d : DateTime(d.year, d.month, d.day, int.parse(t[1]!), int.parse(t[2]!)), hasTime: t != null, ambiguous: ambiguous);
}

/// Something printed at the top of the sheet.
class Printed<T> {
  const Printed(this.value, this.raw, this.box, {this.unsure = false});
  final T value;
  final String raw;
  final Box box;
  final bool unsure;
}

/// Who and when, as the sheet says it.
class SheetHead {
  Printed<String>? name, mrn;
  Printed<PrintedDate>? dob, taken;

  /// A "reported" or "printed" time, found when no collection time was.
  Printed<PrintedDate>? reported;
}

final _labels = <String, RegExp>{
  'dob': RegExp(r'^(?:date\s*of\s*birth|d\.?\s?[o0]\.?\s?b\.?|born)(?:\s*[:.]+)?\s*', caseSensitive: false),
  'taken': RegExp(r'^(?:(?:specimen|sample|blood|date|time|date/time)\s*(?:of\s*)?)*(?:collected|collection|taken|drawn|sampled|seen)(?:\s*(?:on|at|date|time))*(?:\s*:)?\s*', caseSensitive: false),
  'reported': RegExp(r'^(?:date\s*)?(?:reported|printed|authorised|received|issued)(?:\s*(?:on|at|date|time))*(?:\s*:)?\s*', caseSensitive: false),
  'mrn': RegExp(r'^(?:(?:hospital|hosp|record|patient|medical\s*record|registration|reg|unit|lab)\.?\s*(?:no|number|id)\b\.?|m\.?r\.?n\.?\b|u\.?h\.?i\.?d\.?\b|id\s*(?:no|number)?\b\.?)(?:\s*:)?\s*', caseSensitive: false),
  'sex': RegExp(r'^(?:sex|gender)\b(?:\s*:)?\s*', caseSensitive: false),
  'name': RegExp(r'^(?:patient\s*name|name\s*of\s*patient|full\s*name|patient|pt|name)\b\.?(?:\s*:)?\s*', caseSensitive: false),
  // On a history sheet a bare "Date" is when it was written.
  'date': RegExp(r'^(?:date)\b(?:\s*:)?\s*', caseSensitive: false),
};

SheetHead readHead(Layout l) {
  final head = SheetHead();
  final order = dayFirst(l.lines.map((x) => x.text).join('\n'));

  /// Words from [i] on, up to the next label or a wide gap.
  (List<Word>, int) take(List<Word> w, int i, {double? from}) {
    final out = <Word>[];
    var k = i;
    for (; k < w.length; k++) {
      if (out.isNotEmpty && w[k].x0 - out.last.x1 > l.height * 2.2) break;
      if (out.isNotEmpty && _labelAt(w, k) != null) break;
      out.add(w[k]);
    }
    return (out, k);
  }

  void put(String kind, List<Word> v) {
    if (v.isEmpty) return;
    final raw = v.map((w) => w.text).join(' ').replaceAll(RegExp(r'^[:\s]+'), '');
    final box = Box.around(v.map((w) => w.box));
    final unsure = v.any((w) => w.run.confidence < .9 || w.run.pen > penLimit);
    switch (kind) {
      case 'name':
        // "Farah Example, Female": the name stops at the comma.
        final n = raw.split(',').first.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (head.name == null && RegExp(r"^[A-Za-zÀ-ÿ][A-Za-zÀ-ÿ'’. -]{2,}$").hasMatch(n)) head.name = Printed(n, raw, box, unsure: unsure);
      case 'mrn':
        final m = RegExp(r'[A-Za-z0-9][A-Za-z0-9/-]{3,}').allMatches(raw).where((m) => RegExp(r'\d').hasMatch(m[0]!)).firstOrNull;
        if (head.mrn == null && m != null) head.mrn = Printed(m[0]!, raw, box, unsure: unsure);
      case 'dob' || 'taken' || 'reported' || 'date':
        final d = readDate(raw, dayFirst: order);
        if (d == null) return;
        final p = Printed(d, raw, box, unsure: unsure);
        switch (kind) {
          case 'dob':
            head.dob ??= p;
          case 'reported':
            head.reported ??= p;
          default:
            head.taken ??= p;
        }
    }
  }

  for (final (n, line) in l.lines.indexed) {
    final w = line.words;
    for (var i = 0; i < w.length;) {
      final hit = _labelAt(w, i);
      if (hit == null) {
        i++;
        continue;
      }
      final (kind, len, rest) = hit;
      // "… not a real patient" is a sentence, not a label.
      final colon = w.sublist(i, min(w.length, i + len + 1)).any((x) => x.text.contains(':'));
      if (!colon && i > 0 && w[i].x0 - w[i - 1].x1 < l.height * .9) {
        i++;
        continue;
      }
      var (value, next) = take(w, i + len);
      if (rest != null) value = [rest, ...value]; // "Name:Asha"
      // The value is to the right of its label, unless that is another label: then it is underneath.
      final right = value.isNotEmpty && value.first.x0 - w[i + len - 1].x1 < l.height * 14;
      if (right && (i + len >= w.length || rest != null || _labelAt(w, i + len) == null)) {
        put(kind, value);
        i = max(next, i + len);
      } else {
        for (final below in l.lines.skip(n + 1).take(1)) {
          final at = below.words.indexWhere((b) => (b.x0 - w[i].x0).abs() < l.height * 1.5);
          if (at >= 0 && below.y - line.y < l.height * 2.5) put(kind, take(below.words, at).$1);
        }
        i += len;
      }
    }
  }
  return head;
}

/// A label starting at word [i]: its kind, how many words it covers, and
/// anything stuck to its end.
(String, int, Word?)? _labelAt(List<Word> w, int i) {
  for (var n = min(5, w.length - i); n >= 1; n--) {
    final s = [for (var k = i; k < i + n; k++) w[k].text].join(' ');
    for (final e in _labels.entries) {
      final m = e.value.firstMatch('$s ');
      if (m == null) continue;
      if (m.end >= s.length) return (e.key, n, null);
      // "DOB:19/04/1968" in one run
      if (n == 1 && s.contains(':') && m.end > s.indexOf(':')) {
        final f = m.end / s.length, x = w[i];
        final box = x.box.part(f, 1);
        return (e.key, 1, Word(x.run, s.substring(m.end), box, x.x0 + (x.x1 - x.x0) * f, x.x1, x.y));
      }
    }
  }
  return null;
}

/// Ink more coloured than this is taken for pen. Print measured below .06 on
/// the development sheets and blue pen above .2.
const penLimit = .12;

/// Letters less like the rest of the page than this weren't printed with it.
/// On the development sheets handwritten numbers scored up to .68, and nine in
/// ten printed ones over .8. A pen reached .75 on the third set, so it was moved
/// up from .72. Set to lose some print rather than pass a pen.
const printLimit = .8;

/// Whether a stretch of prose is in someone's hand, judged on its middle word:
/// one odd word can be a poor crop.
bool handwritten(Iterable<Word> words) {
  if (words.any((w) => w.run.pen > penLimit)) return true;
  final a = [for (final w in words) if (w.text.length > 1) ?w.run.alike]..sort();
  // Letters that can't be told apart, or compared with the rest of the page, prove nothing. Joined-up writing does that.
  return a.isEmpty || a[a.length ~/ 2] < .82;
}
