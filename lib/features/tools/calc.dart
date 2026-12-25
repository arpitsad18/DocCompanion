import 'dart:math';

/// The calculator engine. A calculator is data: inputs, a pure function from
/// answers to a result, and where it comes from. Pure, so every one is tested
/// against worked values in test/calculators_test.dart.
enum Level { info, ok, warn, danger }

sealed class In {
  const In(this.key, this.label, {this.hint});
  final String key, label;
  final String? hint;
}

/// A measured value. [factor] converts [unit] (the base) into [si].
class Num extends In {
  const Num(super.key, super.label, this.unit,
      {this.si, this.factor = 1, this.min, this.max, this.initial, this.optional = false, this.lab, super.hint, this.preferSi = false});
  final String unit;
  final String? si;
  final double factor;

  /// Plausible limits in [unit]: outside them the page asks "is that right?".
  final double? min, max;
  final double? initial;
  final bool optional;

  /// Key in the results table that can fill this in.
  final String? lab;

  /// Shown in [si] whatever the units setting (e.g. cm for height).
  final bool preferSi;
}

class Pick extends In {
  const Pick(super.key, super.label, this.options, {this.initial, super.hint});

  /// Label to points (or to an arbitrary code the calculator reads).
  final Map<String, num> options;
  final num? initial;
}

class Tick extends In {
  const Tick(super.key, super.label, [this.points = 1]) : super();
  final num points;
}

/// A calendar date.
class Day extends In {
  const Day(super.key, super.label, {super.hint});
}

class Res {
  const Res(this.value, {this.unit = '', this.band, this.level = Level.info, this.lines = const []});
  final String value, unit;
  final String? band;
  final Level level;
  final List<String> lines;

  String get text => [
        '$value${unit.isEmpty ? '' : ' $unit'}${band == null ? '' : ' ($band)'}',
        ...lines,
      ].join('\n');
}

/// Answers, in base units.
class V {
  V(this.m);
  final Map<String, Object?> m;
  double n(String k) => (m[k] as num).toDouble();
  double? opt(String k) => (m[k] as num?)?.toDouble();
  bool on(String k) => m[k] == true;
  num pick(String k) => m[k] as num;
  DateTime day(String k) => m[k] as DateTime;
  bool get female => m['sex'] == 1;
  double get age => n('age');
}

class Calc {
  const Calc(this.id, this.name, this.group, this.about, this.inputs, this.run, this.source, {this.keywords = '', this.caution});
  final String id, name, group, about, source, keywords;
  final List<In> inputs;
  final Res Function(V v) run;
  final String? caution;

  /// How many required answers are still missing.
  int missing(Map<String, Object?> a) => inputs
      .where((i) => switch (i) { Tick _ => false, Num(:final optional) => !optional && a[i.key] == null, _ => a[i.key] == null })
      .length;

  Map<String, Object?> get initial => {
        for (final i in inputs)
          if (i case Num(:final initial?)) i.key: initial else if (i case Pick(:final initial?)) i.key: initial,
      };
}

typedef Band = (num min, String label, Level level, String? advice);

/// A points score: adds ticks and picks, then looks the total up in [bands]
/// (ascending by minimum).
Calc score(String id, String name, String group, String about, List<In> inputs, List<Band> bands, String source,
        {String keywords = '', String? caution, int? outOf, List<String> Function(V v, num total)? extra}) =>
    Calc(id, name, group, about, inputs, (v) {
      final total = sumPoints(inputs, v);
      final b = bands.lastWhere((b) => total >= b.$1, orElse: () => bands.first);
      return Res(fmt(total), unit: outOf == null ? 'points' : 'of $outOf', band: b.$2, level: b.$3, lines: [?b.$4, ...?extra?.call(v, total)]);
    }, source, keywords: keywords, caution: caution);

num sumPoints(List<In> inputs, V v) {
  num t = 0;
  for (final i in inputs) {
    switch (i) {
      case Tick(:final points):
        if (v.on(i.key)) t += points;
      case Pick():
        t += v.pick(i.key);
      default:
    }
  }
  return t;
}

/// Trims to [dp] places without trailing zeros.
String fmt(num v, [int dp = 1]) {
  if (v.isNaN || v.isInfinite) return '–';
  final s = v.toStringAsFixed(dp);
  final t = s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  return t == '-0' ? '0' : t;
}

/// Rounds before a cut-off is applied. Without it 1.4 − 1.1 is 0.2999…, which
/// is not "at least 0.3", and a value typed in SI units can miss its own limit.
double rnd(num v, [int dp = 4]) => v.isFinite ? double.parse(v.toStringAsFixed(dp)) : v.toDouble();

double ln(num x) => log(x);
double log10(num x) => log(x) / ln10;
