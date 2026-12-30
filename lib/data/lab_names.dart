import 'dart:math';

import 'labs.dart';

/// How laboratories and clinicians write the tests in [labTests].
///
/// Used to read printed reports and to check what a handover says against the
/// chart. Only names that mean one thing are here: "calcium" alone is total
/// calcium, but "adjusted" or "ionised" calcium is a different test and must
/// not be filed as this one.
const _names = <String, List<String>>{
  'hb': ['haemoglobin', 'hemoglobin', 'hb', 'hgb'],
  'wbc': ['white cell count', 'white cells', 'white blood cells', 'white blood cell count', 'white blood count', 'wbc', 'wcc', 'wbc count', 'total wbc', 'total wbc count', 'total leucocyte count', 'total leukocyte count', 'tlc', 'leucocytes', 'leukocytes'],
  'neut': ['neutrophils', 'neutrophil count', 'absolute neutrophil count', 'anc', 'neut', 'neuts'],
  'lymph': ['lymphocytes', 'lymphocyte count', 'absolute lymphocyte count', 'lymphs'],
  'plt': ['platelets', 'platelet count', 'plt', 'plts'],
  'hct': ['haematocrit', 'hematocrit', 'hct', 'packed cell volume', 'pcv'],
  'mcv': ['mcv', 'mean cell volume', 'mean corpuscular volume'],
  'na': ['sodium', 'serum sodium', 'plasma sodium', 'na', 'na+'],
  'k': ['potassium', 'serum potassium', 'plasma potassium', 'k', 'k+'],
  'cl': ['chloride', 'serum chloride', 'cl', 'cl-'],
  'hco3': ['bicarbonate', 'serum bicarbonate', 'hco3', 'hco3-', 'bicarb'],
  'urea': ['bun', 'blood urea nitrogen', 'urea nitrogen', 'urea', 'serum urea', 'blood urea'],
  'cr': ['creatinine', 'serum creatinine', 'plasma creatinine', 'creat', 'cr'],
  'ca': ['calcium', 'total calcium', 'serum calcium', 'calcium total', 'calcium, total'],
  'mg': ['magnesium', 'serum magnesium', 'mg2+'],
  'po4': ['phosphate', 'serum phosphate', 'inorganic phosphate', 'phosphorus', 'po4'],
  'bili': ['bilirubin', 'total bilirubin', 'bilirubin total', 'bilirubin, total', 'serum bilirubin', 'bili'],
  'alt': ['alt', 'alt (sgpt)', 'sgpt', 'sgpt (alt)', 'alanine aminotransferase', 'alanine transaminase'],
  'ast': ['ast', 'ast (sgot)', 'sgot', 'sgot (ast)', 'aspartate aminotransferase', 'aspartate transaminase'],
  'alp': ['alp', 'alkaline phosphatase', 'alk phos'],
  'ggt': ['ggt', 'gamma gt', 'gamma-gt', 'gamma glutamyl transferase'],
  'alb': ['albumin', 'serum albumin', 'alb'],
  'inr': ['inr', 'pt/inr', 'international normalised ratio'],
  'aptt': ['aptt', 'activated partial thromboplastin time'],
  'ddimer': ['d-dimer', 'd dimer', 'ddimer'],
  'crp': ['crp', 'c-reactive protein', 'c reactive protein'],
  'esr': ['esr', 'erythrocyte sedimentation rate'],
  'pct': ['procalcitonin'],
  'trop': ['troponin t', 'troponin t hs', 'hs troponin t', 'hs-troponin t', 'high sensitivity troponin t', 'troponin t, hs', 'hs-tnt'],
  'bnp': ['nt-probnp', 'nt probnp', 'nt-pro bnp'],
  'lact': ['lactate', 'serum lactate', 'plasma lactate'],
  'ph': ['ph'],
  'pco2': ['paco2', 'pco2', 'paco₂', 'pco₂'],
  'po2': ['pao2', 'po2', 'pao₂', 'po₂'],
  'glu': ['glucose', 'random glucose', 'blood glucose', 'plasma glucose', 'fasting glucose', 'serum glucose', 'blood sugar'],
  'a1c': ['hba1c', 'glycated haemoglobin', 'glycated hemoglobin'],
  'tsh': ['tsh', 'thyroid stimulating hormone'],
  'chol': ['cholesterol', 'total cholesterol', 'cholesterol, total', 'cholesterol total'],
  'ldl': ['ldl', 'ldl cholesterol', 'ldl-cholesterol'],
  'tg': ['triglycerides', 'triglyceride'],
  'ferr': ['ferritin', 'serum ferritin'],
};

/// Short enough for a chip.
String labShort(LabTest t) => _short[t.key] ?? (t.key.length <= 4 ? t.key.toUpperCase() : t.name);
const _short = {
  'hb': 'Hb', 'neut': 'Neut', 'lymph': 'Lymph', 'plt': 'Plt', 'hct': 'Hct', 'na': 'Na', 'k': 'K', 'cl': 'Cl', 'hco3': 'HCO₃', 'urea': 'Urea', 'cr': 'Creat', 'ca': 'Ca', 'mg': 'Mg', 'po4': 'PO₄', //
  'bili': 'Bili', 'alb': 'Alb', 'ddimer': 'D-dimer', 'pct': 'PCT', 'trop': 'Trop T', 'bnp': 'NT-proBNP', 'lact': 'Lact', 'ph': 'pH', 'pco2': 'PaCO₂', 'po2': 'PaO₂', 'glu': 'Gluc', 'a1c': 'HbA1c', 'chol': 'Chol', 'ferr': 'Ferritin',
};

String foldName(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[.:*…]+$'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll('₂', '2')
    .replaceAll('₃', '3')
    .trim();

final labByName = {for (final e in _names.entries) for (final n in e.value) foldName(n): labByKey[e.key]!};

/// The test a printed name means, or null. One wrong letter is forgiven in a
/// long name when only one test is that close; short names must be exact.
LabTest? labNamed(String s) {
  final n = foldName(s);
  if (labByName[n] case final t?) return t;
  if (n.length < 7) return null;
  final near = {for (final e in labByName.entries) if (e.key.length >= 7 && within1(e.key, n)) e.value};
  return near.length == 1 ? near.first : null;
}

/// Whether two strings are at most one insertion, deletion or swap of a letter apart.
bool within1(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  var i = 0;
  while (i < min(a.length, b.length) && a[i] == b[i]) {
    i++;
  }
  if (i == a.length || i == b.length) return true;
  if (a.length == b.length) return a.substring(i + 1) == b.substring(i + 1);
  return a.length > b.length ? a.substring(i + 1) == b.substring(i) : a.substring(i) == b.substring(i + 1);
}

/// A unit written one of many ways → one spelling. Null if it isn't a unit.
String? foldUnit(String raw) {
  final s = raw
      .replaceAll(' ', '')
      .replaceAll('μ', 'u')
      .replaceAll('µ', 'u')
      .replaceAll('×', 'x')
      .replaceAll('⁹', '^9')
      .replaceAll('³', '^3')
      .toLowerCase()
      .replaceAll(RegExp(r'^[(\[]|[)\]]$'), '')
      .replaceAll(RegExp(r'/[i1|]$'), '/l'); // a capital i or a one can only be an l here
  return _units[s];
}

const _units = <String, String>{
  'g/dl': 'g/dL', 'gm/dl': 'g/dL', 'g/l': 'g/L', 'mg/dl': 'mg/dL', 'mg/l': 'mg/L', 'ug/l': 'ug/L', 'ug/ml': 'ug/mL', 'ng/ml': 'ng/mL', 'ng/l': 'ng/L', 'pg/ml': 'pg/mL', //
  'mmol/l': 'mmol/L', 'umol/l': 'umol/L', 'meq/l': 'mEq/L', 'u/l': 'U/L', 'iu/l': 'U/L', 'miu/l': 'mIU/L', 'mu/l': 'mIU/L', 'uiu/ml': 'mIU/L',
  '10^9/l': '10^9/L', 'x10^9/l': '10^9/L', '10*9/l': '10^9/L', 'x10*9/l': '10^9/L', 'x109/l': '10^9/L', '109/l': '10^9/L', '10^3/ul': '10^9/L', 'x10^3/ul': '10^9/L', 'k/ul': '10^9/L',
  '%': '%', 'fl': 'fL', 'mm/h': 'mm/h', 'mm/hr': 'mm/h', 'mmhg': 'mmHg', 'kpa': 'kPa', 's': 's', 'sec': 's', 'seconds': 's', 'ng/mlfeu': 'ng/mL FEU', 'mg/dlbun': 'mg/dL BUN',
};

/// Multiply a value in [unit] by this to get what [t] stores, or null when the
/// unit can't belong to the test.
double? toStored(LabTest t, String unit) {
  String f(String u) => foldUnit(u) ?? u;
  if (unit == f(t.unit)) return 1;
  if (t.si != null && unit == f(t.si!)) return 1 / t.factor;
  return switch ((t.key, unit)) {
    ('na' || 'k' || 'cl' || 'hco3', 'mEq/L') => 1, // singly charged ions: the same number
    ('urea', 'mg/dL') => null, // urea or urea nitrogen? They differ twofold, so ask
    ('crp', 'mg/dL') => 10,
    ('ferr', 'ug/L') => 1,
    ('pct', 'ug/L') => 1,
    ('trop', 'pg/mL') => 1,
    ('bnp', 'ng/L') => 1,
    _ => null,
  };
}
