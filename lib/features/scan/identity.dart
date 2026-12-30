import '../../data/lab_names.dart' show within1;
import '../../data/models.dart';

/// How something on the sheet compares with the chart.
enum Same { yes, maybe, no, unknown }

const _titles = {'mr', 'mrs', 'ms', 'miss', 'dr', 'prof', 'master', 'baby', 'smt', 'shri', 'sri', 'kum'};
List<String> _tokens(String s) => [
      for (final t in s.toLowerCase().replaceAll(RegExp(r"['’`]"), '').split(RegExp(r'[^a-zà-ÿ]+')))
        if (t.isNotEmpty && !_titles.contains(t)) t
    ];

/// Word order and titles don't matter. Initials, a missing name or one odd
/// letter make it a "maybe", which a person has to settle.
Same sameName(String? sheet, String? chart) {
  if (sheet == null || chart == null) return Same.unknown;
  final a = _tokens(sheet), b = _tokens(chart);
  if (a.isEmpty || b.isEmpty) return Same.unknown;
  if (a.length == b.length && ({...a}..removeAll(b)).isEmpty && ({...b}..removeAll(a)).isEmpty) return Same.yes;
  bool near(String x, String y) => x == y || x.length == 1 && y.startsWith(x) || y.length == 1 && x.startsWith(y) || x.length > 4 && within1(x, y);
  final (few, many) = a.length <= b.length ? (a, [...b]) : (b, [...a]);
  var whole = 0;
  for (final x in few) {
    final i = many.indexWhere((y) => near(x, y));
    if (i < 0) return Same.no;
    if (x.length > 1 && many[i].length > 1) whole++;
    many.removeAt(i);
  }
  return whole > 0 || few.every((x) => x.length == 1) ? Same.maybe : Same.no;
}

String foldMrn(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
Same sameMrn(String? sheet, String? chart) => sheet == null || chart == null || foldMrn(sheet).isEmpty || foldMrn(chart).isEmpty ? Same.unknown : (foldMrn(sheet) == foldMrn(chart) ? Same.yes : Same.no);

Same sameDob(DateTime? sheet, String? chart) {
  final c = chart == null ? null : DateTime.tryParse(chart);
  return sheet == null || c == null ? Same.unknown : (sheet.year == c.year && sheet.month == c.month && sheet.day == c.day ? Same.yes : Same.no);
}

/// What the sheet says about whose it is.
class Whose {
  const Whose({this.name, this.mrn, this.dob});
  final String? name, mrn;
  final DateTime? dob;
}

enum Verdict {
  /// Two things agree and nothing disagrees.
  match,

  /// Not enough to be sure either way. A person has to say so.
  ask,

  /// Something disagrees. Nothing can be saved to this patient.
  differs,
}

typedef Compared = ({Same name, Same mrn, Same dob, Verdict verdict});

Compared compareWith(Patient p, Whose w) {
  final n = sameName(w.name, p.name), m = sameMrn(w.mrn, p.mrn), d = sameDob(w.dob, p.dob);
  final all = [n, m, d];
  final v = all.contains(Same.no)
      ? Verdict.differs
      : all.where((x) => x == Same.yes).length >= 2
          ? Verdict.match
          : Verdict.ask;
  return (name: n, mrn: m, dob: d, verdict: v);
}

/// The one patient this sheet fits, or null when none or several do.
Patient? whose(Iterable<Patient> all, Whose w) {
  final fits = [for (final p in all) if (compareWith(p, w).verdict == Verdict.match) p];
  if (fits.length == 1) return fits.single;
  return null;
}
