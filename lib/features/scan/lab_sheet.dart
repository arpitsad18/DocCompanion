import 'dart:math';

import '../../data/lab_names.dart';
import '../../data/labs.dart';
import 'layout.dart';
import 'ocr.dart';

/// Why a printed row isn't offered as it stands. Any one is enough to hold it back.
enum Doubt {
  noValue('No number here'),
  twoNumbers('More than one number here'),
  bound('Printed as a limit, not a value'),
  faint('Hard to read'),
  pen('Looks handwritten'),
  noUnit('No unit printed'),
  oddUnit('That unit doesn’t fit this test'),
  range('Doesn’t fit the printed range. Check the decimal point'),
  rangeUnit('The printed range doesn’t fit that unit'),
  decimal('A decimal point may be missing'),
  flag('The printed H or L doesn’t agree'),
  specimen('This sheet may not be a blood test'),
  twice('Printed more than once');

  const Doubt(this.text);
  final String text;
}

class LabRow {
  LabRow({required this.name, required this.box, this.test, this.raw = '', this.value, this.unit, this.low, this.high, this.flag, this.comment = '', Set<Doubt>? doubts})
      : doubts = doubts ?? {};

  /// As printed.
  final String name, raw, comment;
  final LabTest? test;

  /// The number in the printed unit.
  final double? value;
  final String? unit, flag;
  final double? low, high;

  /// Where the whole row is on the upright page.
  final Box box;
  final Set<Doubt> doubts;

  /// In the unit the app stores.
  double? get stored {
    final k = test == null || unit == null ? null : toStored(test!, unit!);
    return value == null || k == null ? null : value! * k;
  }

  /// May be offered for filing without anyone typing. Someone still checks it.
  bool get ready => test != null && stored != null && doubts.isEmpty;
}

class LabSheet {
  LabSheet(this.head, this.rows, this.others);
  final SheetHead head;
  final List<LabRow> rows;

  /// Rows that look like results for tests the app doesn't keep.
  final List<LabRow> others;
}

/// Below this the least certain character makes a number unusable.
const sureEnough = .9;

final _range = RegExp(r'[(\[]?\s*(\d+(?:[.,]\d+)?)\s*(?:[-–—~]|to)\s*(\d+(?:[.,]\d+)?)\s*[)\]]?');
final _oneSided = RegExp(r'[(\[]\s*[<>≤≥]\s*\d+(?:[.,]\d+)?\s*[)\]]');
final _number = RegExp(r'^[<>≤≥]?\d+(?:[.,]\d+)?$');
final _flag = RegExp(r'^[*(]*(HH|LL|H|L|High|Low|HIGH|LOW)[*)]*$');

LabSheet readLabSheet(PageText page) {
  final l = Layout(page);
  final rows = <LabRow>[], others = <LabRow>[];
  final all = l.lines.map((x) => x.text).join('\n');
  final notBlood = RegExp(r'\b(urine|csf|cerebrospinal|pleural|ascitic|synovial|stool)\b', caseSensitive: false).hasMatch(all);

  for (final (n, line) in l.lines.indexed) {
    final w = line.words;
    final starts = <(int, int, LabTest)>[];
    for (var i = 0; i < w.length; i++) {
      if (_nameAt(w, i, l.height) case (final len, final t)?) {
        starts.add((i, len, t));
        i += len - 1;
      }
    }
    if (starts.isEmpty) {
      others.addAll(_others(w, l));
      continue;
    }
    // Something before the first known name: two panels side by side, the left one unknown.
    if (starts.first.$1 > 0) {
      others.addAll(_others(w.sublist(0, starts.first.$1), l));
    }
    for (final (k, (i, len, t)) in starts.indexed) {
      var rest = w.sublist(i + len, k + 1 < starts.length ? starts[k + 1].$1 : w.length);
      // A different, unknown test further along the same line isn't part of this row.
      final cut = _secondPanel(rest, l);
      if (cut != null) {
        others.addAll(_others(rest.sublist(cut), l));
        rest = rest.sublist(0, cut);
      }
      final right = k + 1 < starts.length ? w[starts[k + 1].$1].x0 : (cut != null ? w[i + len + cut].x0 : double.infinity);
      // Some layouts put the reference range on the next line down.
      final below = n + 1 < l.lines.length && l.lines[n + 1].y - line.y < l.height * 2.2
          ? [for (final b in l.lines[n + 1].words) if (b.x0 > w[i].x0 - l.height && b.x0 < right - l.height) b]
          : const <Word>[];
      final ref = below.isNotEmpty && RegExp(r'^\(?(ref|normal|range)', caseSensitive: false).hasMatch(below.first.text) ? below : const <Word>[];
      final r = _row([for (var j = i; j < i + len; j++) w[j]], rest, ref, t, l);
      if (r == null) continue;
      if (notBlood) r.doubts.add(Doubt.specimen);
      rows.add(r);
    }
  }
  // The same test twice on one sheet: which one is right isn't ours to say.
  for (final r in rows) {
    if (rows.where((x) => x.test == r.test).length > 1) r.doubts.add(Doubt.twice);
  }
  return LabSheet(readHead(l), rows, others);
}

bool _wordy(String s) => RegExp(r'^[(]?[A-Za-zÀ-ÿ][A-Za-zÀ-ÿ/()-]+').hasMatch(s) && foldUnit(s) == null && !_flag.hasMatch(s);

/// A known test name starting at [i], as long as it stands on its own.
/// "Adjusted calcium" and "Albumin/creatinine ratio" are other tests.
(int, LabTest)? _nameAt(List<Word> w, int i, double h) {
  bool near(int a, int b) => w[b].x0 - w[a].x1 < h * .9;
  if (i > 0 && near(i - 1, i) && _wordy(w[i - 1].text)) return null;
  for (var n = min(4, w.length - i); n >= 1; n--) {
    var tight = true;
    for (var k = i; k < i + n - 1; k++) {
      tight &= near(k, k + 1);
    }
    if (!tight) continue;
    final t = labNamed([for (var k = i; k < i + n; k++) w[k].text].join(' '));
    if (t == null) continue;
    final after = i + n;
    if (after < w.length && near(after - 1, after) && _wordy(w[after].text)) return null;
    return (n, t);
  }
  return null;
}

/// Where, after a complete result, another name begins.
int? _secondPanel(List<Word> w, Layout l) {
  var number = false, unit = false;
  for (final (i, x) in w.indexed) {
    if (_number.hasMatch(x.text)) number = true;
    if (foldUnit(x.text) != null) unit = true;
    if (!number || i == 0 || !_wordy(x.text)) continue;
    final gap = x.x0 - w[i - 1].x1 > l.height * 1.5;
    if (gap && w.skip(i + 1).any((y) => _number.hasMatch(y.text))) return i;
    // Columns can nearly touch, so a finished result followed by a whole other one counts too.
    if (unit && (_flag.hasMatch(w[i - 1].text) || foldUnit(w[i - 1].text) != null) && _other(w.sublist(i), l) != null) return i;
  }
  return null;
}

/// As [_other], for a line that may hold two of them.
List<LabRow> _others(List<Word> w, Layout l) {
  final cut = _secondPanel(w, l);
  if (cut == null) return [?_other(w, l)];
  return [?_other(w.sublist(0, cut), l), ..._others(w.sublist(cut), l)];
}

/// A line that reads like a result for a test the app doesn't keep.
LabRow? _other(List<Word> w, Layout l) {
  var n = 0;
  while (n < w.length && (_wordy(w[n].text) || (n > 0 && RegExp(r'^[()%\w/-]+$').hasMatch(w[n].text) && !_number.hasMatch(w[n].text) && foldUnit(w[n].text) == null && !_flag.hasMatch(w[n].text)))) {
    n++;
  }
  // "WB.." and "C." are names the reader lost part of. They're listed too, so nobody thinks the row wasn't there.
  if (n == 0 && w.length > 1 && RegExp(r'^[A-Za-z]').hasMatch(w[0].text) && _number.hasMatch(w[1].text)) n = 1;
  if (n == 0 || n > 6) return null;
  final rest = w.skip(n).toList();
  final text = rest.map((x) => x.text).join(' ');
  final number = rest.where((x) => _number.hasMatch(x.text)).firstOrNull;
  // "White cell count Haemolysed 10^9/L" has no number, and still needs to be seen.
  if (!(_range.hasMatch(text) || rest.any((x) => foldUnit(x.text) != null || (number != null && RegExp(r'^\(.+\)$').hasMatch(x.text))))) return null;
  return LabRow(name: [for (final x in w.take(n)) x.text].join(' '), box: Box.around(w.map((x) => x.box)), raw: number?.text ?? '');
}

/// A narrow "1.9" can come back as "19" with nothing to say anything was lost,
/// so a whole number is only believed where whole numbers are usual.
bool _noPoint(String s, LabTest t, String? unit, List<Word> rest, List<Word> below) {
  if (RegExp(r'[.,]').hasMatch(s)) return false;
  if (RegExp(r'^[<>≤≥]?0\d').hasMatch(s)) return true;
  // The range is printed as finely as the result.
  if (_range.allMatches([...rest, ...below].map((w) => w.text).join(' ')).any((m) => RegExp(r'[.,]').hasMatch(m[0]!))) return true;
  return t.dp > 0 && unit == t.unit;
}

/// Tests that really do reach many times their upper limit.
const _soars = {'crp', 'trop', 'ddimer', 'ferr', 'pct', 'bnp', 'alt', 'ast', 'ggt', 'bili'};

double _num(String s) => double.parse(s.replaceAll(RegExp(r'[<>≤≥]'), '').replaceAll(',', '.'));

LabRow? _row(List<Word> name, List<Word> rest, List<Word> below, LabTest t, Layout l) {
  final doubts = <Doubt>{};
  // Ranges can be split over several runs, so match on the joined text and
  // remember which words were used.
  double? low, high;
  final used = <Word>{};
  void range(List<Word> words) {
    final starts = <int>[], s = StringBuffer();
    for (final w in words) {
      starts.add(s.length);
      s.write('${w.text} ');
    }
    final text = s.toString();
    for (final m in [..._range.allMatches(text), ..._oneSided.allMatches(text)]) {
      // Not the "9-1" inside something longer.
      for (final (i, w) in words.indexed) {
        if (starts[i] < m.end && starts[i] + w.text.length > m.start) used.add(w);
      }
      if (m.groupCount == 2 && low == null) {
        final a = _num(m[1]!), b = _num(m[2]!);
        if (a <= b) (low, high) = (a, b);
      }
    }
  }

  range(rest);
  if (low == null && below.isNotEmpty) range(below);

  String? unit, flag;
  final numbers = <Word>[], words = <String>[];
  final left = [for (final w in rest) if (!used.contains(w)) w];
  for (final (i, w) in left.indexed) {
    var s = w.text;
    // "Calcium (mmol/L)   2.20"
    if (RegExp(r'^\((.+)\)$').firstMatch(s) case final m? when foldUnit(m[1]!) != null) s = m[1]!;
    final stuck = RegExp(r'^([<>≤≥]?\d+(?:[.,]\d+)?)([A-Za-zµμ%].*)$').firstMatch(s);
    if (stuck != null && foldUnit(stuck[2]!) != null) {
      numbers.add(Word(w.run, stuck[1]!, w.box, w.x0, w.x1, w.y));
      unit ??= foldUnit(stuck[2]!);
      continue;
    }
    final two = i + 1 < left.length ? foldUnit('$s ${left[i + 1].text}') : null;
    if (two != null && unit == null) {
      unit = two;
      continue;
    }
    if (foldUnit(s) case final u? when unit == null || u == unit) {
      unit = u;
    } else if (_flag.firstMatch(s) case final m?) {
      flag ??= m[1]![0].toUpperCase();
    } else if (_number.hasMatch(s)) {
      numbers.add(w);
    } else if (RegExp(r'[A-Za-z0-9]').hasMatch(s)) {
      words.add(s);
    }
  }
  if (numbers.isEmpty && words.isEmpty && unit == null && low == null) return null; // a heading, or a mention in passing

  double? value;
  final raw = numbers.map((w) => w.text).join('  ');
  if (numbers.isEmpty) {
    doubts.add(Doubt.noValue);
  } else if (numbers.length > 1) {
    doubts.add(Doubt.twoNumbers);
  } else {
    final w = numbers.single;
    if (RegExp(r'^[<>≤≥]').hasMatch(w.text)) {
      doubts.add(Doubt.bound);
    } else if (RegExp(r'^\d{1,3},\d{3}$').hasMatch(w.text)) {
      doubts.add(Doubt.faint); // 1,250: a thousand or a decimal?
    } else {
      value = _num(w.text);
    }
    if (_noPoint(w.text, t, unit, rest, below)) doubts.add(Doubt.decimal);
    if (w.run.confidence < sureEnough || !w.run.agrees) doubts.add(Doubt.faint);
    if ((w.run.alike ?? 0) < printLimit) doubts.add(Doubt.pen); // nothing to compare with proves nothing
  }
  // Words where a number should be, or beside it, usually say why not to trust it.
  if (words.isNotEmpty) doubts.add(Doubt.noValue);
  if (rest.any((w) => w.run.pen > penLimit)) doubts.add(Doubt.pen);

  if (unit == null) {
    if (t.unit.isNotEmpty) {
      doubts.add(Doubt.noUnit);
    } else {
      unit = '';
    }
  }
  // Printed as urea nitrogen, mg/dL has only one meaning.
  if (unit == 'mg/dL' && t.key == 'urea' && RegExp('nitrogen|bun', caseSensitive: false).hasMatch(name.map((w) => w.text).join(' '))) unit = 'mg/dL BUN';
  final k = unit == null ? null : (t.unit.isEmpty ? 1.0 : toStored(t, unit));
  if (unit != null && k == null) doubts.add(Doubt.oddUnit);

  if (value != null && high != null && high! > 0) {
    if ((value > high! * 12 && !_soars.contains(t.key)) || (low! > 0 && value < low! / 12)) doubts.add(Doubt.range);
    final expect = value > high! ? 'H' : value < low! ? 'L' : null;
    // A missing mark proves nothing: plenty of laboratories don't print one.
    if (flag != null && flag != expect) doubts.add(Doubt.flag);
  }
  if (k != null && high != null && high! > 0) {
    final ratio = high! * k / t.high;
    if (ratio > 2.5 || ratio < .4) doubts.add(Doubt.rangeUnit);
  }
  return LabRow(
    name: name.map((w) => w.text).join(' '),
    box: Box.around([...name, ...rest].map((w) => w.box)),
    test: t,
    raw: raw,
    value: value,
    unit: unit,
    low: low,
    high: high,
    flag: flag,
    comment: words.join(' '),
    doubts: doubts,
  );
}
