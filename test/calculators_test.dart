// Worked values for the calculators. Expected numbers were worked out from the
// published formula or table, not by running the code.
import 'dart:math';

import 'package:doc_companion/features/tools/calc.dart';
import 'package:doc_companion/features/tools/calculators.dart';
import 'package:doc_companion/features/tools/sheets.dart';
import 'package:doc_companion/features/tools/tools.dart';
import 'package:flutter_test/flutter_test.dart';

Res run(String id, Map<String, Object?> a) {
  final c = calcById[id]!;
  final all = {...c.initial, ...a};
  expect(c.missing(all), 0, reason: '$id is missing an answer');
  for (final k in a.keys) {
    expect(c.inputs.any((i) => i.key == k), true, reason: '$id has no input "$k"');
  }
  return c.run(V(all));
}

String val(String id, Map<String, Object?> a) => run(id, a).value;
String all(String id, Map<String, Object?> a) => run(id, a).text;

void main() {
  test('every calculator is well formed', () {
    expect(calcById.length, calculators.length, reason: 'ids must be unique');
    for (final c in calculators) {
      expect(calcGroups, contains(c.group), reason: c.id);
      expect(c.source, isNotEmpty, reason: c.id);
      expect(c.inputs.map((i) => i.key).toSet().length, c.inputs.length, reason: '${c.id} repeats a key');
    }
    for (final g in calcGroups) {
      expect(calculators.any((c) => c.group == g), true, reason: g);
    }
  });

  test('nothing throws at the edges of its plausible range', () {
    for (final c in calculators) {
      for (final low in [true, false]) {
        final a = <String, Object?>{
          for (final i in c.inputs)
            i.key: switch (i) {
              Num(:final min, :final max) => low ? min : max,
              Pick(:final options) => low ? options.values.first : options.values.last,
              Tick() => !low,
              Day() => DateTime(2024, 1, low ? 1 : 31),
            }
        };
        final r = c.run(V(a));
        expect(r.value, isNot(contains('NaN')), reason: c.id);
        expect(r.text, isNot(contains('Infinity')), reason: c.id);
      }
    }
  });

  test('shock index', () {
    expect(run('shock', {'hr': 70.0, 'sbp': 100.0}).band, 'Usual range');
    expect(run('shock', {'hr': 85.0, 'sbp': 100.0}).band, 'Raised');
    expect(all('shock', {'hr': 120.0, 'sbp': 100.0}), allOf(contains('1.2'), contains('High')));
  });

  test('Wells DVT: 2 or more is likely, another likely diagnosis takes off 2', () {
    expect(run('wellsdvt', {'calf': true}).band, 'DVT unlikely');
    expect(run('wellsdvt', {'calf': true, 'pit': true}).band, 'DVT likely');
    expect(run('wellsdvt', {'calf': true, 'pit': true, 'alt': true}).value, '0');
    expect(run('wellsdvt', {'calf': true, 'pit': true, 'ca': true, 'alt': true}).band, 'DVT unlikely');
  });

  test('Centor with McIsaac age points', () {
    final all4 = {'ex': true, 'ln': true, 'fe': true, 'co': true};
    expect(run('centor', {'age': 1, ...all4}).value, '5');
    expect(run('centor', {'age': 0, ...all4}).band, 'High');
    expect(run('centor', {'age': -1, ...all4}).band, 'Higher');
    expect(run('centor', {'age': 0, 'ex': true, 'co': true}).band, 'Intermediate');
    expect(run('centor', {'age': -1}).value, '-1');
  });

  test('Canadian CT head: any high-risk sign outranks both medium ones', () {
    expect(run('cthead', {}).band, contains('not needed'));
    expect(run('cthead', {'am': true, 'm': true}).band, contains('medium'));
    expect(run('cthead', {'v': true}).band, contains('high'));
  });

  test('score maxima match the published totals', () {
    const top = {
      'chads': 9, 'hasbled': 9, 'heart': 10, 'timi': 7, 'rcri': 6, 'perc': 8, 'qsofa': 3, 'sirs': 4, 'sofa': 24, 'curb': 5, 'stopbang': 8, 'gcs': 15, //
      'nihss': 42, 'abcd2': 7, 'cp': 15, 'bisap': 5, 'alvarado': 10, 'bishop': 13, 'apgar': 10, 'phq9': 27, 'gad7': 21, 'auditc': 12, 'cage': 4, 'wellspe': 12.5,
    };
    for (final MapEntry(key: id, value: want) in top.entries) {
      final c = calcById[id]!;
      final a = {
        for (final i in c.inputs)
          i.key: switch (i) { Pick(:final options) => options.values.fold<num>(0, max), Tick(:final points) => points > 0, _ => null }
      };
      expect(sumPoints(c.inputs, V(a)), want, reason: id);
    }
  });

  group('body', () {
    test('BMI', () => expect(val('bmi', {'ht': 170.0, 'wt': 70.0}), '24.2')); // 70 / 2.89
    test('BSA', () => expect(val('bsa', {'ht': 170.0, 'wt': 70.0}), '1.82')); // sqrt(3.3056)
    test('ideal weight', () {
      expect(val('ibw', {'sex': 0, 'ht': 175.0}), '70.6'); // 50 + .91 × 22.6
      expect(val('ibw', {'sex': 1, 'ht': 160.0}), '52.4'); // 45.5 + .91 × 7.6
      expect(all('ibw', {'sex': 0, 'ht': 175.0, 'wt': 100.0}), contains('Adjusted weight: 82.3 kg'));
      expect(all('ibw', {'sex': 0, 'ht': 175.0}), contains('6 mL/kg: 423 mL'));
    });
    test('maintenance', () {
      expect(val('maint', {'wt': 8.0}), '32');
      expect(val('maint', {'wt': 15.0}), '50');
      expect(val('maint', {'wt': 25.0}), '65');
      expect(all('maint', {'wt': 25.0}), contains('1600 mL a day'));
    });
    test('infusion', () {
      // 0.1 μg/kg/min × 70 kg = 7 μg/min = 420 μg/h; 4 mg in 50 mL = 80 μg/mL.
      expect(val('infusion', {'dose': .1, 'wt': 70.0, 'drug': 4.0, 'vol': 50.0}), '5.25');
    });
    test('drip', () => expect(val('drip', {'vol': 1000.0, 'hrs': 8.0}), '42')); // 1000 × 20 / 480
    test('Parkland', () {
      final r = run('parkland', {'wt': 70.0, 'tbsa': 30.0, 'since': 2.0});
      expect(r.value, '8400');
      expect(r.text, contains('4200 mL by 8 h after the burn, so 700 mL/h from now'));
      expect(r.text, contains('Second half: 263 mL/h')); // 262.5
    });
    test('steroids', () {
      expect(val('steroid', {'from': .75, 'dose': 6.0}), '40'); // dexamethasone 6 mg ≈ prednisolone 40 mg
      expect(all('steroid', {'from': 5, 'dose': 40.0}), contains('Hydrocortisone 160 mg'));
    });
    test('opioids', () => expect(val('ome', {'drug': 2.4, 'dose': 25.0}), '60')); // fentanyl 25 μg/h
  });

  group('kidney', () {
    test('eGFR 2021', () {
      expect(val('egfr', {'sex': 0, 'age': 50.0, 'cr': 1.0}), '92');
      expect(val('egfr', {'sex': 1, 'age': 50.0, 'cr': 1.0}), '69');
      expect(run('egfr', {'sex': 0, 'age': 70.0, 'cr': 2.5}).band, 'G4'); // 27
    });
    test('Cockcroft–Gault', () {
      expect(val('cg', {'sex': 0, 'age': 60.0, 'wt': 72.0, 'cr': 1.0}), '80');
      expect(val('cg', {'sex': 1, 'age': 60.0, 'wt': 72.0, 'cr': 1.0}), '68');
    });
    test('AKI stages', () {
      String s(double b, double c, {num uo = 0, bool rrt = false}) => val('aki', {'base': b, 'cr': c, 'uo': uo, 'rrt': rrt});
      expect(s(1, 1.2), 'No AKI');
      expect(s(1, 1.3), 'Stage 1');
      expect(s(1, 2), 'Stage 2');
      expect(s(1, 3), 'Stage 3');
      expect(s(3.8, 4.1), 'Stage 3');
      // Differences that binary arithmetic lands just short of.
      expect(s(1.1, 1.4), 'Stage 1');
      expect(s(1.1, 3.3), 'Stage 3');
      expect(s(100 / 88.4, 126.5 / 88.4), 'Stage 1');
      expect(s(100 / 88.4, 126 / 88.4), 'No AKI');
      expect(s(4.1, 4.2), 'No AKI'); // over 4, but no acute rise
      expect(s(1, 1, uo: 2), 'Stage 2');
      expect(s(1, 1, rrt: true), 'Stage 3');
    });
    test('FENa', () => expect(val('fena', {'una': 20.0, 'na': 140.0, 'ucr': 100.0, 'cr': 2.0}), '0.29')); // 40 / 14000
    test('corrected calcium', () => expect(val('ca', {'ca': 8.0, 'alb': 2.0}), '9.6'));
    test('corrected sodium', () {
      expect(val('nacorr', {'na': 130.0, 'glu': 600.0}), '138');
      expect(all('nacorr', {'na': 130.0, 'glu': 600.0}), contains('142 mmol/L'));
    });
    test('osmolality', () {
      // 280 + 5 + 5
      expect(val('osm', {'na': 140.0, 'glu': 90.0, 'urea': 14.0}), '290');
      expect(run('osm', {'na': 140.0, 'glu': 90.0, 'urea': 14.0, 'osm': 320.0}).band, 'Gap 30');
    });
    test('water deficit', () => expect(val('fwd', {'who': .6, 'wt': 70.0, 'na': 160.0}), '6')); // 42 × 1/7
    test('sodium change', () {
      // Adrogué and Madias: (513 − 110) / (0.5 × 60 + 1)
      expect(val('nachange', {'who': .5, 'wt': 60.0, 'na': 110.0, 'fluid': 513}), '+13');
      expect(val('nachange', {'who': .6, 'wt': 70.0, 'na': 160.0, 'fluid': 0}), '-3.7'); // −160 / 43
    });
  });

  group('acid–base', () {
    Res gas(double ph, double co2, double hco3, [double? na, double? cl]) => run('abg', {'ph': ph, 'pco2': co2, 'hco3': hco3, 'na': na, 'cl': cl});
    test('DKA', () {
      final r = gas(7.21, 26, 10, 135, 95);
      expect(r.value, 'Metabolic acidosis');
      expect(r.text, contains('21 to 25')); // Winter's: 23 ± 2
      expect(r.text, contains('30')); // gap
    });
    test('compensated metabolic acidosis', () => expect(gas(7.25, 26, 12).text, contains('compensation is appropriate')));
    test('tiring asthmatic with acidosis', () => expect(gas(7.1, 60, 18).value, contains('Mixed')));
    test('acute and chronic CO₂ retention', () {
      expect(gas(7.24, 60, 26).text, contains('Fits an acute'));
      expect(gas(7.34, 60, 32).text, contains('Fits a chronic'));
    });
    test('vomiting', () => expect(gas(7.52, 46, 37).value, 'Metabolic alkalosis'));
    test('hyperventilation', () => expect(gas(7.52, 28, 22).value, 'Respiratory alkalosis'));
    test('normal', () => expect(gas(7.4, 40, 24).value, 'Normal'));
    test('anion gap', () {
      expect(val('ag', {'na': 140.0, 'cl': 100.0, 'hco3': 10.0}), '30');
      expect(val('ag', {'na': 140.0, 'cl': 104.0, 'hco3': 24.0, 'alb': 2.0}), '17'); // 12 + 5
      expect(all('ag', {'na': 140.0, 'cl': 100.0, 'hco3': 10.0}), contains('Delta ratio 1.3')); // 18 / 14
    });
    test('A–a gradient', () => expect(val('aa', {'age': 40.0, 'po2': 90.0, 'pco2': 40.0}), '10')); // 149.7 − 50 − 90
    test('P/F', () => expect(run('pf', {'po2': 80.0, 'fio2': 50.0}).text, contains('Moderate')));
  });

  test('the band always agrees with the number shown', () {
    expect(run('map', {'sbp': 88.0, 'dbp': 53.0}).band, null); // 64.67 shows as 65
    expect(run('map', {'sbp': 86.0, 'dbp': 54.0}).band, null);
    expect(run('map', {'sbp': 86.0, 'dbp': 53.0}).band, 'Below 65');
    expect(run('pf', {'po2': 60.0, 'fio2': 30.0}).band, 'Moderate range'); // exactly 200
    for (final k in [6.0, 5.9]) {
      expect(run('abg', {'ph': 7.4, 'pco2': k / .1333, 'hco3': 24.0}).value, 'Normal', reason: '$k kPa');
    }
  });

  group('heart', () {
    test('MAP', () => expect(val('map', {'sbp': 120.0, 'dbp': 80.0}), '93'));
    test('QTc', () {
      final r = run('qtc', {'sex': 0, 'qt': 400.0, 'hr': 75.0}); // RR 0.8
      expect(r.value, '431');
      expect(r.text, allOf(contains('Bazett 447'), contains('Framingham 431'), contains('Hodges 426')));
    });
    test('CHA₂DS₂-VASc', () {
      final r = run('chads', {'age': 2, 'sex': 1, 'htn': true});
      expect(r.value, '4');
      expect(r.text, contains('ESC 2024): 3'));
      expect(run('chads', {'age': 0, 'sex': 1}).text, contains('not usually needed'));
    });
  });

  group('early warning', () {
    Map<String, Object?> obs({double rr = 16, double sat = 97, num scale = 1, num o2 = 0, double sbp = 120, double hr = 80, num avpu = 0, double temp = 37}) =>
        {'rr': rr, 'sat': sat, 'scale': scale, 'o2': o2, 'sbp': sbp, 'hr': hr, 'avpu': avpu, 'temp': temp};
    test('normal', () => expect(val('news2', obs()), '0'));
    test('septic', () {
      final r = run('news2', obs(rr: 25, sat: 91, o2: 1, sbp: 89, hr: 131, avpu: 3, temp: 39.1));
      expect(r.value, '19'); // 3 + 3 + 2 + 3 + 3 + 3 + 2
      expect(r.band, 'High');
    });
    test('each band edge', () {
      for (final (v, p) in [(8.0, 3), (9.0, 1), (11.0, 1), (12.0, 0), (20.0, 0), (21.0, 2), (24.0, 2), (25.0, 3)]) {
        expect(val('news2', obs(rr: v)), '$p', reason: 'rr $v');
      }
      for (final (v, p) in [(91.0, 3), (92.0, 2), (93.0, 2), (94.0, 1), (95.0, 1), (96.0, 0)]) {
        expect(val('news2', obs(sat: v)), '$p', reason: 'sat $v');
      }
      for (final (v, p) in [(83.0, 3), (84.0, 2), (86.0, 1), (88.0, 0), (92.0, 0), (93.0, 1), (95.0, 2), (97.0, 3)]) {
        expect(val('news2', obs(sat: v, scale: 2, o2: 1)), '${p + 2}', reason: 'scale 2 sat $v');
      }
      expect(val('news2', obs(sat: 98, scale: 2)), '0');
      for (final (v, p) in [(90.0, 3), (91.0, 2), (100.0, 2), (101.0, 1), (110.0, 1), (111.0, 0), (219.0, 0), (220.0, 3)]) {
        expect(val('news2', obs(sbp: v)), '$p', reason: 'sbp $v');
      }
      for (final (v, p) in [(40.0, 3), (41.0, 1), (50.0, 1), (51.0, 0), (90.0, 0), (91.0, 1), (110.0, 1), (111.0, 2), (130.0, 2), (131.0, 3)]) {
        expect(val('news2', obs(hr: v)), '$p', reason: 'hr $v');
      }
      for (final (v, p) in [(35.0, 3), (35.1, 1), (36.0, 1), (36.1, 0), (38.0, 0), (38.1, 1), (39.0, 1), (39.1, 2)]) {
        expect(val('news2', obs(temp: v)), '$p', reason: 'temp $v');
      }
    });
    test('one red parameter escalates', () => expect(run('news2', obs(hr: 135)).band, 'Low to medium'));
  });

  group('liver, blood, pregnancy, children', () {
    test('MELD', () {
      // Bilirubin 3, INR 1.5, creatinine 1.5, sodium 130, albumin 3, woman.
      // Original: 3.78 ln3 + 11.2 ln1.5 + 9.57 ln1.5 + 6.43 = 19.0
      // MELD-Na: 19.0 + 9.24 − .033 × 19.0 × 7 = 23.9
      // MELD 3.0: 1.33 + 5.010 + 5.74 − 1.846 + 3.686 + 4.517 + .925 − .371 + 6 = 24.99
      final r = run('meld', {'sex': 1, 'bili': 3.0, 'inr': 1.5, 'cr': 1.5, 'na': 130.0, 'alb': 3.0});
      expect(r.value, '25');
      expect(r.text, allOf(contains('MELD-Na: 24'), contains('Original MELD: 19')));
      expect(val('meld', {'sex': 0, 'bili': .5, 'inr': .9, 'cr': .6, 'na': 140.0, 'alb': 4.0}), '6');
    });
    test('FIB-4', () {
      expect(val('fib4', {'age': 60.0, 'ast': 80.0, 'alt': 64.0, 'plt': 150.0}), '4'); // 4800 / 1200
      expect(run('fib4', {'age': 70.0, 'ast': 30.0, 'alt': 36.0, 'plt': 200.0}).band, 'Advanced fibrosis unlikely'); // 1.75 under 2.0
    });
    test('Glasgow–Blatchford', () {
      expect(val('gbs', {'sex': 0, 'urea': 14.0, 'hb': 14.0, 'sbp': 120.0}), '0');
      // Every urea edge, typed in mmol/L.
      for (final (u, p) in [(6.4, 0), (6.5, 2), (7.9, 2), (8.0, 3), (9.9, 3), (10.0, 4), (24.9, 4), (25.0, 6)]) {
        expect(val('gbs', {'sex': 0, 'urea': u / .357, 'hb': 14.0, 'sbp': 120.0}), '$p', reason: 'urea $u');
      }
      // Urea 12 mmol/L (4), Hb 9 (6), BP 95 (2), pulse (1), melaena (1)
      expect(val('gbs', {'sex': 1, 'urea': 33.7, 'hb': 9.0, 'sbp': 95.0, 'hr': true, 'mel': true}), '14');
    });
    test('Maddrey', () => expect(val('maddrey', {'pt': 20.0, 'bili': 10.0}), '46.8')); // 36.8 + 10
    test('neutrophils', () => expect(run('anc', {'wbc': 1.0, 'p': 40.0}).band, 'Severe neutropenia'));
    test('iron', () => expect(val('ganzoni', {'wt': 60.0, 'hb': 8.0}), '1508')); // 60 × 7 × 2.4 + 500
    test('LDL', () {
      expect(val('ldl', {'chol': 200.0, 'hdl': 50.0, 'tg': 150.0}), '120');
      expect(run('ldl', {'chol': 250.0, 'hdl': 40.0, 'tg': 450.0}).band, contains('too high'));
    });
    test('HbA1c', () {
      expect(val('eag', {'a1c': 7.0}), '154');
      expect(all('eag', {'a1c': 7.0}), contains('53 mmol/mol'));
    });
    test('HOMA-IR', () => expect(val('homa', {'glu': 81.0, 'ins': 10.0}), '2'));
    test('due date', () {
      expect(val('edd', {'lmp': DateTime(2025, 1, 1)}), '8 Oct 2025');
      expect(val('edd', {'lmp': DateTime(2025, 1, 1), 'cyc': 35.0}), '15 Oct 2025');
    });
    test('paediatric doses', () {
      final r = run('paeds', {'y': 4.0});
      expect(r.value, '16');
      expect(r.text, allOf(contains('64 J'), contains('1.6 mL (10 μg/kg)'), contains('160 mL (10 mL/kg)'), contains('4.5 mm cuffed'), contains('14 cm')));
      expect(val('paeds', {'y': 10.0}), '37');
    });
    test('PHQ-9 question 9 always speaks up', () {
      final a = {for (var i = 1; i <= 9; i++) '$i': i == 9 ? 1 : 0};
      expect(all('phq9', a), contains('Assess suicide risk'));
    });
  });

  test('unit factors agree with standard conversions', () {
    double f(String c, String k) => (calcById[c]!.inputs.firstWhere((i) => i.key == k) as Num).factor;
    expect(1 * f('egfr', 'cr'), closeTo(88.4, .1));
    expect(90 * f('nacorr', 'glu'), closeTo(5.0, .01));
    expect(28 * f('osm', 'urea'), closeTo(10.0, .01));
    expect(75 * f('aa', 'pco2'), closeTo(10.0, .01));
    expect(10 * f('ca', 'ca'), closeTo(2.495, .001));
  });

  test('cheat sheets only point at tools that exist', () {
    expect(sheetById.length, sheets.length);
    for (final s in sheets) {
      expect(sheetGroups, contains(s.group), reason: s.id);
      expect(s.source, isNotEmpty, reason: s.id);
      for (final t in s.tools) {
        expect(toolById.containsKey(t), true, reason: '${s.id} points at "$t"');
      }
    }
  });
}
