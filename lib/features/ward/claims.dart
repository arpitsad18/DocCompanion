import '../../data/lab_names.dart';
import '../../data/labs.dart';
import 'ward_model.dart';

/// A result quoted in someone's words.
class LabClaim {
  const LabClaim(this.test, this.value, this.decimals, this.unit, this.current, this.quote, [this.parts = const []]);
  final LabTest test;
  final double value;
  final int decimals;

  /// Folded unit, or null when none was written.
  final String? unit;

  /// Said to be how things are now, rather than "was" or "from".
  final bool current;
  final String quote;

  /// The words that made it: the test, the number and the unit, and nothing
  /// said about them ("stable", "normal", "rising").
  final List<String> parts;
}

final _num = RegExp(r'^[~≈]?(\d+(?:\.\d+)?)(.*)$');
const _arrow = {'→', '->', '-->', '=>', 'to', 'then', '>'};
const _link = {
  'is', 'was', 'of', 'now', 'up', 'down', 'to', '=', ':', 'today', 'still', 'has', 'gone', 'risen', 'fallen', 'come', 'came', 'back', 'level', 'count', //
  'latest', 'last', 'result', 'this', 'morning', 'evening', 'tonight', 'rose', 'fell', 'stable', 'steady', 'improving', 'worsening', 'better', 'worse', 'dropped', 'climbed', 'currently', 'from', 'only', 'about', 'around', 'and', 'being', 'low', 'high', 'raised', 'normal', 'yesterday', 'initially', 'earlier', 'peaked', 'admission', 'on', 'at', 'as', 'reads', 'reading', 'reported', 'measured', 'comes', 'went', 'sitting', //
  'rising', 'climbing', 'increasing', 'higher', 'falling', 'dropping', 'decreasing', 'lower', 'coming', 'going', 'then',
};
const _past = {'was', 'from', 'yesterday', 'initially', 'earlier', 'peaked', 'admission', 'previously', 'had'};
const _before = {'was', 'from', 'previously', 'previous', 'prev', 'before', 'yesterday', 'earlier', 'last', 'time'};
const _maybe = {'if', 'above', 'over', 'below', 'under', 'target', 'aim', 'until', 'when', 'unless', 'keep', 'once', 'less', 'more', 'than', '<', '>', '≥', '≤', 'should', 'exceeds', 'drops', 'falls', 'rises'};

/// "2.0 (H)" is a high INR, not two hours.
const _marks = {'H', 'HH', 'L', 'LL'};

/// Finds "K+ 5.9", "creatinine 2.1 → 2.6 mg/dL", "Hb was 9.1 yesterday".
/// Targets, conditions, doses and times are not results and are passed over.
List<LabClaim> labClaims(String text) {
  final out = <LabClaim>[];
  // A full stop between digits is a decimal point, anywhere else it ends a sentence.
  for (final clause in text.split(RegExp(r'[;\n!?]|\.(?!\d)'))) {
    final w = clause
        .replaceAll(RegExp(r'(→|->|=>)'), ' → ')
        .replaceAll(RegExp(r'[()\[\],]'), ' ')
        .replaceAllMapped(RegExp(r'(?<=[A-Za-z+])([:=])'), (m) => ' ${m[1]} ')
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    var i = 0, taken = 0;
    while (i < w.length) {
      LabTest? t;
      var n = 3;
      for (; n >= 1; n--) {
        if (i + n <= w.length && (t = labWord(w.sublist(i, i + n).join(' ')) ?? _spoken[w.sublist(i, i + n).join(' ')]) != null) break;
      }
      if (t == null) {
        i++;
        continue;
      }
      final before = w.sublist(i < 3 ? 0 : i - 3, i).map((s) => s.toLowerCase());
      var k = i + n;
      i = k;
      if (before.any(_maybe.contains)) continue;
      {
        // "33 mmol/L is the newest bicarbonate", "5.9 for the K".
        var j = i - n - 1, links = 0, tie = false;
        while (j >= 0 && links < 5 && _reverse.contains(w[j].toLowerCase())) {
          tie |= const {'for', 'is', 'was'}.contains(w[j].toLowerCase());
          j--;
          links++;
        }
        for (var from = j; tie && from >= 0 && from > j - 3; from--) {
          final v = from < taken ? null : _value(w, from);
          if (v == null || v.$4 != j + 1) continue;
          if (w.sublist(from < 3 ? 0 : from - 3, from).any((x) => _maybe.contains(x.toLowerCase()))) break;
          out.add(LabClaim(t, v.$1, v.$2, v.$3, !w.sublist(j + 1, i - n).any((x) => x.toLowerCase() == 'was'), w.sublist(from, i).join(' '), [...w.sublist(from, j + 1), ...w.sublist(i - n, i)]));
          i = taken = _earlier(w, i, t, v.$3, out);
          break;
        }
        if (taken >= i) continue;
      }
      var past = false, steps = 0;
      while (k < w.length && steps < 6 && _link.contains(w[k].toLowerCase())) {
        past |= _past.contains(w[k].toLowerCase());
        k++;
        steps++;
      }
      final k0 = k, chain = <(double, int, String?, int)>[];
      while (k < w.length) {
        final v = _value(w, k);
        if (v == null) break;
        chain.add(v);
        k = v.$4;
        if (k < w.length && _arrow.contains(w[k].toLowerCase()) && k + 1 < w.length && _num.hasMatch(w[k + 1])) {
          k++;
        } else {
          break;
        }
      }
      if (chain.isEmpty) continue;
      final later = w.sublist(k, k + 2 > w.length ? w.length : k + 2).map((s) => s.toLowerCase());
      // "5.9, yesterday 5.4": the day belongs to the second number.
      final more = <LabClaim>[], end = past && chain.length == 1 ? k : _earlier(w, k, t, chain.last.$3, more);
      past |= more.isEmpty && later.any((s) => const {'yesterday', 'initially', 'earlier', 'admission', 'previously'}.contains(s)) || (more.isEmpty && later.length == 2 && later.first == 'last' && later.last == 'time');
      final from = i - n;
      for (final (j, c) in chain.indexed) {
        // One unit at the end of a chain covers the whole chain.
        final unit = c.$3 ?? chain.last.$3;
        final start = j == 0 ? k0 : chain[j - 1].$4;
        out.add(LabClaim(t, c.$1, c.$2, unit, j == chain.length - 1 && !(past && chain.length == 1), w.sublist(from, c.$4).join(' '), [if (j == 0) ...w.sublist(from, i), ...w.sublist(start, c.$4).where((x) => !_arrow.contains(x.toLowerCase()))]));
      }
      out.addAll(more);
      taken = i = end;
    }
  }
  return out;
}

/// Said for one test when a number comes with it, but too loose to file a printed
/// report by, or to count as naming the test: "Ca" may be cancer.
final _spoken = {
  for (final (k, l) in const [('ca', ['Ca']), ('mg', ['Mg', 'mag']), ('trop', ['Trop', 'trop', 'Trop T', 'trop T']), ('wbc', ['White count', 'white count'])])
    for (final s in l) s: labByKey[k]!
};

const _reverse = {'the', 'is', 'was', 'for', 'a', 'of', 'newest', 'latest', 'last', 'new', 'current', 'this', 'today', "today's", 'today’s', 'most', 'recent', 'her', 'his', 'their'};

/// A number at [k], with the unit after it and where it ends. Null for doses,
/// times and ranges.
(double, int, String?, int)? _value(List<String> w, int k) {
  final m = _num.firstMatch(w[k]);
  if (m == null) return null;
  final rest = m[2]!;
  var used = 1;
  String? unit;
  if (rest.isNotEmpty) {
    unit = foldUnit(rest);
    if (unit == null) return null; // 18:00, 2-3, 40mmol, 6pm, 5th
  } else if (k + 1 < w.length) {
    final next = w[k + 1], u = foldUnit(next);
    final two = k + 2 < w.length ? foldUnit('$next ${w[k + 2]}') : null;
    if (two != null) {
      unit = two;
      used = 3;
    } else if (u != null) {
      unit = u;
      used = 2;
    } else if (!_marks.contains(next) && RegExp(r'^(mmol|mg|g|ml|mls|units?|u|am|pm|h|hrs?|hours?|days?|min|mins|weeks?|x|times|bags?|doses?|-|–|/)$', caseSensitive: false).hasMatch(next)) {
      return null; // a dose, a time or a range
    }
  }
  return (double.parse(m[1]!), m[1]!.contains('.') ? m[1]!.split('.')[1].length : 0, unit, k + used);
}

/// "…, was 5.4", "(prev 5.4)", "5.4 yesterday": the value before, said after
/// the one now. Returns where reading should go on.
int _earlier(List<String> w, int k, LabTest t, String? unit, List<LabClaim> out) {
  var j = k, before = false;
  while (j < w.length && j < k + 4 && _before.contains(w[j].toLowerCase())) {
    before = true;
    j++;
  }
  if (j >= w.length) return k;
  final v = _value(w, j);
  // "Previous 3 admissions" counts something else.
  if (v != null && v.$4 < w.length && RegExp(r'^[a-z]{4,}$').hasMatch(w[v.$4]) && !_before.contains(w[v.$4]) && !_link.contains(w[v.$4])) return k;
  if (v == null || !(before || v.$4 < w.length && _before.contains(w[v.$4].toLowerCase()))) return k;
  out.add(LabClaim(t, v.$1, v.$2, v.$3 ?? unit, false, '${w[j]} before', w.sublist(j, v.$4)));
  return v.$4;
}

/// Whether a test is named at all, even where no result could be made out.
bool namesTest(String text, String key) {
  final w = text.replaceAll(RegExp(r'[()\[\],:=.;]'), ' ').split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  for (var i = 0; i < w.length; i++) {
    for (var n = 3; n >= 1; n--) {
      if (i + n <= w.length && labWord(w.sublist(i, i + n).join(' '))?.key == key) return true;
    }
  }
  return false;
}

/// Whether a stored value would be written as this claim, in the unit it gives
/// (or either unit when it gives none), to as many places as it gives.
bool agrees(LabClaim c, double stored) => _in(c, stored, c.unit);

bool _in(LabClaim c, double stored, String? unit) {
  final t = c.test;
  final all = unit == null ? [1.0, if (t.si != null) 1 / t.factor] : [?toStored(t, unit)];
  return all.any((k) {
    final shown = stored / k, slack = .5 * _pow10(-c.decimals);
    // Written with fewer places than the lab gives: rounding either way is fair.
    return (shown - c.value).abs() <= slack + 1e-9;
  });
}

/// The number is right but the unit isn't.
bool wrongUnit(LabClaim c, double stored) => c.unit != null && !_in(c, stored, c.unit) && _in(c, stored, null);

double _pow10(int n) {
  var r = 1.0;
  for (var i = 0; i < n.abs(); i++) {
    r *= 10;
  }
  return n < 0 ? 1 / r : r;
}
