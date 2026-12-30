/// Common blood tests with adult reference intervals.
///
/// Intervals vary between laboratories; these are typical adult values and the
/// app says so wherever it flags a result. Stored values are always in [unit]
/// (conventional); [si] and [factor] convert for display.
class LabTest {
  const LabTest(this.key, this.name, this.group, this.unit, this.low, this.high,
      {this.si, this.factor = 1, this.dp = 1, this.siDp, this.lowF, this.highF, this.critLow, this.critHigh});

  final String key, name, group, unit;
  final double low, high;
  final double? lowF, highF, critLow, critHigh;
  final String? si;
  final double factor;
  final int dp;
  final int? siDp;

  String unitFor(bool useSi) => useSi && si != null ? si! : unit;
  double show(double v, bool useSi) => useSi && si != null ? v * factor : v;
  double store(double v, bool useSi) => useSi && si != null ? v / factor : v;
  int dpFor(bool useSi) => useSi && si != null ? (siDp ?? dp) : dp;

  ({double low, double high}) range(String? sex) {
    final f = sex != null && sex.toLowerCase().startsWith('f');
    return (low: f ? lowF ?? low : low, high: f ? highF ?? high : high);
  }

  /// Compared as shown on screen, so a value printed the same as the limit is
  /// never flagged: 7.8 mmol/L is stored as 140.5 mg/dL, just past 140.
  Flag flag(double v, String? sex, {required bool si}) {
    final r = range(sex);
    double seen(double x) => double.parse(show(x, si).toStringAsFixed(dpFor(si)));
    final x = seen(v);
    if (critLow != null && x <= seen(critLow!)) return Flag.critLow;
    if (critHigh != null && x >= seen(critHigh!)) return Flag.critHigh;
    if (x < seen(r.low)) return Flag.low;
    if (x > seen(r.high)) return Flag.high;
    return Flag.normal;
  }
}

enum Flag {
  critLow('LL'),
  low('L'),
  normal(''),
  high('H'),
  critHigh('HH');

  const Flag(this.mark);
  final String mark;
  bool get abnormal => this != normal;
  bool get critical => this == critLow || this == critHigh;
}

const labTests = <LabTest>[
  LabTest('hb', 'Haemoglobin', 'Full blood count', 'g/dL', 13.0, 17.0, si: 'g/L', factor: 10, siDp: 0, lowF: 12.0, highF: 15.5, critLow: 7, critHigh: 20),
  LabTest('wbc', 'White cells', 'Full blood count', '×10⁹/L', 4.0, 11.0, critLow: 1.5, critHigh: 50),
  LabTest('neut', 'Neutrophils', 'Full blood count', '×10⁹/L', 2.0, 7.5, critLow: .5),
  LabTest('lymph', 'Lymphocytes', 'Full blood count', '×10⁹/L', 1.0, 4.0),
  LabTest('plt', 'Platelets', 'Full blood count', '×10⁹/L', 150, 400, dp: 0, critLow: 30, critHigh: 1000),
  LabTest('hct', 'Haematocrit', 'Full blood count', '%', 40, 50, lowF: 36, highF: 46),
  LabTest('mcv', 'MCV', 'Full blood count', 'fL', 80, 100, dp: 0),
  LabTest('na', 'Sodium', 'Renal and electrolytes', 'mmol/L', 135, 145, dp: 0, critLow: 120, critHigh: 160),
  LabTest('k', 'Potassium', 'Renal and electrolytes', 'mmol/L', 3.5, 5.0, critLow: 2.5, critHigh: 6.5),
  LabTest('cl', 'Chloride', 'Renal and electrolytes', 'mmol/L', 98, 106, dp: 0),
  LabTest('hco3', 'Bicarbonate', 'Renal and electrolytes', 'mmol/L', 22, 28, dp: 0, critLow: 10, critHigh: 40),
  LabTest('urea', 'Urea (as BUN)', 'Renal and electrolytes', 'mg/dL BUN', 7, 20, si: 'mmol/L', factor: .357, dp: 0, siDp: 1, critHigh: 100),
  LabTest('cr', 'Creatinine', 'Renal and electrolytes', 'mg/dL', .7, 1.3, si: 'μmol/L', factor: 88.4, dp: 2, siDp: 0, lowF: .6, highF: 1.1),
  LabTest('ca', 'Calcium, total', 'Renal and electrolytes', 'mg/dL', 8.5, 10.5, si: 'mmol/L', factor: .2495, siDp: 2, critLow: 6.5, critHigh: 13),
  LabTest('mg', 'Magnesium', 'Renal and electrolytes', 'mg/dL', 1.7, 2.4, si: 'mmol/L', factor: .4114, siDp: 2, critLow: 1, critHigh: 4.9),
  LabTest('po4', 'Phosphate', 'Renal and electrolytes', 'mg/dL', 2.5, 4.5, si: 'mmol/L', factor: .3229, siDp: 2, critLow: 1),
  LabTest('bili', 'Bilirubin, total', 'Liver', 'mg/dL', .1, 1.2, si: 'μmol/L', factor: 17.1, siDp: 0),
  LabTest('alt', 'ALT', 'Liver', 'U/L', 7, 56, dp: 0),
  LabTest('ast', 'AST', 'Liver', 'U/L', 10, 40, dp: 0),
  LabTest('alp', 'ALP', 'Liver', 'U/L', 40, 130, dp: 0),
  LabTest('ggt', 'GGT', 'Liver', 'U/L', 8, 61, dp: 0, lowF: 5, highF: 36),
  LabTest('alb', 'Albumin', 'Liver', 'g/dL', 3.5, 5.0, si: 'g/L', factor: 10, siDp: 0),
  LabTest('inr', 'INR', 'Clotting', '', .8, 1.2, critHigh: 5),
  LabTest('aptt', 'APTT', 'Clotting', 's', 25, 35, dp: 0, critHigh: 100),
  LabTest('ddimer', 'D-dimer', 'Clotting', 'ng/mL FEU', 0, 500, dp: 0),
  LabTest('crp', 'CRP', 'Inflammation and cardiac', 'mg/L', 0, 5),
  LabTest('esr', 'ESR', 'Inflammation and cardiac', 'mm/h', 0, 15, dp: 0, highF: 20),
  LabTest('pct', 'Procalcitonin', 'Inflammation and cardiac', 'ng/mL', 0, .1, dp: 2),
  LabTest('trop', 'Troponin T, hs', 'Inflammation and cardiac', 'ng/L', 0, 14, dp: 0),
  LabTest('bnp', 'NT-proBNP', 'Inflammation and cardiac', 'pg/mL', 0, 125, dp: 0),
  LabTest('lact', 'Lactate', 'Blood gas', 'mmol/L', .5, 2.0, critHigh: 4),
  LabTest('ph', 'pH', 'Blood gas', '', 7.35, 7.45, dp: 2, critLow: 7.2, critHigh: 7.6),
  LabTest('pco2', 'PaCO₂', 'Blood gas', 'mmHg', 35, 45, si: 'kPa', factor: .1333, dp: 0, siDp: 1, critLow: 20, critHigh: 70),
  LabTest('po2', 'PaO₂', 'Blood gas', 'mmHg', 80, 100, si: 'kPa', factor: .1333, dp: 0, siDp: 1, critLow: 45),
  LabTest('glu', 'Glucose', 'Metabolic and endocrine', 'mg/dL', 70, 140, si: 'mmol/L', factor: .0555, dp: 0, siDp: 1, critLow: 50, critHigh: 450),
  LabTest('a1c', 'HbA1c', 'Metabolic and endocrine', '%', 4, 5.6),
  LabTest('tsh', 'TSH', 'Metabolic and endocrine', 'mIU/L', .4, 4.0, dp: 2),
  LabTest('chol', 'Cholesterol, total', 'Metabolic and endocrine', 'mg/dL', 0, 200, si: 'mmol/L', factor: .02586, dp: 0, siDp: 1),
  LabTest('ldl', 'LDL', 'Metabolic and endocrine', 'mg/dL', 0, 100, si: 'mmol/L', factor: .02586, dp: 0, siDp: 1),
  LabTest('tg', 'Triglycerides', 'Metabolic and endocrine', 'mg/dL', 0, 150, si: 'mmol/L', factor: .01129, dp: 0, siDp: 1),
  LabTest('ferr', 'Ferritin', 'Metabolic and endocrine', 'ng/mL', 30, 400, dp: 0, lowF: 15, highF: 200),
];

final labByKey = {for (final t in labTests) t.key: t};
