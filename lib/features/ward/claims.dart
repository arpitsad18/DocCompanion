import '../../data/lab_names.dart';
import '../../data/labs.dart';
import 'ward_model.dart';

/// A result quoted in someone's words.
class LabClaim {
  const LabClaim(this.test, this.value, this.decimals, this.unit, this.current, this.quote);
  final LabTest test;
  final double value;
  final int decimals;

  /// Folded unit, or null when none was written.
  final String? unit;

  /// Said to be how things are now, rather than "was" or "from".
  final bool current;
  final String quote;
}

final _num = RegExp(r'^[~≈]?(\d+(?:\.\d+)?)(.*)$');
const _arrow = {'→', '->', '-->', '=>', 'to', 'then', '>'};
const _link = {
  'is', 'was', 'of', 'now', 'up', 'down', 'to', '=', ':', 'today', 'still', 'has', 'gone', 'risen', 'fallen', 'come', 'came', 'back', 'level', 'count', //
  'latest', 'last', 'result', 'this', 'morning', 'evening', 'tonight', 'rose', 'fell', 'stable', 'steady', 'improving', 'worsening', 'better', 'worse', 'dropped', 'climbed', 'currently', 'from', 'only', 'about', 'around', 'and', 'being', 'low', 'high', 'raised', 'normal', 'yesterday', 'initially', 'earlier', 'peaked', 'admission', 'on', 'at', 'as', 'reads', 'reading', 'reported', 'measured', 'comes', 'went', 'sitting',
};
const _past = {'was', 'from', 'yesterday', 'initially', 'earlier', 'peaked', 'admission', 'previously', 'had'};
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
    var i = 0;
    while (i < w.length) {
      LabTest? t;
      var n = 3;
      for (; n >= 1; n--) {
        if (i + n <= w.length && (t = labWord(w.sublist(i, i + n).join(' '))) != null) break;
      }
      if (t == null) {
        i++;
        continue;
      }
      final before = w.sublist(i < 3 ? 0 : i - 3, i).map((s) => s.toLowerCase());
      var k = i + n;
      i = k;
      if (before.any(_maybe.contains)) continue;
      var past = false, steps = 0;
      while (k < w.length && steps < 6 && _link.contains(w[k].toLowerCase())) {
        past |= _past.contains(w[k].toLowerCase());
        k++;
        steps++;
      }
      final chain = <(double, int, String?, int)>[];
      while (k < w.length) {
        final m = _num.firstMatch(w[k]);
        if (m == null) break;
        var rest = m[2]!, used = 1;
        String? unit;
        if (rest.isNotEmpty) {
          unit = foldUnit(rest);
          if (unit == null) break; // 18:00, 2-3, 40mmol, 6pm, 5th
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
            break; // a dose, a time or a range
          }
        }
        chain.add((double.parse(m[1]!), m[1]!.contains('.') ? m[1]!.split('.')[1].length : 0, unit, k + used));
        k += used;
        if (k < w.length && _arrow.contains(w[k].toLowerCase()) && k + 1 < w.length && _num.hasMatch(w[k + 1])) {
          k++;
        } else {
          break;
        }
      }
      if (chain.isEmpty) continue;
      final later = w.sublist(k, k + 2 > w.length ? w.length : k + 2).map((s) => s.toLowerCase());
      past |= later.any((s) => const {'yesterday', 'initially', 'earlier', 'admission', 'previously'}.contains(s)) || (later.length == 2 && later.first == 'last' && later.last == 'time');
      final from = i - n;
      for (final (j, c) in chain.indexed) {
        // One unit at the end of a chain covers the whole chain.
        final unit = c.$3 ?? chain.last.$3;
        out.add(LabClaim(t, c.$1, c.$2, unit, j == chain.length - 1 && !(past && chain.length == 1), w.sublist(from, c.$4).join(' ')));
      }
      i = k;
    }
  }
  return out;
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
