import 'package:doc_companion/features/scan/history_sheet.dart';
import 'package:doc_companion/features/scan/lab_sheet.dart';
import 'package:doc_companion/features/scan/layout.dart';
import 'package:doc_companion/features/scan/ocr.dart';
import 'package:flutter_test/flutter_test.dart';

/// A page from lines of text. Two spaces or more leave a column gap.
PageText page(List<String> lines, {double? alike = .95}) {
  final runs = <Run>[];
  for (final (i, l) in lines.indexed) {
    for (final m in RegExp(r'\S+').allMatches(l)) {
      const w = 15.0, h = 30.0; // so one space is half a line high
      runs.add(Run(m[0]!, Box((m.start + m.end) / 2 * w + 40, 60 + i * 60, (m.end - m.start) * w, h, 0), .99, alike: alike));
    }
  }
  return PageText(runs, 1500, 2000, 0);
}

LabRow row(String line, {String? below}) => readLabSheet(page([line, ?below])).rows.single;

void main() {
  // Each of these came from a held-out sheet the reader got wrong.
  test('a lost decimal point is never filed', () {
    expect(row('Lactate    1.9    mmol/L    0.5 - 2.0').ready, isTrue);
    expect(row('Lactate    19    mmol/L    0.5 - 2.0').doubts, contains(Doubt.decimal));
    expect(row('Lactate    19    mmol/L').doubts, contains(Doubt.decimal), reason: 'no range to go by');
    expect(row('Bilirubin    10    mg/dL    0.1 - 1.2').doubts, contains(Doubt.decimal));
    expect(row('Magnesium    073    mmol/L').doubts, contains(Doubt.decimal));
    expect(row('Haemoglobin    150    g/dL    12 - 16').doubts, contains(Doubt.decimal));
    expect(row('Lactate    19    mmol/L', below: 'Ref: 0.5 - 2.0').doubts, contains(Doubt.decimal));
  });

  test('whole numbers are fine where they are usual', () {
    for (final s in ['Sodium    138    mmol/L    135 - 145', 'Haemoglobin    115    g/L    120 - 160', 'Platelets    231    10^9/L    150 - 400']) {
      expect(row(s).ready, isTrue, reason: s);
    }
  });

  test('a part the app has no place for doesn’t run into the one above', () {
    final s = readHistorySheet(page(['Allergies    Penicillin (rash)', 'Social Hx    Lives alone', 'Pets    Two cats', 'Family Hx    Nothing relevant', 'Drug history', 'Aspirin 75 mg', 'Occupational history', 'Bus driver']));
    String text(Part p) => s.parts.singleWhere((x) => x.part == p).text;
    expect(text(Part.allergies), 'Penicillin (rash)');
    expect(text(Part.social), 'Lives alone');
    expect(text(Part.family), 'Nothing relevant');
    expect(text(Part.meds), 'Aspirin 75 mg');
    expect(s.loose, ['Pets Two cats', 'Occupational history', 'Bus driver']);
  });

  test('prose that wraps stays with its part', () {
    final s = readHistorySheet(page(['HPI    Productive cough with', '       green sputum and fever', 'PMH    Asthma']));
    expect(s.parts.first.text, 'Productive cough with green sputum and fever');
  });

  test('writing that can’t be compared with print is left alone', () {
    expect(readHistorySheet(page(['Allergies    Penicillin'], alike: null)).parts.single.ready, isFalse);
  });

  test('two panels on one line, and names half read', () {
    final s = readLabSheet(page(['Creatinine    2.15    mg/dL    H Amylase    61    U/L', 'Total protein    68    g/L    Globulin    28    g/L', 'WB..    7.1    10^9/L    4.0 - 11.0']));
    expect(s.rows.single.value, 2.15);
    expect(s.others.map((x) => x.name), ['Amylase', 'Total protein', 'Globulin', 'WB']);
  });

  test('0 for O in a month or a label', () {
    expect(readDate('14-0ct-1938')?.date, DateTime(1938, 10, 14));
    expect(readDate('10-01-2026', dayFirst: true)?.date, DateTime(2026, 1, 10));
    expect(readHead(Layout(page(['Name: Asha Dummett', 'D0B: 18/08/1948']))).dob?.value.date, DateTime(1948, 8, 18));
  });
}
