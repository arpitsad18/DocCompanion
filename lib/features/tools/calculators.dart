import 'dart:math';

import '../../data/models.dart' show fmtDate;
import 'calc.dart';

// Shared inputs. Keys match the results table so a patient can fill them in.
const _sex = Pick('sex', 'Sex', {'Male': 0, 'Female': 1});
const _age = Num('age', 'Age', 'years', min: 18, max: 110);
const _wt = Num('wt', 'Weight', 'kg', min: 30, max: 250);
const _ht = Num('ht', 'Height', 'cm', min: 120, max: 220);
const _cr = Num('cr', 'Creatinine', 'mg/dL', si: 'μmol/L', factor: 88.4, min: .2, max: 20, lab: 'cr');
const _na = Num('na', 'Sodium', 'mmol/L', min: 100, max: 180, lab: 'na');
const _alb = Num('alb', 'Albumin', 'g/dL', si: 'g/L', factor: 10, min: 1, max: 6, lab: 'alb');
const _bili = Num('bili', 'Bilirubin', 'mg/dL', si: 'μmol/L', factor: 17.1, min: .1, max: 60, lab: 'bili');
const _inr = Num('inr', 'INR', '', min: .8, max: 15, lab: 'inr');
const _glu = Num('glu', 'Glucose', 'mg/dL', si: 'mmol/L', factor: .0555, min: 20, max: 1800, lab: 'glu');
const _bun = Num('urea', 'Urea', 'mg/dL BUN', si: 'mmol/L', factor: .357, min: 1, max: 250, lab: 'urea');
const _co2 = Num('pco2', 'PaCO₂', 'mmHg', si: 'kPa', factor: .1333, min: 10, max: 150, lab: 'pco2');
const _hco3 = Num('hco3', 'Bicarbonate', 'mmol/L', min: 2, max: 60, lab: 'hco3');
const _sbp = Num('sbp', 'Systolic pressure', 'mmHg', min: 40, max: 280);
const _dbp = Num('dbp', 'Diastolic pressure', 'mmHg', min: 20, max: 180);
const _hr = Num('hr', 'Heart rate', '/min', min: 20, max: 250);

const _yesNo2 = {'No': 0, 'Yes': 1};
const _phq = {'Not at all': 0, 'Several days': 1, 'More than half the days': 2, 'Nearly every day': 3};

const calcGroups = [
  'Body and doses', 'Kidney and electrolytes', 'Acid–base and gases', 'Heart', 'Clots', 'Sepsis and early warning', 'Lungs and infection', //
  'Brain', 'Liver and gut', 'Blood and metabolic', 'Obstetrics', 'Children and newborns', 'Mental health',
];

double egfr2021(double cr, double age, bool female) {
  final k = female ? .7 : .9, a = female ? -.241 : -.302;
  return 142 * pow(min(cr / k, 1), a) * pow(max(cr / k, 1), -1.2) * pow(.9938, age) * (female ? 1.012 : 1);
}

double devine(double cm, bool female) => (female ? 45.5 : 50) + .91 * (cm - 152.4);

final calculators = <Calc>[
  // ---------------------------------------------------------------- body
  Calc('bmi', 'BMI', 'Body and doses', 'Body mass index, with WHO and Asian-Pacific cut-offs', const [_ht, _wt], (v) {
    final b = rnd(v.n('wt') / pow(v.n('ht') / 100, 2), 1);
    final (band, level) = switch (b) {
      < 18.5 => ('Underweight', Level.warn),
      < 25 => ('Healthy range', Level.ok),
      < 30 => ('Overweight', Level.warn),
      < 40 => ('Obesity', Level.danger),
      _ => ('Severe obesity', Level.danger),
    };
    return Res(fmt(b), unit: 'kg/m²', band: band, level: level, lines: [
      'WHO: healthy 18.5 to 24.9, overweight 25 to 29.9, obesity 30 or more.',
      if (b >= 23 && b < 30) 'In South and East Asian adults, risk rises from 23 and obesity is often defined as 27.5 (25 in India).',
    ]);
  }, 'WHO Technical Report Series 894 (2000); WHO Expert Consultation, Lancet 2004;363:157'),
  Calc('bsa', 'Body surface area', 'Body and doses', 'Mosteller formula', const [_ht, _wt],
      (v) => Res(fmt(sqrt(v.n('ht') * v.n('wt') / 3600), 2), unit: 'm²'), 'Mosteller RD, N Engl J Med 1987;317:1098',
      keywords: 'bsa chemotherapy'),
  Calc('ibw', 'Ideal and adjusted weight', 'Body and doses', 'Devine formula, with lung-protective tidal volume', const [_sex, _ht, Num('wt', 'Actual weight', 'kg', min: 30, max: 250, optional: true)], (v) {
    final i = devine(v.n('ht'), v.female), w = v.opt('wt');
    return Res(fmt(i), unit: 'kg ideal', lines: [
      if (w != null && w > i) 'Adjusted weight: ${fmt(i + .4 * (w - i))} kg (ideal plus 40% of the excess)',
      if (w != null) 'Actual weight is ${fmt(w / i * 100, 0)}% of ideal',
      'Tidal volume 6 mL/kg: ${fmt(i * 6, 0)} mL, 8 mL/kg: ${fmt(i * 8, 0)} mL',
      if (v.n('ht') < 152.4) 'The formula was made for heights over 152 cm, so treat this as rough.',
    ]);
  }, 'Devine BJ, Drug Intell Clin Pharm 1974;8:650; ARDSNet, N Engl J Med 2000;342:1301', keywords: 'ibw pbw tidal volume ventilator'),
  Calc('maint', 'Maintenance fluids', 'Body and doses', 'Holliday–Segar, 4-2-1 rule', const [Num('wt', 'Weight', 'kg', min: 3, max: 120)], (v) {
    final w = v.n('wt');
    final d = w <= 10 ? w * 100 : (w <= 20 ? 1000 + (w - 10) * 50 : 1500 + (w - 20) * 20);
    final h = w <= 10 ? w * 4 : (w <= 20 ? 40 + (w - 10) * 2 : 60 + (w - 20));
    return Res(fmt(h), unit: 'mL/h', lines: ['${fmt(d, 0)} mL a day by the 100-50-20 rule', if (w > 40) 'Adults usually need 25 to 30 mL/kg a day: ${fmt(w * 25, 0)} to ${fmt(w * 30, 0)} mL.']);
  }, 'Holliday MA, Segar WE, Pediatrics 1957;19:823; NICE CG174 (adults)',
      caution: 'Use an isotonic fluid in children, and restrict in heart failure, kidney failure or SIADH.', keywords: 'holliday segar 421 iv'),
  Calc('infusion', 'Infusion rate', 'Body and doses', 'Micrograms per kg per minute to mL per hour',
      const [Num('dose', 'Dose', 'μg/kg/min', min: .005, max: 50), _wt, Num('drug', 'Drug in the bag or syringe', 'mg', min: .1, max: 5000), Num('vol', 'Total volume', 'mL', min: 1, max: 1000)], (v) {
    final conc = v.n('drug') * 1000 / v.n('vol');
    return Res(fmt(v.n('dose') * v.n('wt') * 60 / conc, 2), unit: 'mL/h', lines: ['Concentration: ${fmt(conc, 1)} μg/mL']);
  }, 'Arithmetic: dose × weight × 60 ÷ concentration', caution: 'Have a second person check any infusion you programme.', keywords: 'noradrenaline dopamine syringe pump inotrope'),
  Calc('drip', 'Drip rate', 'Body and doses', 'Drops per minute for a gravity line',
      const [Num('vol', 'Volume', 'mL', min: 10, max: 3000), Num('hrs', 'Over', 'hours', min: .1, max: 24), Pick('set', 'Giving set', {'20 drops/mL (standard)': 20, '15 drops/mL (blood)': 15, '60 drops/mL (micro)': 60}, initial: 20)],
      (v) => Res(fmt(v.n('vol') * v.pick('set') / (v.n('hrs') * 60), 0), unit: 'drops/min', lines: ['${fmt(v.n('vol') / v.n('hrs'), 0)} mL/h']),
      'Arithmetic: volume × drop factor ÷ minutes', keywords: 'gtt iv'),
  Calc('parkland', 'Burns fluid (Parkland)', 'Body and doses', 'First 24 hours of crystalloid after a burn', const [_wt, Num('tbsa', 'Burn area, partial and full thickness', '%', min: 1, max: 100), Num('since', 'Hours since the burn', 'h', min: 0, max: 24, initial: 0)], (v) {
    final total = 4 * v.n('wt') * v.n('tbsa'), first = total / 2, since = v.n('since');
    return Res(fmt(total, 0), unit: 'mL in 24 h', lines: [
      if (since < 8) 'First half: ${fmt(first, 0)} mL by 8 h after the burn, so ${fmt(first / (8 - since), 0)} mL/h from now',
      if (since >= 8) 'The first 8 hours have passed. Work out what has already been given.',
      'Second half: ${fmt(first / 16, 0)} mL/h over the next 16 h',
      'At 2 mL/kg/% (ABLS starting rate for adults): ${fmt(total / 2, 0)} mL',
      'Then titrate to urine output of 0.5 mL/kg/h (1 mL/kg/h in children).',
    ]);
  }, 'Baxter CR, Shires T, Ann N Y Acad Sci 1968;150:874; ABA Advanced Burn Life Support', keywords: 'burn resuscitation'),
  Calc('steroid', 'Steroid conversion', 'Body and doses', 'Equivalent anti-inflammatory doses', const [
    Pick('from', 'Giving', {'Hydrocortisone': 20, 'Prednisolone / prednisone': 5, 'Methylprednisolone': 4, 'Dexamethasone': .75, 'Triamcinolone': 4, 'Betamethasone': .75, 'Deflazacort': 6, 'Cortisone': 25}),
    Num('dose', 'Dose', 'mg', min: .1, max: 2000),
  ], (v) {
    final x = v.n('dose') / v.pick('from');
    return Res(fmt(x * 5, 1), unit: 'mg prednisolone', lines: [
      'Hydrocortisone ${fmt(x * 20, 1)} mg',
      'Methylprednisolone ${fmt(x * 4, 1)} mg',
      'Dexamethasone ${fmt(x * .75, 2)} mg',
      'Deflazacort ${fmt(x * 6, 1)} mg',
    ]);
  }, 'Standard glucocorticoid equivalence table (BNF; Goodman & Gilman)', caution: 'Glucocorticoid effect only. Mineralocorticoid effect and duration differ.', keywords: 'prednisone dexamethasone corticosteroid'),
  Calc('ome', 'Oral morphine equivalent', 'Body and doses', 'Daily morphine milligram equivalents', const [
    Pick('drug', 'Opioid', {
      'Morphine, oral': 1, 'Codeine, oral': .15, 'Tramadol, oral': .2, 'Tapentadol, oral': .4, 'Hydrocodone, oral': 1, 'Oxycodone, oral': 1.5, //
      'Hydromorphone, oral': 5, 'Fentanyl patch (μg/h)': 2.4,
    }),
    Num('dose', 'Total daily dose, or patch strength', 'mg', min: 1, max: 2000),
  ], (v) {
    final m = rnd(v.n('dose') * v.pick('drug'), 0);
    return Res(fmt(m, 0), unit: 'mg a day', band: m >= 90 ? 'High' : (m >= 50 ? 'Raised overdose risk' : null), level: m >= 90 ? Level.danger : (m >= 50 ? Level.warn : Level.info), lines: [
      'CDC advises extra caution at 50 mg a day or more.',
    ]);
  }, 'CDC Clinical Practice Guideline for Prescribing Opioids, MMWR 2022;71(3)', caution: 'For judging risk, not for switching opioids. When switching, cut the calculated dose by a quarter to a half for incomplete cross-tolerance.', keywords: 'opioid mme conversion'),

  // -------------------------------------------------------------- kidney
  Calc('egfr', 'eGFR (CKD-EPI 2021)', 'Kidney and electrolytes', 'Creatinine-based, without a race term', const [_sex, _age, _cr], (v) {
    final g = rnd(egfr2021(v.n('cr'), v.age, v.female), 0);
    final (band, level) = switch (g) {
      >= 90 => ('G1', Level.ok),
      >= 60 => ('G2', Level.ok),
      >= 45 => ('G3a', Level.warn),
      >= 30 => ('G3b', Level.warn),
      >= 15 => ('G4', Level.danger),
      _ => ('G5', Level.danger),
    };
    return Res(fmt(g, 0), unit: 'mL/min/1.73 m²', band: band, level: level, lines: [
      if (g >= 60) 'G1 and G2 are only CKD if there is other evidence of kidney damage for 3 months.',
      'Not valid while creatinine is changing (AKI).',
    ]);
  }, 'Inker LA et al., N Engl J Med 2021;385:1737', keywords: 'gfr ckd renal function'),
  Calc('cg', 'Creatinine clearance', 'Kidney and electrolytes', 'Cockcroft–Gault, for drug dosing', const [_sex, _age, _wt, _cr], (v) {
    final c = (140 - v.age) * v.n('wt') / (72 * v.n('cr')) * (v.female ? .85 : 1);
    return Res(fmt(c, 0), unit: 'mL/min', lines: ['Most drug labels use this figure for dose changes.', 'Use adjusted weight in obesity, actual weight if under ideal.']);
  }, 'Cockcroft DW, Gault MH, Nephron 1976;16:31', keywords: 'cockcroft gault crcl doac dose'),
  Calc('aki', 'AKI stage (KDIGO)', 'Kidney and electrolytes', 'By creatinine rise', const [
    Num('base', 'Baseline creatinine', 'mg/dL', si: 'μmol/L', factor: 88.4, min: .2, max: 15),
    Num('cr', 'Creatinine now', 'mg/dL', si: 'μmol/L', factor: 88.4, min: .2, max: 20, lab: 'cr'),
    Pick('uo', 'Urine output', {'At least 0.5 mL/kg/h, or not known': 0, 'Under 0.5 for 6 to 12 h': 1, 'Under 0.5 for 12 h or more': 2, 'Under 0.3 for 24 h, or none for 12 h': 3}, initial: 0),
    Tick('rrt', 'On dialysis or filtration'),
  ], (v) {
    final r = rnd(v.n('cr') / v.n('base')), d = rnd(v.n('cr') - v.n('base'));
    // KDIGO gives 0.3 mg/dL and 26.5 μmol/L, which is 0.2998 mg/dL.
    final rise = d >= .2995;
    // A stage 3 absolute value counts only once AKI itself is present.
    final byCr = r >= 3 || (rnd(v.n('cr')) >= 4 && (r >= 1.5 || rise)) ? 3 : (r >= 2 ? 2 : (r >= 1.5 || rise ? 1 : 0));
    final s = v.on('rrt') ? 3 : max(byCr, v.pick('uo').toInt());
    return Res(s == 0 ? 'No AKI' : 'Stage $s', band: '${fmt(r, 1)} × baseline', level: s == 0 ? Level.ok : (s == 3 ? Level.danger : Level.warn), lines: [
      if (byCr == 1 && r < 1.5) 'Meets stage 1 on the absolute rise, which must have happened within 48 hours.',
      if (r >= 1.5) 'The rise must have happened within the last 7 days.',
    ]);
  }, 'KDIGO AKI Guideline, Kidney Int Suppl 2012;2:1', keywords: 'acute kidney injury rifle akin'),
  Calc('fena', 'Fractional excretion of sodium', 'Kidney and electrolytes', 'Prerenal or intrinsic AKI', const [
    Num('una', 'Urine sodium', 'mmol/L', min: 1, max: 300),
    _na,
    Num('ucr', 'Urine creatinine', 'mg/dL', si: 'mmol/L', factor: .0884, min: 1, max: 500),
    _cr,
  ], (v) {
    final f = rnd(v.n('una') * v.n('cr') / (v.n('na') * v.n('ucr')) * 100, 2);
    return Res(fmt(f, 2), unit: '%', band: f < 1 ? 'Suggests prerenal' : (f > 2 ? 'Suggests intrinsic' : 'Indeterminate'), level: Level.info, lines: ['Unreliable after diuretics, in CKD and with glycosuria. Fractional urea is better after diuretics.']);
  }, 'Espinel CH, JAMA 1976;236:579', keywords: 'fena prerenal atn'),
  Calc('ca', 'Corrected calcium', 'Kidney and electrolytes', 'Total calcium adjusted for albumin', const [Num('ca', 'Calcium, total', 'mg/dL', si: 'mmol/L', factor: .2495, min: 4, max: 20, lab: 'ca'), _alb], (v) {
    final c = rnd(v.n('ca') + .8 * (4 - v.n('alb')), 2);
    return Res(fmt(c, 1), unit: 'mg/dL', band: c < 8.5 ? 'Low' : (c > 10.5 ? 'High' : 'Normal'), level: c < 7 || c > 14 ? Level.danger : (c < 8.5 || c > 10.5 ? Level.warn : Level.ok), lines: ['${fmt(c * .2495, 2)} mmol/L', 'Measure ionised calcium if it matters: correction is poor in critical illness.']);
  }, 'Payne RB et al., BMJ 1973;4:643', keywords: 'hypocalcaemia hypercalcaemia albumin'),
  Calc('nacorr', 'Sodium corrected for glucose', 'Kidney and electrolytes', 'In hyperglycaemia', const [_na, _glu], (v) {
    final x = max(0, (v.n('glu') - 100) / 100);
    return Res(fmt(v.n('na') + 1.6 * x, 0), unit: 'mmol/L', lines: ['With the 2.4 factor (fits better above 400 mg/dL, 22 mmol/L): ${fmt(v.n('na') + 2.4 * x, 0)} mmol/L']);
  }, 'Katz MA, N Engl J Med 1973;289:843; Hillier TA, Am J Med 1999;106:399', keywords: 'dka hhs hyponatraemia'),
  Calc('osm', 'Serum osmolality and gap', 'Kidney and electrolytes', 'Calculated, and compared with measured', const [_na, _glu, _bun, Num('osm', 'Measured osmolality', 'mOsm/kg', min: 200, max: 450, optional: true)], (v) {
    final c = 2 * v.n('na') + v.n('glu') / 18 + v.n('urea') / 2.8, m = v.opt('osm');
    final gap = m == null ? null : m - c;
    return Res(fmt(c, 0), unit: 'mOsm/kg', band: gap == null ? null : 'Gap ${fmt(gap, 0)}', level: gap != null && gap > 10 ? Level.warn : Level.info, lines: [
      'Normal 275 to 295.',
      if (gap != null && gap > 10) 'A gap over 10 suggests an unmeasured osmole: ethanol, methanol, ethylene glycol, mannitol.',
    ]);
  }, 'Dorwart WV, Chalmers L, Clin Chem 1975;21:190', keywords: 'osmolar gap toxic alcohol'),
  Calc('fwd', 'Free water deficit', 'Kidney and electrolytes', 'In hypernatraemia', const [
    Pick('who', 'Patient', {'Man': .6, 'Woman': .5, 'Older man': .5, 'Older woman': .45}),
    _wt,
    _na,
  ], (v) {
    final d = v.pick('who') * v.n('wt') * (v.n('na') / 140 - 1);
    return Res(fmt(max(0, d), 1), unit: 'L', lines: ['Add ongoing losses. Usual limit is a fall of 10 to 12 mmol/L in 24 hours if it has been high for over 48 hours.']);
  }, 'Adrogué HJ, Madias NE, N Engl J Med 2000;342:1493', keywords: 'hypernatremia dehydration'),
  Calc('nachange', 'Sodium change per litre', 'Kidney and electrolytes', 'Adrogué–Madias', const [
    Pick('who', 'Patient', {'Man': .6, 'Woman': .5, 'Older man': .5, 'Older woman': .45}),
    _wt,
    _na,
    Pick('fluid', 'Infusing', {'3% saline': 513, '1.8% saline': 308, '0.9% saline': 154, 'Hartmann’s / Ringer’s lactate': 131, '0.45% saline': 77, '5% dextrose': 0}),
    Num('k', 'Potassium added', 'mmol/L', min: 0, max: 80, initial: 0),
  ], (v) {
    final d = (v.pick('fluid') + v.n('k') - v.n('na')) / (v.pick('who') * v.n('wt') + 1);
    return Res('${d > 0 ? '+' : ''}${fmt(d, 1)}', unit: 'mmol/L per litre', lines: [
      if (d.abs() > .05) 'To move sodium by 1 mmol/L: about ${fmt(1000 / d.abs(), 0)} mL',
      'In chronic hyponatraemia, stay within 8 mmol/L in any 24 hours if there is a risk of osmotic demyelination (sodium 105 or less, alcohol, malnutrition, liver disease, low potassium), and 10 at most otherwise.',
    ]);
  }, 'Adrogué HJ, Madias NE, N Engl J Med 2000;342:1581; Verbalis JG, Am J Med 2013;126(10 Suppl 1):S1', caution: 'An estimate that ignores urine losses. Recheck sodium every 2 to 4 hours while correcting.', keywords: 'hyponatremia hypertonic 3% saline'),

  // ----------------------------------------------------------- acid–base
  Calc('abg', 'Blood gas interpreter', 'Acid–base and gases', 'Primary disorder, compensation and gap', const [
    Num('ph', 'pH', '', min: 6.7, max: 7.8, lab: 'ph'),
    _co2,
    _hco3,
    Num('na', 'Sodium', 'mmol/L', min: 100, max: 180, lab: 'na', optional: true),
    Num('cl', 'Chloride', 'mmol/L', min: 60, max: 150, lab: 'cl', optional: true),
    Num('alb', 'Albumin', 'g/dL', si: 'g/L', factor: 10, min: 1, max: 6, lab: 'alb', optional: true),
  ], (v) => interpretGas(v.n('ph'), v.n('pco2'), v.n('hco3'), na: v.opt('na'), cl: v.opt('cl'), alb: v.opt('alb')),
      'Berend K, de Vries APJ, Gans ROB, N Engl J Med 2014;371:1434', keywords: 'abg arterial acidosis alkalosis winters compensation'),
  Calc('ag', 'Anion gap', 'Acid–base and gases', 'With albumin correction and delta ratio', const [
    _na,
    Num('cl', 'Chloride', 'mmol/L', min: 60, max: 150, lab: 'cl'),
    _hco3,
    Num('alb', 'Albumin', 'g/dL', si: 'g/L', factor: 10, min: 1, max: 6, lab: 'alb', optional: true),
  ], (v) {
    final g = v.n('na') - v.n('cl') - v.n('hco3'), a = v.opt('alb');
    final c = rnd(a == null ? g : g + 2.5 * (4 - a), 1);
    return Res(fmt(c, 1), unit: 'mmol/L', band: c > 12 ? 'Raised' : 'Not raised', level: c > 12 ? Level.warn : Level.ok, lines: [
      if (a != null) 'Uncorrected: ${fmt(g, 1)}',
      if (c > 12 && v.n('hco3') < 24) _delta(c, v.n('hco3')),
      if (c > 12) 'Causes (GOLD MARK): glycols, oxoproline (paracetamol), L-lactate, D-lactate, methanol, aspirin, renal failure, ketoacidosis.',
    ]);
  }, 'Figge J et al., Crit Care Med 1998;26:1807; Mehta AN, Lancet 2008;372:892', keywords: 'delta ratio metabolic acidosis'),
  Calc('aa', 'A–a gradient', 'Acid–base and gases', 'Alveolar–arterial oxygen difference', const [
    _age,
    Num('fio2', 'Inspired oxygen', '%', min: 21, max: 100, initial: 21),
    Num('po2', 'PaO₂', 'mmHg', si: 'kPa', factor: .1333, min: 20, max: 600, lab: 'po2'),
    _co2,
    Num('patm', 'Air pressure', 'mmHg', min: 400, max: 780, initial: 760),
  ], (v) {
    final pao2 = v.n('fio2') / 100 * (v.n('patm') - 47) - v.n('pco2') / .8;
    final g = rnd(pao2 - v.n('po2'), 0), e = v.age / 4 + 4;
    return Res(fmt(g, 0), unit: 'mmHg', band: g > e ? 'Raised for age' : 'Expected for age', level: g > e ? Level.warn : Level.ok, lines: ['Expected at this age on air: up to ${fmt(e, 0)} mmHg', '${fmt(g * .1333, 1)} kPa', if (v.n('fio2') > 21) 'The normal gradient widens on oxygen, so P/F ratio is more useful.']);
  }, 'Alveolar gas equation, respiratory quotient 0.8', keywords: 'hypoxia pe shunt'),
  Calc('pf', 'P/F ratio', 'Acid–base and gases', 'Oxygenation, with Berlin ARDS grades', const [Num('po2', 'PaO₂', 'mmHg', si: 'kPa', factor: .1333, min: 20, max: 600, lab: 'po2'), Num('fio2', 'Inspired oxygen', '%', min: 21, max: 100)], (v) {
    final r = rnd(v.n('po2') / (v.n('fio2') / 100), 0);
    final (b, l) = r > 300 ? ('Over 300', Level.ok) : (r > 200 ? ('Mild range', Level.warn) : (r > 100 ? ('Moderate range', Level.warn) : ('Severe range', Level.danger)));
    return Res(fmt(r, 0), unit: 'mmHg', band: b, level: l, lines: ['ARDS also needs onset within a week, bilateral opacities, PEEP of at least 5 and no cardiac explanation.']);
  }, 'ARDS Definition Task Force, JAMA 2012;307:2526', keywords: 'ards berlin'),

  // --------------------------------------------------------------- heart
  Calc('map', 'Mean arterial pressure', 'Heart', 'With pulse pressure', const [_sbp, _dbp], (v) {
    final m = rnd((v.n('sbp') + 2 * v.n('dbp')) / 3, 0);
    return Res(fmt(m, 0), unit: 'mmHg', band: m < 65 ? 'Below 65' : null, level: m < 65 ? Level.danger : Level.info, lines: ['Pulse pressure ${fmt(v.n('sbp') - v.n('dbp'), 0)} mmHg', 'The usual target in septic shock is 65.']);
  }, 'Surviving Sepsis Campaign 2026 for the target'),
  Calc('shock', 'Shock index', 'Heart', 'Heart rate over systolic pressure', const [_hr, _sbp], (v) {
    final s = rnd(v.n('hr') / v.n('sbp'), 2);
    return Res(fmt(s, 2), band: s >= 1 ? 'High' : (s > .7 ? 'Raised' : 'Usual range'), level: s >= 1 ? Level.danger : (s > .7 ? Level.warn : Level.ok), lines: ['Healthy adults sit at 0.5 to 0.7. 1.0 or more goes with transfusion need and death in trauma and sepsis.', 'Beta-blockers hide it.']);
  }, 'Allgöwer M, Burri C, Dtsch Med Wochenschr 1967;92:1947; Rady MY, Ann Emerg Med 1994;24:685'),
  Calc('qtc', 'Corrected QT', 'Heart', 'Bazett, Fridericia, Framingham and Hodges', const [_sex, Num('qt', 'QT interval', 'ms', min: 200, max: 700), _hr], (v) {
    final rr = 60 / v.n('hr'), qt = v.n('qt');
    final f = rnd(qt / pow(rr, 1 / 3), 0), b = qt / sqrt(rr), lim = v.female ? 460 : 450;
    return Res(fmt(f, 0), unit: 'ms (Fridericia)', band: f >= 500 ? 'High risk of torsades' : (f > lim ? 'Prolonged' : (f < 350 ? 'Short' : 'Normal')), level: f >= 500 ? Level.danger : (f > lim || f < 350 ? Level.warn : Level.ok), lines: [
      'Bazett ${fmt(b, 0)} ms',
      'Framingham ${fmt(qt + 154 * (1 - rr), 0)} ms',
      'Hodges ${fmt(qt + 1.75 * (v.n('hr') - 60), 0)} ms',
      'Prolonged is over $lim ms in ${v.female ? 'women' : 'men'}.',
      if (v.n('hr') > 90 || v.n('hr') < 60) 'Bazett overcorrects at fast rates and undercorrects at slow ones.',
    ]);
  }, 'AHA/ACCF/HRS, Circulation 2009;119:e241', keywords: 'qt torsades antipsychotic'),
  score('chads', 'CHA₂DS₂-VASc', 'Heart', 'Stroke risk in atrial fibrillation', const [
    Pick('age', 'Age', {'Under 65': 0, '65 to 74': 1, '75 or over': 2}),
    Pick('sex', 'Sex', {'Male': 0, 'Female': 1}),
    Tick('chf', 'Heart failure or reduced LV function'),
    Tick('htn', 'Hypertension'),
    Tick('dm', 'Diabetes'),
    Tick('stroke', 'Stroke, TIA or systemic embolism', 2),
    Tick('vasc', 'Vascular disease (MI, PAD, aortic plaque)'),
  ], const [(0, 'See below', Level.info, null)], 'Lip GYH, Chest 2010;137:263; ESC 2024, Eur Heart J 2024;45:3314; ACC/AHA 2023, Circulation 2024;149:e1',
      outOf: 9, keywords: 'af anticoagulation stroke chadsvasc', extra: (v, t) {
    final va = t - (v.female ? 1 : 0);
    return [
      'CHA₂DS₂-VA (without sex, used by ESC 2024): $va',
      switch (va) { 0 => 'Low risk: anticoagulation not usually needed.', 1 => 'Consider anticoagulation.', _ => 'Anticoagulation recommended unless contraindicated.' },
      'Does not apply to moderate or severe mitral stenosis or mechanical valves: anticoagulate those anyway.',
    ];
  }),
  score('hasbled', 'HAS-BLED', 'Heart', 'Bleeding risk on anticoagulation', const [
    Tick('h', 'Hypertension, systolic over 160'),
    Tick('a1', 'Abnormal kidney function (dialysis, transplant, creatinine over 2.26 mg/dL or 200 μmol/L)'),
    Tick('a2', 'Abnormal liver function (cirrhosis, bilirubin over 2×, or ALT/AST/ALP over 3× normal)'),
    Tick('s', 'Previous stroke'),
    Tick('b', 'Previous major bleeding or predisposition'),
    Tick('l', 'Labile INR'),
    Tick('e', 'Over 65'),
    Tick('d1', 'Antiplatelet or NSAID'),
    Tick('d2', 'Alcohol, 8 or more drinks a week'),
  ], const [
    (0, 'Lower risk', Level.ok, 'Look for bleeding risks you can fix.'),
    (3, 'High risk', Level.danger, 'Fix what you can and review sooner. A high score is not by itself a reason to withhold anticoagulation.'),
  ], 'Pisters R et al., Chest 2010;138:1093', outOf: 9, keywords: 'anticoagulation bleed'),
  score('heart', 'HEART score', 'Heart', 'Chest pain in the emergency department', const [
    Pick('h', 'History', {'Slightly suspicious': 0, 'Moderately suspicious': 1, 'Highly suspicious': 2}),
    Pick('e', 'ECG', {'Normal': 0, 'Non-specific repolarisation change': 1, 'Significant ST deviation': 2}),
    Pick('a', 'Age', {'Under 45': 0, '45 to 64': 1, '65 or over': 2}),
    Pick('r', 'Risk factors', {'None known': 0, '1 or 2': 1, '3 or more, or known atherosclerosis': 2}, hint: 'Hypertension, high cholesterol, diabetes, obesity, smoking, family history'),
    Pick('t', 'Initial troponin', {'Normal': 0, '1 to 3 times the limit': 1, 'Over 3 times the limit': 2}),
  ], const [
    (0, 'Low', Level.ok, '6-week major cardiac events 0.9 to 1.7%. Early discharge is reasonable after serial troponins.'),
    (4, 'Moderate', Level.warn, '6-week major cardiac events 12 to 17%. Observe and investigate.'),
    (7, 'High', Level.danger, '6-week major cardiac events 50 to 65%. Early invasive approach.'),
  ], 'Six AJ, Neth Heart J 2008;16:191; Backus BE, Int J Cardiol 2013;168:2153', outOf: 10, keywords: 'acs chest pain mace', caution: 'Not for ST-elevation MI or unstable patients.'),
  score('timi', 'TIMI (UA/NSTEMI)', 'Heart', '14-day risk in unstable angina or NSTEMI', const [
    Tick('age', 'Age 65 or over'),
    Tick('rf', '3 or more coronary risk factors'),
    Tick('cad', 'Known coronary stenosis of 50% or more'),
    Tick('asa', 'Aspirin in the last 7 days'),
    Tick('ang', '2 or more episodes of angina in 24 hours'),
    Tick('st', 'ST deviation of 0.5 mm or more'),
    Tick('mk', 'Raised cardiac marker'),
  ], const [
    (0, 'Low', Level.ok, 'About 5% risk of death, MI or urgent revascularisation at 14 days.'),
    (2, 'Low', Level.ok, 'About 8% at 14 days.'),
    (3, 'Intermediate', Level.warn, 'About 13% at 14 days.'),
    (4, 'Intermediate', Level.warn, 'About 20% at 14 days.'),
    (5, 'High', Level.danger, 'About 26% at 14 days.'),
    (6, 'High', Level.danger, 'About 41% at 14 days.'),
  ], 'Antman EM et al., JAMA 2000;284:835', outOf: 7, keywords: 'acs nstemi'),
  score('rcri', 'Revised cardiac risk index', 'Heart', 'Before non-cardiac surgery', const [
    Tick('s', 'High-risk surgery (intraperitoneal, intrathoracic, suprainguinal vascular)'),
    Tick('i', 'Ischaemic heart disease'),
    Tick('c', 'Heart failure'),
    Tick('v', 'Stroke or TIA'),
    Tick('d', 'Insulin-treated diabetes'),
    Tick('r', 'Creatinine over 2 mg/dL (177 μmol/L)'),
  ], const [
    (0, 'Class I', Level.ok, 'Major cardiac complications 3.9% in the 2017 pooled update (0.4% originally).'),
    (1, 'Class II', Level.ok, 'Major cardiac complications 6.0% in the 2017 pooled update (0.9% originally).'),
    (2, 'Class III', Level.warn, 'Major cardiac complications 10.1% in the 2017 pooled update (6.6% originally).'),
    (3, 'Class IV', Level.danger, 'Major cardiac complications 15% in the 2017 pooled update (11% originally).'),
  ], 'Lee TH, Circulation 1999;100:1043; Duceppe E, Can J Cardiol 2017;33:17', outOf: 6, keywords: 'lee preoperative surgery'),

  // --------------------------------------------------------------- clots
  score('wellspe', 'Wells, PE', 'Clots', 'Pre-test probability of pulmonary embolism', const [
    Tick('dvt', 'Clinical signs of DVT', 3),
    Tick('alt', 'PE is the most likely diagnosis, or equally likely', 3),
    Tick('hr', 'Heart rate over 100', 1.5),
    Tick('imm', 'Immobile 3 days or more, or surgery in the last 4 weeks', 1.5),
    Tick('prev', 'Previous PE or DVT', 1.5),
    Tick('hae', 'Haemoptysis'),
    Tick('ca', 'Cancer, treated within 6 months or palliative'),
  ], const [
    (0, 'PE unlikely', Level.ok, 'D-dimer. If negative, PE is excluded. Consider PERC first if your suspicion is low.'),
    (4.5, 'PE likely', Level.danger, 'Go to CT pulmonary angiogram. Anticoagulate meanwhile if there will be a delay.'),
  ], 'Wells PS, Thromb Haemost 2000;83:416; NICE NG158', keywords: 'pulmonary embolism d-dimer'),
  score('perc', 'PERC rule', 'Clots', 'Ruling out PE without a D-dimer', const [
    Tick('age', 'Age 50 or over'),
    Tick('hr', 'Heart rate 100 or over'),
    Tick('sat', 'Oxygen saturation under 95% on air'),
    Tick('leg', 'One leg swollen'),
    Tick('hae', 'Haemoptysis'),
    Tick('sx', 'Surgery or trauma needing hospital in the last 4 weeks'),
    Tick('prev', 'Previous PE or DVT'),
    Tick('est', 'Oestrogen use'),
  ], const [
    (0, 'Negative', Level.ok, 'If your own estimate is already low (under 15%), PE is excluded without testing.'),
    (1, 'Positive', Level.warn, 'PERC can’t exclude PE. Use Wells and a D-dimer.'),
  ], 'Kline JA, J Thromb Haemost 2008;6:772', outOf: 8, keywords: 'pulmonary embolism rule out'),
  score('wellsdvt', 'Wells, DVT', 'Clots', 'Pre-test probability of deep vein thrombosis', const [
    Tick('ca', 'Active cancer'),
    Tick('par', 'Paralysis, paresis or plaster of the leg'),
    Tick('bed', 'Bedbound 3 days or more, or major surgery in 12 weeks'),
    Tick('ten', 'Tender along the deep veins'),
    Tick('sw', 'Whole leg swollen'),
    Tick('calf', 'Calf over 3 cm bigger than the other side'),
    Tick('pit', 'Pitting oedema, worse in this leg'),
    Tick('col', 'Collateral superficial veins'),
    Tick('prev', 'Previous DVT'),
    Tick('alt', 'Another diagnosis is at least as likely', -2),
  ], const [
    (-2, 'DVT unlikely', Level.ok, 'D-dimer. If negative, DVT is excluded.'),
    (2, 'DVT likely', Level.danger, 'Proximal leg ultrasound.'),
  ], 'Wells PS, N Engl J Med 2003;349:1227', keywords: 'deep vein thrombosis d-dimer'),

  // -------------------------------------------------------------- sepsis
  Calc('news2', 'NEWS2', 'Sepsis and early warning', 'National Early Warning Score', const [
    Num('rr', 'Respiratory rate', '/min', min: 4, max: 60),
    Num('sat', 'Oxygen saturation', '%', min: 50, max: 100),
    Pick('scale', 'Saturation scale', {'Scale 1 (usual)': 1, 'Scale 2 (target 88 to 92%)': 2}, initial: 1, hint: 'Scale 2 only for confirmed hypercapnic respiratory failure'),
    Pick('o2', 'Breathing', {'Air': 0, 'Oxygen': 1}),
    _sbp,
    _hr,
    Pick('avpu', 'Consciousness', {'Alert': 0, 'New confusion, or responds to voice, pain or nothing': 3}),
    Num('temp', 'Temperature', '°C', min: 30, max: 43),
  ], (v) {
    int s(double x, List<(double, int)> upTo, int above) {
      for (final (lim, p) in upTo) {
        if (x <= lim) return p;
      }
      return above;
    }

    final o2 = v.pick('o2') == 1, sat = v.n('sat').roundToDouble();
    final parts = {
      'Respiratory rate': s(v.n('rr').roundToDouble(), const [(8, 3), (11, 1), (20, 0), (24, 2)], 3),
      'Saturation': v.pick('scale') == 1
          ? s(sat, const [(91, 3), (93, 2), (95, 1)], 0)
          : s(sat, [(83, 3), (85, 2), (87, 1), (92, 0), (94, o2 ? 1 : 0), (96, o2 ? 2 : 0)], o2 ? 3 : 0),
      'Oxygen': o2 ? 2 : 0,
      'Systolic pressure': s(v.n('sbp').roundToDouble(), const [(90, 3), (100, 2), (110, 1), (219, 0)], 3),
      'Heart rate': s(v.n('hr').roundToDouble(), const [(40, 3), (50, 1), (90, 0), (110, 1), (130, 2)], 3),
      'Consciousness': v.pick('avpu').toInt(),
      'Temperature': s((v.n('temp') * 10).round() / 10, const [(35, 3), (36, 1), (38, 0), (39, 1)], 2),
    };
    final t = parts.values.fold(0, (a, b) => a + b), three = parts.entries.where((e) => e.value == 3).map((e) => e.key).toList();
    final (band, level, act) = t >= 7
        ? ('High', Level.danger, 'Emergency assessment by a team with critical care skills. Monitor continuously.')
        : t >= 5
            ? ('Medium', Level.warn, 'Urgent review by a clinician who can assess acute illness. Observations at least hourly. Think sepsis.')
            : three.isNotEmpty
                ? ('Low to medium', Level.warn, '${three.join(' and ')} alone scores 3: urgent ward-based review, observations at least hourly.')
                : t > 0
                    ? ('Low', Level.ok, 'Nurse-led assessment. Observations every 4 to 6 hours.')
                    : ('Low', Level.ok, 'Observations at least every 12 hours.');
    return Res('$t', unit: 'of 20', band: band, level: level, lines: [act, parts.entries.where((e) => e.value > 0).map((e) => '${e.key} ${e.value}').join(', ')].where((s) => s.isNotEmpty).toList());
  }, 'Royal College of Physicians, NEWS2, 2017', keywords: 'early warning deterioration obs', caution: 'Adults only. Not for pregnancy or under 16.'),
  score('qsofa', 'qSOFA', 'Sepsis and early warning', 'Bedside risk in suspected infection', const [
    Tick('rr', 'Respiratory rate 22 or more'),
    Tick('ms', 'Altered mental state (GCS under 15)'),
    Tick('bp', 'Systolic pressure 100 or less'),
  ], const [
    (0, 'Lower risk', Level.ok, 'Does not exclude sepsis.'),
    (2, 'High risk', Level.danger, 'Look for organ dysfunction, send a lactate and escalate.'),
  ], 'Singer M, JAMA 2016;315:801; Surviving Sepsis Campaign 2026', outOf: 3, caution: 'The 2026 Surviving Sepsis guideline prefers NEWS2 and similar scores to qSOFA for screening.'),
  score('sirs', 'SIRS criteria', 'Sepsis and early warning', 'Systemic inflammatory response', const [
    Tick('t', 'Temperature over 38 or under 36 °C'),
    Tick('hr', 'Heart rate over 90'),
    Tick('rr', 'Respiratory rate over 20, or PaCO₂ under 32 mmHg (4.3 kPa)'),
    Tick('w', 'White cells over 12, under 4, or over 10% bands'),
  ], const [(0, 'SIRS not met', Level.ok, null), (2, 'SIRS met', Level.warn, 'Sensitive but not specific. Look for infection and organ dysfunction.')], 'Bone RC, Chest 1992;101:1644', outOf: 4),
  score('sofa', 'SOFA', 'Sepsis and early warning', 'Organ dysfunction in critical illness', const [
    Pick('resp', 'PaO₂/FiO₂ (mmHg)', {'400 or more': 0, '300 to 399': 1, '200 to 299': 2, '100 to 199 with ventilatory support': 3, 'Under 100 with ventilatory support': 4}, hint: 'Without support, anything under 200 scores 2'),
    Pick('plt', 'Platelets (×10⁹/L)', {'150 or more': 0, '100 to 149': 1, '50 to 99': 2, '20 to 49': 3, 'Under 20': 4}),
    Pick('bili', 'Bilirubin, mg/dL (μmol/L)', {'Under 1.2 (20)': 0, '1.2 to 1.9 (20 to 32)': 1, '2.0 to 5.9 (33 to 101)': 2, '6.0 to 11.9 (102 to 204)': 3, '12 or more (over 204)': 4}),
    Pick('cv', 'Circulation', {
      'MAP 70 or more': 0,
      'MAP under 70': 1,
      'Dobutamine, or dopamine up to 5 μg/kg/min': 2,
      'Dopamine over 5, or (nor)adrenaline up to 0.1': 3,
      'Dopamine over 15, or (nor)adrenaline over 0.1': 4,
    }),
    Pick('gcs', 'GCS', {'15': 0, '13 to 14': 1, '10 to 12': 2, '6 to 9': 3, 'Under 6': 4}),
    Pick('cr', 'Creatinine, mg/dL (μmol/L), or urine output', {
      'Under 1.2 (110)': 0,
      '1.2 to 1.9 (110 to 170)': 1,
      '2.0 to 3.4 (171 to 299)': 2,
      '3.5 to 4.9 (300 to 440), or under 500 mL/day': 3,
      '5.0 or more (over 440), or under 200 mL/day': 4,
    }),
  ], const [
    (0, 'Baseline', Level.ok, 'Sepsis is suspected infection plus a rise of 2 or more from the patient’s baseline.'),
    (2, 'Organ dysfunction', Level.warn, 'A rise of 2 or more from baseline with infection is sepsis. Hospital mortality is over 10%.'),
    (7, 'Marked organ dysfunction', Level.danger, 'A rise of 2 or more from baseline with infection is sepsis. Mortality climbs steeply with the score.'),
  ], 'Vincent JL, Intensive Care Med 1996;22:707; Singer M, JAMA 2016;315:801', outOf: 24, keywords: 'organ failure icu sepsis-3', caution: 'This is the original score. An updated SOFA-2 was published in 2025; check which your unit uses.'),

  // --------------------------------------------------------------- lungs
  score('curb', 'CURB-65', 'Lungs and infection', 'Severity of community-acquired pneumonia', const [
    Tick('c', 'New confusion'),
    Tick('u', 'Urea over 7 mmol/L (BUN over 19 mg/dL)'),
    Tick('r', 'Respiratory rate 30 or more'),
    Tick('b', 'Systolic under 90, or diastolic 60 or less'),
    Tick('a', 'Age 65 or over'),
  ], const [
    (0, 'Low', Level.ok, '30-day mortality under 3%. Consider treating at home.'),
    (2, 'Intermediate', Level.warn, '30-day mortality 3 to 15%. Consider admission.'),
    (3, 'High', Level.danger, '30-day mortality over 15%. Admit, and discuss critical care at 4 or 5.'),
  ], 'Lim WS, Thorax 2003;58:377; NICE NG250', outOf: 5, keywords: 'pneumonia cap'),
  score('centor', 'Centor (McIsaac)', 'Lungs and infection', 'Streptococcal sore throat', const [
    Pick('age', 'Age', {'3 to 14': 1, '15 to 44': 0, '45 or over': -1}),
    Tick('ex', 'Exudate or swelling on the tonsils'),
    Tick('ln', 'Tender front-of-neck lymph nodes'),
    Tick('fe', 'Temperature over 38 °C'),
    Tick('co', 'No cough'),
  ], const [
    (-1, 'Low', Level.ok, 'Strep in under 10%. No test or antibiotic.'),
    (2, 'Intermediate', Level.warn, 'Strep in 11 to 17%. Rapid test or culture where available.'),
    (3, 'Higher', Level.warn, 'Strep in 28 to 35%. Test, and treat if positive.'),
    (4, 'High', Level.danger, 'Strep in about half. Test or consider treating.'),
  ], 'McIsaac WJ, CMAJ 1998;158:75', keywords: 'tonsillitis pharyngitis strep'),
  score('stopbang', 'STOP-BANG', 'Lungs and infection', 'Screening for obstructive sleep apnoea', const [
    Tick('s', 'Snores loudly'),
    Tick('t', 'Tired in the daytime'),
    Tick('o', 'Someone has seen them stop breathing'),
    Tick('p', 'High blood pressure, or treated for it'),
    Tick('b', 'BMI over 35'),
    Tick('a', 'Over 50'),
    Tick('n', 'Neck over 40 cm'),
    Tick('g', 'Male'),
  ], const [(0, 'Low risk', Level.ok, null), (3, 'Intermediate risk', Level.warn, null), (5, 'High risk', Level.danger, 'Tell the anaesthetist, and refer for a sleep study.')], 'Chung F, Anesthesiology 2008;108:812; Chung F, Chest 2016;149:631', outOf: 8, keywords: 'osa anaesthesia'),

  // --------------------------------------------------------------- brain
  score('gcs', 'Glasgow Coma Scale', 'Brain', 'Eye, verbal and motor response', const [
    Pick('e', 'Eyes open', {'4 On their own': 4, '3 To sound': 3, '2 To pressure': 2, '1 Not at all': 1}),
    Pick('v', 'Verbal', {'5 Orientated': 5, '4 Confused': 4, '3 Words': 3, '2 Sounds': 2, '1 None': 1}),
    Pick('m', 'Best motor', {'6 Obeys commands': 6, '5 Localises': 5, '4 Normal flexion (withdraws)': 4, '3 Abnormal flexion': 3, '2 Extension': 2, '1 None': 1}),
  ], const [
    (3, 'Severe', Level.danger, 'At 8 or below, assess the airway: they may not protect it.'),
    (9, 'Moderate', Level.warn, null),
    (13, 'Mild', Level.warn, null),
    (15, 'Fully conscious', Level.ok, null),
  ], 'Teasdale G, Jennett B, Lancet 1974;2:81; glasgowcomascale.org', outOf: 15, keywords: 'consciousness head injury coma', extra: (v, t) => ['E${v.pick('e')} V${v.pick('v')} M${v.pick('m')}. Report the parts, not only the total.']),
  score('nihss', 'NIH Stroke Scale', 'Brain', 'Severity of acute stroke', const [
    Pick('1a', '1a  Level of consciousness', {'0 Alert': 0, '1 Drowsy': 1, '2 Stuporous': 2, '3 Coma': 3}),
    Pick('1b', '1b  Month and age', {'0 Both right': 0, '1 One right': 1, '2 Neither': 2}),
    Pick('1c', '1c  Open and close eyes, grip', {'0 Both': 0, '1 One': 1, '2 Neither': 2}),
    Pick('2', '2  Horizontal gaze', {'0 Normal': 0, '1 Partial palsy': 1, '2 Forced deviation': 2}),
    Pick('3', '3  Visual fields', {'0 Normal': 0, '1 Partial hemianopia': 1, '2 Complete hemianopia': 2, '3 Bilateral, blind': 3}),
    Pick('4', '4  Facial palsy', {'0 None': 0, '1 Minor': 1, '2 Partial': 2, '3 Complete': 3}),
    Pick('5a', '5a  Left arm, 10 seconds', {'0 No drift': 0, '1 Drift': 1, '2 Some effort against gravity': 2, '3 No effort against gravity': 3, '4 No movement': 4}),
    Pick('5b', '5b  Right arm, 10 seconds', {'0 No drift': 0, '1 Drift': 1, '2 Some effort against gravity': 2, '3 No effort against gravity': 3, '4 No movement': 4}),
    Pick('6a', '6a  Left leg, 5 seconds', {'0 No drift': 0, '1 Drift': 1, '2 Some effort against gravity': 2, '3 No effort against gravity': 3, '4 No movement': 4}),
    Pick('6b', '6b  Right leg, 5 seconds', {'0 No drift': 0, '1 Drift': 1, '2 Some effort against gravity': 2, '3 No effort against gravity': 3, '4 No movement': 4}),
    Pick('7', '7  Limb ataxia', {'0 Absent': 0, '1 One limb': 1, '2 Two limbs': 2}),
    Pick('8', '8  Sensation', {'0 Normal': 0, '1 Mild to moderate loss': 1, '2 Severe loss': 2}),
    Pick('9', '9  Language', {'0 Normal': 0, '1 Mild to moderate aphasia': 1, '2 Severe aphasia': 2, '3 Mute, global aphasia': 3}),
    Pick('10', '10  Dysarthria', {'0 Normal': 0, '1 Mild to moderate': 1, '2 Severe': 2}),
    Pick('11', '11  Extinction, inattention', {'0 None': 0, '1 One modality': 1, '2 More than one': 2}),
  ], const [
    (0, 'No deficit scored', Level.ok, null),
    (1, 'Minor', Level.warn, 'A low score can still be disabling, and posterior circulation strokes score low.'),
    (5, 'Moderate', Level.warn, null),
    (16, 'Moderate to severe', Level.danger, null),
    (21, 'Severe', Level.danger, null),
  ], 'Brott T, Stroke 1989;20:864; NINDS', outOf: 42, keywords: 'nihss thrombolysis thrombectomy'),
  score('abcd2', 'ABCD² score', 'Brain', 'Early stroke risk after TIA', const [
    Tick('a', 'Age 60 or over'),
    Tick('b', 'Blood pressure 140/90 or higher'),
    Pick('c', 'Clinical features', {'Other': 0, 'Speech disturbance without weakness': 1, 'One-sided weakness': 2}),
    Pick('d', 'Duration', {'Under 10 minutes': 0, '10 to 59 minutes': 1, '60 minutes or more': 2}),
    Tick('dm', 'Diabetes'),
  ], const [
    (0, 'Low', Level.ok, '2-day stroke risk about 1%.'),
    (4, 'Moderate', Level.warn, '2-day stroke risk about 4%.'),
    (6, 'High', Level.danger, '2-day stroke risk about 8%.'),
  ], 'Johnston SC, Lancet 2007;369:283; NICE NG128', outOf: 7, keywords: 'tia stroke', caution: 'NICE advises against using this to decide urgency: refer every suspected TIA for specialist review within 24 hours.'),
  score('cthead', 'Canadian CT Head Rule', 'Brain', 'Who needs a CT after minor head injury', const [
    Tick('g', 'GCS under 15 two hours after injury', 10),
    Tick('o', 'Suspected open or depressed skull fracture', 10),
    Tick('b', 'Any sign of basal skull fracture', 10),
    Tick('v', 'Vomited twice or more', 10),
    Tick('a', 'Age 65 or over', 10),
    Tick('am', 'Amnesia for 30 minutes or more before impact'),
    Tick('m', 'Dangerous mechanism (pedestrian, ejected, fall over 3 feet or 5 stairs)'),
  ], const [
    (0, 'CT not needed by this rule', Level.ok, null),
    (1, 'CT: medium risk', Level.warn, 'At risk of brain injury on CT.'),
    (10, 'CT: high risk', Level.danger, 'At risk of needing neurosurgery.'),
  ], 'Stiell IG, Lancet 2001;357:1391', keywords: 'head injury trauma scan', caution: 'Only for GCS 13 to 15 with witnessed loss of consciousness, amnesia or confusion. Not for under 16s, anticoagulants, bleeding disorders or seizures.'),

  // --------------------------------------------------------------- liver
  score('cp', 'Child–Pugh', 'Liver and gut', 'Severity of cirrhosis', const [
    Pick('b', 'Bilirubin, mg/dL (μmol/L)', {'Under 2 (34)': 1, '2 to 3 (34 to 50)': 2, 'Over 3 (50)': 3}),
    Pick('a', 'Albumin, g/dL (g/L)', {'Over 3.5 (35)': 1, '2.8 to 3.5 (28 to 35)': 2, 'Under 2.8 (28)': 3}),
    Pick('i', 'INR', {'Under 1.7': 1, '1.7 to 2.3': 2, 'Over 2.3': 3}),
    Pick('as', 'Ascites', {'None': 1, 'Mild, or controlled': 2, 'Moderate to severe': 3}),
    Pick('e', 'Encephalopathy', {'None': 1, 'Grade 1 to 2': 2, 'Grade 3 to 4': 3}),
  ], const [
    (5, 'Class A', Level.ok, 'Well compensated.'),
    (7, 'Class B', Level.warn, 'Significant functional compromise.'),
    (10, 'Class C', Level.danger, 'Decompensated.'),
  ], 'Pugh RNH, Br J Surg 1973;60:646', outOf: 15, keywords: 'cirrhosis'),
  Calc('meld', 'MELD 3.0 and MELD-Na', 'Liver and gut', 'Priority for liver transplant', const [_sex, _bili, _inr, _cr, _na, _alb, Tick('hd', 'Dialysis twice or more in the last week')], (v) {
    final b = max(1.0, v.n('bili')), i = max(1.0, v.n('inr')), hd = v.on('hd');
    final cr3 = hd ? 3.0 : v.n('cr').clamp(1.0, 3.0), na = v.n('na').clamp(125.0, 137.0), alb = v.n('alb').clamp(1.5, 3.5);
    final m3 = (v.female ? 1.33 : 0) + 4.56 * ln(b) + .82 * (137 - na) - .24 * (137 - na) * ln(b) + 9.09 * ln(i) + 11.14 * ln(cr3) + 1.85 * (3.5 - alb) - 1.83 * (3.5 - alb) * ln(cr3) + 6;
    final cr4 = hd ? 4.0 : v.n('cr').clamp(1.0, 4.0);
    final m = double.parse((3.78 * ln(b) + 11.2 * ln(i) + 9.57 * ln(cr4) + 6.43).toStringAsFixed(1));
    final mna = m > 11 ? m + 1.32 * (137 - na) - .033 * m * (137 - na) : m;
    final r = m3.round().clamp(6, 40);
    return Res('$r', unit: 'MELD 3.0', band: r >= 30 ? 'Very high' : (r >= 15 ? 'Consider transplant referral' : 'Lower'), level: r >= 30 ? Level.danger : (r >= 15 ? Level.warn : Level.ok), lines: ['MELD-Na: ${mna.round().clamp(6, 40)}', 'Original MELD: ${m.round().clamp(6, 40)}']);
  }, 'Kim WR, Gastroenterology 2021;161:1887; Kamath PS, Hepatology 2001;33:464', keywords: 'cirrhosis transplant'),
  Calc('fib4', 'FIB-4', 'Liver and gut', 'Screening for advanced liver fibrosis', const [_age, Num('ast', 'AST', 'U/L', min: 5, max: 5000, lab: 'ast'), Num('alt', 'ALT', 'U/L', min: 5, max: 5000, lab: 'alt'), Num('plt', 'Platelets', '×10⁹/L', min: 5, max: 1000, lab: 'plt')], (v) {
    final f = rnd(v.age * v.n('ast') / (v.n('plt') * sqrt(v.n('alt'))), 2), low = v.age >= 65 ? 2.0 : 1.3;
    return Res(fmt(f, 2), band: f < low ? 'Advanced fibrosis unlikely' : (f > 2.67 ? 'Advanced fibrosis likely' : 'Indeterminate'), level: f < low ? Level.ok : (f > 2.67 ? Level.danger : Level.warn), lines: ['Cut-offs: ${fmt(low, 1)} and 2.67${v.age >= 65 ? ' (lower limit raised from age 65)' : ''}.', if (f >= low) 'Next step is usually elastography.', if (v.age < 35) 'Less reliable under 35.']);
  }, 'Sterling RK, Hepatology 2006;43:1317; McPherson S, Am J Gastroenterol 2017;112:740', keywords: 'nafld masld fibrosis'),
  Calc('gbs', 'Glasgow–Blatchford', 'Liver and gut', 'Upper GI bleed: who can go home', const [
    _sex,
    _bun,
    Num('hb', 'Haemoglobin', 'g/dL', si: 'g/L', factor: 10, min: 2, max: 22, lab: 'hb'),
    _sbp,
    Tick('hr', 'Heart rate 100 or over'),
    Tick('mel', 'Melaena'),
    Tick('syn', 'Syncope', 2),
    Tick('liv', 'Liver disease', 2),
    Tick('hf', 'Heart failure', 2),
  ], (v) {
    final urea = rnd(v.n('urea') * .357, 1), hb = rnd(v.n('hb'), 1), bp = v.n('sbp');
    var t = urea >= 25 ? 6 : (urea >= 10 ? 4 : (urea >= 8 ? 3 : (urea >= 6.5 ? 2 : 0)));
    t += v.female ? (hb < 10 ? 6 : (hb < 12 ? 1 : 0)) : (hb < 10 ? 6 : (hb < 12 ? 3 : (hb < 13 ? 1 : 0)));
    t += bp < 90 ? 3 : (bp < 100 ? 2 : (bp < 110 ? 1 : 0));
    t += [if (v.on('hr')) 1, if (v.on('mel')) 1, if (v.on('syn')) 2, if (v.on('liv')) 2, if (v.on('hf')) 2].fold(0, (a, b) => a + b);
    return Res('$t', unit: 'of 23', band: t <= 1 ? 'Very low risk' : (t >= 7 ? 'High risk' : 'Needs admission'), level: t <= 1 ? Level.ok : (t >= 7 ? Level.danger : Level.warn), lines: [t <= 1 ? 'Outpatient endoscopy is reasonable.' : 'Endoscopy within 24 hours of admission.', if (t >= 7) 'Likely to need endoscopic treatment.']);
  }, 'Blatchford O, Lancet 2000;356:1318; Stanley AJ, BMJ 2017;356:i6432', keywords: 'gi bleed haematemesis endoscopy'),
  score('bisap', 'BISAP', 'Liver and gut', 'Early severity of acute pancreatitis', const [
    Tick('b', 'Urea over 8.9 mmol/L (BUN over 25 mg/dL)'),
    Tick('i', 'Impaired mental state'),
    Tick('s', '2 or more SIRS criteria'),
    Tick('a', 'Over 60'),
    Tick('p', 'Pleural effusion'),
  ], const [(0, 'Lower risk', Level.ok, 'Mortality under 2%.'), (3, 'High risk', Level.danger, 'Mortality 5 to 20% or more. Consider high dependency.')], 'Wu BU, Gut 2008;57:1698', outOf: 5, keywords: 'pancreatitis ranson'),
  Calc('maddrey', 'Maddrey score', 'Liver and gut', 'Alcohol-related hepatitis', const [Num('pt', 'Prothrombin time', 's', min: 9, max: 100), Num('ctl', 'Control', 's', min: 9, max: 16, initial: 12), _bili], (v) {
    final d = rnd(4.6 * (v.n('pt') - v.n('ctl')) + v.n('bili'), 1);
    return Res(fmt(d), band: d >= 32 ? 'Severe' : 'Not severe', level: d >= 32 ? Level.danger : Level.ok, lines: ['At 32 or more, consider prednisolone 40 mg a day if there is no infection or bleeding, and check the Lille score on day 7.']);
  }, 'Maddrey WC, Gastroenterology 1978;75:193; EASL 2018', keywords: 'alcoholic hepatitis discriminant function'),
  score('alvarado', 'Alvarado score', 'Liver and gut', 'Likelihood of appendicitis', const [
    Tick('m', 'Pain moved to the right iliac fossa'),
    Tick('a', 'Anorexia'),
    Tick('n', 'Nausea or vomiting'),
    Tick('t', 'Right iliac fossa tenderness', 2),
    Tick('r', 'Rebound tenderness'),
    Tick('e', 'Temperature 37.3 °C or more'),
    Tick('l', 'White cells over 10', 2),
    Tick('s', 'Neutrophils over 75% (left shift)'),
  ], const [
    (0, 'Unlikely', Level.ok, 'Look for another cause. Bring them back if it changes.'),
    (5, 'Possible', Level.warn, 'Observe and image.'),
    (7, 'Likely', Level.danger, 'Surgical review.'),
  ], 'Alvarado A, Ann Emerg Med 1986;15:557; Ohle R, BMC Med 2011;9:139', outOf: 10, keywords: 'appendix mantrels'),

  // --------------------------------------------------------------- blood
  Calc('anc', 'Absolute neutrophil count', 'Blood and metabolic', 'From the differential', const [Num('wbc', 'White cells', '×10⁹/L', min: .1, max: 200, lab: 'wbc'), Num('p', 'Neutrophils', '%', min: 0, max: 100), Num('b', 'Bands', '%', min: 0, max: 100, initial: 0)], (v) {
    final a = rnd(v.n('wbc') * (v.n('p') + v.n('b')) / 100, 2);
    return Res(fmt(a, 2), unit: '×10⁹/L', band: a < .5 ? 'Severe neutropenia' : (a < 1 ? 'Moderate neutropenia' : (a < 1.5 ? 'Mild neutropenia' : 'Not neutropenic')), level: a < .5 ? Level.danger : (a < 1.5 ? Level.warn : Level.ok), lines: [if (a < .5) 'With a fever of 38 °C or more this is neutropenic sepsis until proven otherwise: antibiotics within the hour.']);
  }, 'NCI CTCAE; IDSA 2010; NICE CG151', keywords: 'neutropenic sepsis chemotherapy'),
  Calc('ganzoni', 'Iron deficit', 'Blood and metabolic', 'Ganzoni formula, for IV iron', const [_wt, Num('hb', 'Haemoglobin', 'g/dL', si: 'g/L', factor: 10, min: 3, max: 18, lab: 'hb'), Num('target', 'Target haemoglobin', 'g/dL', si: 'g/L', factor: 10, min: 10, max: 17, initial: 15), Num('store', 'Iron for stores', 'mg', min: 0, max: 1000, initial: 500)],
      (v) => Res(fmt(max(0, v.n('wt') * (v.n('target') - v.n('hb')) * 2.4 + v.n('store')), 0), unit: 'mg of iron', lines: ['Use ideal weight in obesity. Check the maximum single dose for your product.']), 'Ganzoni AM, Schweiz Med Wochenschr 1970;100:301', keywords: 'anaemia iv iron ferric'),
  Calc('ldl', 'LDL (Friedewald)', 'Blood and metabolic', 'From a lipid profile', const [
    Num('chol', 'Total cholesterol', 'mg/dL', si: 'mmol/L', factor: .02586, min: 50, max: 800, lab: 'chol'),
    Num('hdl', 'HDL', 'mg/dL', si: 'mmol/L', factor: .02586, min: 5, max: 150),
    Num('tg', 'Triglycerides', 'mg/dL', si: 'mmol/L', factor: .01129, min: 20, max: 3000, lab: 'tg'),
  ], (v) {
    final n = v.n('chol') - v.n('hdl');
    if (v.n('tg') >= 400) return Res(fmt(n, 0), unit: 'mg/dL non-HDL', band: 'Triglycerides too high for LDL', level: Level.warn, lines: ['Above 400 mg/dL (4.5 mmol/L) this formula fails. Ask for a direct LDL.', '${fmt(n * .02586, 1)} mmol/L non-HDL']);
    final l = n - v.n('tg') / 5;
    return Res(fmt(l, 0), unit: 'mg/dL', lines: ['${fmt(l * .02586, 1)} mmol/L', 'Non-HDL ${fmt(n, 0)} mg/dL (${fmt(n * .02586, 1)} mmol/L)']);
  }, 'Friedewald WT, Clin Chem 1972;18:499', keywords: 'cholesterol lipid'),
  Calc('eag', 'HbA1c to average glucose', 'Blood and metabolic', 'And to IFCC units', const [Num('a1c', 'HbA1c', '%', min: 3.5, max: 20, lab: 'a1c')], (v) {
    final a = v.n('a1c'), g = 28.7 * a - 46.7;
    return Res(fmt(g, 0), unit: 'mg/dL', band: a >= 6.5 ? 'Diabetes range' : (a >= 5.7 ? 'Prediabetes range (ADA)' : 'Below prediabetes range'), level: a >= 6.5 ? Level.danger : (a >= 5.7 ? Level.warn : Level.ok), lines: ['${fmt(g * .0555, 1)} mmol/L', 'HbA1c ${fmt((a - 2.15) * 10.929, 0)} mmol/mol']);
  }, 'Nathan DM, Diabetes Care 2008;31:1473', keywords: 'diabetes ifcc'),
  Calc('homa', 'HOMA-IR', 'Blood and metabolic', 'Insulin resistance from fasting bloods', const [Num('glu', 'Fasting glucose', 'mg/dL', si: 'mmol/L', factor: .0555, min: 40, max: 400), Num('ins', 'Fasting insulin', 'μU/mL', min: .5, max: 300)], (v) {
    final h = rnd(v.n('glu') * v.n('ins') / 405, 2);
    return Res(fmt(h, 2), band: h > 2.5 ? 'Suggests insulin resistance' : null, level: h > 2.5 ? Level.warn : Level.info, lines: ['There is no agreed cut-off: 2 to 2.5 is common and varies by population and assay.']);
  }, 'Matthews DR, Diabetologia 1985;28:412', keywords: 'pcos insulin'),

  // ---------------------------------------------------------- obstetrics
  Calc('edd', 'Due date and gestation', 'Obstetrics', 'From the last period', const [Day('lmp', 'First day of last period'), Num('cyc', 'Cycle length', 'days', min: 21, max: 40, initial: 28)], (v) {
    final l = v.day('lmp'), adj = (v.n('cyc') - 28).round();
    DateTime plus(int d) => DateTime(l.year, l.month, l.day + d + adj);
    final now = DateTime.now();
    final days = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(l.year, l.month, l.day)).inDays - adj;
    return Res(fmtDate(plus(280)), lines: [
      if (days >= 0 && days <= 308) 'On ${fmtDate(now)}: ${days ~/ 7} weeks ${days % 7} days' else 'Check the date: that would be ${days ~/ 7} weeks.',
      'First-trimester scan window: ${fmtDate(plus(11 * 7))} to ${fmtDate(plus(13 * 7 + 6))}',
      'Anomaly scan: ${fmtDate(plus(18 * 7))} to ${fmtDate(plus(20 * 7 + 6))}',
      'Term (37 weeks): ${fmtDate(plus(37 * 7))}',
    ]);
  }, 'Naegele’s rule; ACOG Committee Opinion 700', keywords: 'pregnancy lmp naegele gestational age', caution: 'A first-trimester scan is more accurate and replaces this date if they differ by more than a few days.'),
  score('bishop', 'Bishop score', 'Obstetrics', 'Readiness for induction', const [
    Pick('d', 'Dilatation', {'Closed': 0, '1 to 2 cm': 1, '3 to 4 cm': 2, '5 cm or more': 3}),
    Pick('e', 'Effacement', {'0 to 30%': 0, '40 to 50%': 1, '60 to 70%': 2, '80% or more': 3}),
    Pick('s', 'Station', {'−3': 0, '−2': 1, '−1 or 0': 2, '+1 or +2': 3}),
    Pick('c', 'Consistency', {'Firm': 0, 'Medium': 1, 'Soft': 2}),
    Pick('p', 'Position', {'Posterior': 0, 'Mid': 1, 'Anterior': 2}),
  ], const [
    (0, 'Unfavourable', Level.warn, 'Cervical ripening is usually needed first.'),
    (7, 'Borderline', Level.warn, null),
    (8, 'Favourable', Level.ok, 'Induction is about as likely to succeed as spontaneous labour.'),
  ], 'Bishop EH, Obstet Gynecol 1964;24:266', outOf: 13, keywords: 'labour induction cervix'),

  // ------------------------------------------------------------ children
  Calc('paeds', 'Paediatric emergency', 'Children and newborns', 'Weight, tube, energy and drug doses from age', const [Num('y', 'Age, whole years', 'years', min: 1, max: 12), Num('wt', 'Weight if known', 'kg', min: 5, max: 70, optional: true)], (v) {
    final y = v.n('y'), known = v.opt('wt');
    final w = known ?? (y <= 5 ? 2 * y + 8 : 3 * y + 7);
    return Res(fmt(w, 1), unit: known == null ? 'kg, estimated' : 'kg', lines: [
      'Shock: ${fmt(4 * w, 0)} J (4 J/kg)',
      'Adrenaline 1 in 10,000, IV or IO, in cardiac arrest: ${fmt(.1 * w, 1)} mL (10 μg/kg)',
      'Fluid bolus: ${fmt(10 * w, 0)} mL (10 mL/kg), then reassess',
      'Glucose 10%: ${fmt(2 * w, 0)} mL (2 mL/kg)',
      'Tracheal tube: ${fmt(y / 4 + 3.5, 1)} mm cuffed, ${fmt(y / 4 + 4, 1)} mm uncuffed, ${fmt(y / 2 + 12, 1)} cm at the lips',
    ]);
  }, 'APLS weight formulae; Resuscitation Council UK paediatric guidelines', keywords: 'apls wetflag child resus', caution: 'Use a measured weight or a length-based tape if you can. Check every dose against your local chart.'),
  score('apgar', 'Apgar score', 'Children and newborns', 'At 1, 5 and 10 minutes', const [
    Pick('a', 'Appearance', {'Blue or pale all over': 0, 'Pink body, blue limbs': 1, 'Pink all over': 2}),
    Pick('p', 'Pulse', {'Absent': 0, 'Under 100': 1, '100 or more': 2}),
    Pick('g', 'Grimace', {'No response': 0, 'Grimace': 1, 'Cries, pulls away': 2}),
    Pick('ac', 'Activity', {'Floppy': 0, 'Some flexion': 1, 'Active': 2}),
    Pick('r', 'Respiration', {'Absent': 0, 'Slow, irregular': 1, 'Good cry': 2}),
  ], const [(0, 'Low', Level.danger, null), (4, 'Moderately abnormal', Level.warn, null), (7, 'Reassuring', Level.ok, null)], 'Apgar V, Curr Res Anesth Analg 1953;32:260; AAP/ACOG 2015', outOf: 10, keywords: 'newborn neonatal', caution: 'Don’t wait for the score before starting resuscitation.'),

  // ------------------------------------------------------- mental health
  score('phq9', 'PHQ-9', 'Mental health', 'Depression over the last 2 weeks', const [
    Pick('1', 'Little interest or pleasure in doing things', _phq),
    Pick('2', 'Feeling down, depressed or hopeless', _phq),
    Pick('3', 'Trouble sleeping, or sleeping too much', _phq),
    Pick('4', 'Tired, or little energy', _phq),
    Pick('5', 'Poor appetite or overeating', _phq),
    Pick('6', 'Feeling bad about yourself, or a failure', _phq),
    Pick('7', 'Trouble concentrating', _phq),
    Pick('8', 'Moving or speaking slowly, or being restless', _phq),
    Pick('9', 'Thoughts of being better off dead or of self-harm', _phq),
  ], const [
    (0, 'Minimal', Level.ok, null),
    (5, 'Mild', Level.warn, null),
    (10, 'Moderate', Level.warn, null),
    (15, 'Moderately severe', Level.danger, null),
    (20, 'Severe', Level.danger, null),
  ], 'Kroenke K, J Gen Intern Med 2001;16:606', outOf: 27, keywords: 'depression', extra: (v, t) => [if (v.pick('9') > 0) 'Question 9 is positive. Assess suicide risk now, whatever the total.']),
  score('gad7', 'GAD-7', 'Mental health', 'Anxiety over the last 2 weeks', const [
    Pick('1', 'Feeling nervous, anxious or on edge', _phq),
    Pick('2', 'Not being able to stop or control worrying', _phq),
    Pick('3', 'Worrying too much about different things', _phq),
    Pick('4', 'Trouble relaxing', _phq),
    Pick('5', 'Being so restless it’s hard to sit still', _phq),
    Pick('6', 'Easily annoyed or irritable', _phq),
    Pick('7', 'Afraid something awful might happen', _phq),
  ], const [(0, 'Minimal', Level.ok, null), (5, 'Mild', Level.warn, null), (10, 'Moderate', Level.warn, null), (15, 'Severe', Level.danger, null)], 'Spitzer RL, Arch Intern Med 2006;166:1092', outOf: 21, keywords: 'anxiety'),
  score('auditc', 'AUDIT-C', 'Mental health', 'Screening for harmful drinking', const [
    Pick('1', 'How often do they drink?', {'Never': 0, 'Monthly or less': 1, '2 to 4 times a month': 2, '2 to 3 times a week': 3, '4 or more times a week': 4}),
    Pick('2', 'Drinks on a typical day', {'1 or 2, or none': 0, '3 or 4': 1, '5 or 6': 2, '7 to 9': 3, '10 or more': 4}),
    Pick('3', '6 or more on one occasion', {'Never': 0, 'Less than monthly': 1, 'Monthly': 2, 'Weekly': 3, 'Daily or almost': 4}),
  ], const [
    (0, 'Lower risk', Level.ok, null),
    (3, 'Positive in women', Level.warn, 'Counts as positive from 3 in women and 4 in men. Go on to the full AUDIT.'),
    (4, 'Positive', Level.warn, 'Go on to the full AUDIT.'),
    (8, 'High risk', Level.danger, 'Assess for dependence and withdrawal risk.'),
  ], 'Bush K, Arch Intern Med 1998;158:1789', outOf: 12, keywords: 'alcohol cage'),
  score('cage', 'CAGE', 'Mental health', 'Four questions about alcohol', const [
    Pick('c', 'Felt you should cut down?', _yesNo2),
    Pick('a', 'Annoyed by people criticising your drinking?', _yesNo2),
    Pick('g', 'Felt guilty about drinking?', _yesNo2),
    Pick('e', 'Ever had an eye-opener first thing?', _yesNo2),
  ], const [(0, 'Negative', Level.ok, null), (1, 'Ask more', Level.warn, null), (2, 'Positive', Level.danger, 'Two or more suggests an alcohol problem.')], 'Ewing JA, JAMA 1984;252:1905', outOf: 4, keywords: 'alcohol'),
];

final calcById = {for (final c in calculators) c.id: c};

String _delta(double ag, double hco3) {
  final r = (ag - 12) / (24 - hco3);
  final what = r < .4
      ? 'mainly a normal-gap (hyperchloraemic) acidosis'
      : r < 1
          ? 'a raised-gap and a normal-gap acidosis together'
          : r <= 2
              ? 'a pure raised-gap acidosis'
              : 'an added metabolic alkalosis, or a bicarbonate that was high to begin with';
  return 'Delta ratio ${fmt(r, 1)}: suggests $what.';
}

/// Stepwise acid–base reading: internal consistency, primary disorder,
/// expected compensation, then the gap.
Res interpretGas(double ph, double co2, double hco3, {double? na, double? cl, double? alb}) {
  // Values typed in kPa arrive with a tail: 6.0 kPa must not read as over 45.
  co2 = rnd(co2, 1);
  final lines = <String>[];
  String range(double a, double b) => '${fmt(a, 0)} to ${fmt(b, 0)}';
  final fits = 6.1 + log10(hco3 / (.0307 * co2));
  final String head;
  var level = Level.warn;

  void metAcidosis() {
    final e = 1.5 * hco3 + 8;
    lines.add('Expected PaCO₂ (Winter’s): ${range(e - 2, e + 2)} mmHg.');
    lines.add(co2 > e + 2
        ? 'PaCO₂ is higher than that: respiratory acidosis as well. They may be tiring.'
        : co2 < e - 2
            ? 'PaCO₂ is lower than that: respiratory alkalosis as well.'
            : 'Respiratory compensation is appropriate.');
  }

  void metAlkalosis() {
    final e = .7 * (hco3 - 24) + 40;
    lines.add('Expected PaCO₂: ${range(e - 5, e + 5)} mmHg.');
    lines.add(co2 > e + 5
        ? 'PaCO₂ is higher than that: respiratory acidosis as well.'
        : co2 < e - 5
            ? 'PaCO₂ is lower than that: respiratory alkalosis as well.'
            : 'Respiratory compensation is appropriate.');
  }

  void respiratory({required bool acidosis}) {
    final d = (co2 - 40).abs() / 10;
    final acute = acidosis ? 24 + d : 24 - 2 * d, chronic = acidosis ? 24 + 4 * d : 24 - 4.5 * d;
    lines.add('Expected bicarbonate: about ${fmt(acute, 0)} if acute, ${fmt(chronic, 0)} if chronic.');
    final lo = min(acute, chronic) - 2, hi = max(acute, chronic) + 2;
    lines.add(hco3 < lo
        ? 'Bicarbonate is lower than either: metabolic acidosis as well.'
        : hco3 > hi
            ? 'Bicarbonate is higher than either: metabolic alkalosis as well.'
            : (hco3 - acute).abs() <= 2 && (hco3 - acute).abs() <= (hco3 - chronic).abs()
                ? 'Fits an acute disorder.'
                : (hco3 - chronic).abs() <= 2
                    ? 'Fits a chronic, compensated disorder.'
                    : 'In between: acute on chronic, or still compensating.');
  }

  if (ph < 7.35) {
    level = ph < 7.2 ? Level.danger : Level.warn;
    if (hco3 < 22 && co2 > 45) {
      head = 'Mixed metabolic and respiratory acidosis';
      level = Level.danger;
    } else if (hco3 < 22) {
      head = 'Metabolic acidosis';
      metAcidosis();
    } else if (co2 > 45) {
      head = 'Respiratory acidosis';
      respiratory(acidosis: true);
    } else {
      head = 'Acidaemia, cause unclear';
    }
  } else if (ph > 7.45) {
    level = ph > 7.6 ? Level.danger : Level.warn;
    if (hco3 > 26 && co2 < 35) {
      head = 'Mixed metabolic and respiratory alkalosis';
    } else if (hco3 > 26) {
      head = 'Metabolic alkalosis';
      metAlkalosis();
    } else if (co2 < 35) {
      head = 'Respiratory alkalosis';
      respiratory(acidosis: false);
    } else {
      head = 'Alkalaemia, cause unclear';
    }
  } else if (co2 >= 35 && co2 <= 45 && hco3 >= 22 && hco3 <= 26) {
    head = 'Normal';
    level = Level.ok;
  } else if (co2 > 45 && hco3 > 26) {
    head = 'Normal pH, high PaCO₂ and bicarbonate';
    lines.add('Compensated respiratory acidosis, or respiratory acidosis with metabolic alkalosis.');
  } else if (co2 < 35 && hco3 < 22) {
    head = 'Normal pH, low PaCO₂ and bicarbonate';
    lines.add('Compensated respiratory alkalosis, or respiratory alkalosis with metabolic acidosis (think salicylates, sepsis).');
  } else {
    head = 'Near normal';
    level = Level.info;
  }

  if (na != null && cl != null) {
    final raw = na - cl - hco3, g = alb == null ? raw : raw + 2.5 * (4 - alb);
    lines.add('Anion gap ${fmt(g, 0)}${alb == null ? '' : ' (corrected for albumin)'}: ${g > 12 ? 'raised' : 'not raised'}.');
    if (g > 12 && hco3 < 24) lines.add(_delta(g, hco3));
    if (g > 12 && ph >= 7.35) lines.add('A raised gap means there is a metabolic acidosis even though the pH isn’t low.');
  }
  if ((fits - ph).abs() > .08) {
    lines.insert(0, 'These three values don’t fit together (this PaCO₂ and bicarbonate would give a pH of ${fits.toStringAsFixed(2)}). Recheck them.');
    level = Level.danger;
  }
  return Res(head, level: level, lines: lines);
}
