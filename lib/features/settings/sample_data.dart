import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../media/image_tools.dart';
import '../patients/patient_page.dart' show deletePatient;

/// Made-up patients for looking around, all surnamed Sample. The pictures are
/// drawn here in code; none came from a real person.
abstract final class SampleData {
  static bool present(Db db) => db.count("SELECT count(*) FROM patients WHERE id LIKE 'demo-%'") > 0;

  static Future<void> remove(Session s) async {
    for (final p in s.db.all("SELECT id FROM patients WHERE id LIKE 'demo-%'")) {
      await deletePatient(s, p['id'] as String, everything: true);
    }
    if (s.db.kv('demo.loose') case final id?) await deleteImage(s, id);
    s.db.delete('kv', 'demo.loose');
    for (final t in ['events', 'tasks', 'consults', 'notes', 'cme', 'logbook']) {
      s.db.run("DELETE FROM $t WHERE id LIKE 'demo-%'", const [], table: t);
    }
  }

  static Future<void> add(Session s) async {
    final db = s.db, now = DateTime.now(), today = dayOf(now);
    DateTime at(int day, int h, [int m = 0]) => DateTime(today.year, today.month, today.day + day, h, m);

    int ago(num hours) => now.subtract(Duration(minutes: (hours * 60).round())).millisecondsSinceEpoch;
    Rec seen(num plan, [num rest = 20]) => {'plan_at': ago(plan), 'severity_at': ago(plan), 'diagnosis_at': ago(rest), 'allergies_at': ago(rest)};
    // Never in the future, whatever time of day this is tried.
    final bloods = at(0, 6, 30).isAfter(now) ? now.subtract(const Duration(hours: 1)) : at(0, 6, 30);

    final born = DateTime(today.year - 58, 1, 14);
    db.put('patients', {
      ...seen(3),
      'id': 'demo-1', 'name': 'Meera Sample', 'mrn': 'TEST-0412', 'dob': born.toIso8601String().substring(0, 10), 'sex': 'female', 'ward': '4B', 'bed': '12', //
      'diagnosis': 'Community-acquired pneumonia, AKI', 'problems': 'Right lower lobe pneumonia\nAKI stage 2 on CKD 3\nType 2 diabetes',
      'allergies': 'Penicillin (rash)', 'meds': 'Levofloxacin 750 mg IV every 48 h\nInsulin glargine 12 units at night\nParacetamol 1 g four times a day',
      'plan': 'Repeat renal function this evening\nChase blood cultures\nChest X-ray in the morning', 'severity': 'watcher',
    });
    db.put('patients', {
      ...seen(31, 40),
      'id': 'demo-2', 'name': 'Daniel Sample', 'mrn': 'TEST-0398', 'age': '71 y', 'sex': 'male', 'ward': '4B', 'bed': '3', //
      'diagnosis': 'Inferior STEMI, day 2 after PCI', 'problems': 'Inferior STEMI, stent to RCA\nHypertension', 'allergies': 'None known',
      'meds': 'Aspirin 75 mg\nTicagrelor 90 mg twice a day\nAtorvastatin 80 mg\nBisoprolol 2.5 mg', 'plan': 'Echo today\nCardiac rehab referral', 'severity': 'stable',
    });
    db.put('patients', {
      ...seen(1),
      'id': 'demo-3', 'name': 'Ruth Sample', 'mrn': 'TEST-0425', 'age': '34 y', 'sex': 'female', 'ward': 'HDU', 'bed': '2', //
      'diagnosis': 'Diabetic ketoacidosis', 'problems': 'DKA, severe\nType 1 diabetes\nUrinary infection', 'allergies': 'None known',
      'plan': 'Hourly glucose and ketones\nPotassium every 4 hours', 'severity': 'unstable',
    });
    db.put('patients', {
      'id': 'demo-4', 'name': 'Omar Sample', 'mrn': 'TEST-0377', 'age': '46 y', 'sex': 'male', 'status': 'outpatient', //
      'diagnosis': 'Coeliac disease, for biopsy review', 'allergies': 'Latex',
    });

    void lab(String p, String test, List<double> v, {int stepH = 24}) {
      for (final (i, x) in v.indexed) {
        db.put('labs', {'patient_id': p, 'test': test, 'value': x, 'taken': bloods.subtract(Duration(hours: stepH * (v.length - 1 - i)))});
      }
    }

    lab('demo-1', 'cr', [1.3, 2.1, 2.6, 2.2]);
    lab('demo-1', 'k', [4.6, 5.1, 5.4, 4.9]);
    lab('demo-1', 'na', [134, 133, 136, 137]);
    lab('demo-1', 'wbc', [17.8, 16.2, 13.1, 10.4]);
    lab('demo-1', 'crp', [228, 241, 160, 88]);
    lab('demo-1', 'hb', [11.6, 11.2, 11.0, 11.1]);
    lab('demo-3', 'k', [5.6, 4.4, 3.4], stepH: 4);
    lab('demo-3', 'glu', [512, 338, 246], stepH: 4);

    for (final (id, kind, title, a, b, loc) in [
      ('demo-e1', EventKind.meeting, 'Morning handover', at(0, 8), at(0, 8, 30), 'Doctors’ office, 4B'),
      ('demo-e2', EventKind.clinic, 'Gastro clinic', at(0, 13, 30), at(0, 16), 'Outpatients, room 6'),
      ('demo-e3', EventKind.teaching, 'ECG teaching for students', at(0, 17), at(0, 18), 'Seminar room 2'),
      ('demo-e4', EventKind.shift, 'Night on-call', at(1, 20), at(2, 8), 'Medicine'),
      ('demo-e5', EventKind.meeting, 'M&M meeting', at(2, 12), at(2, 13), 'Lecture theatre'),
      ('demo-e6', EventKind.theatre, 'Endoscopy list', at(3, 9), at(3, 13), 'Endoscopy'),
    ]) {
      db.put('events', {'id': id, 'kind': kind.name, 'title': title, 'starts': a, 'ends': b, 'location': loc});
    }
    final me = s.settings.me, early = bloods.subtract(const Duration(hours: 1)).millisecondsSinceEpoch;
    for (final (id, title, p, due, more) in <(String, String, String?, DateTime?, Rec)>[
      ('demo-t1', 'Repeat potassium', 'demo-3', now.add(const Duration(minutes: 45)), {'urgent': 1, 'test': 'k', 'owner': me, 'ack': ago(1)}),
      ('demo-t2', 'Chase blood cultures', 'demo-1', now.subtract(const Duration(hours: 2)), {'owner': 'Lena Example'}),
      ('demo-t3', 'Book echo', 'demo-2', now.subtract(const Duration(hours: 1)), {'owner': me, 'ack': ago(5), 'state': 'notdone', 'state_at': ago(1), 'reason': 'Echo list full'}),
      ('demo-t4', 'Discharge summary for bed 7', null, null, {'owner': me, 'ack': ago(2)}),
      ('demo-t5', 'Repeat creatinine', 'demo-1', now.add(const Duration(hours: 2)), {'test': 'cr', 'owner': me, 'ack': ago(3), 'state': 'sent', 'state_at': ago(.5)}),
      ('demo-t6', 'Update family', 'demo-1', null, {'owner': me, 'ack': ago(4), 'done': ago(.7)}),
      ('demo-t7', 'Check glucose', 'demo-3', now.add(const Duration(hours: 1)), {'test': 'glu', 'owner': me, 'ack': early}),
    ]) {
      db.put('tasks', {'id': id, 'title': title, 'patient_id': p, 'due': due, 'urgent': 0, 'created': id == 'demo-t7' ? early : ago(6), ...more});
    }
    db.put('consults', {
      'id': 'demo-c1', 'patient_id': 'demo-1', 'direction': 'out', 'specialty': 'Nephrology', 'urgency': 'urgent', 'status': 'open', //
      'question': 'AKI on CKD 3, creatinine 2.6. Is there anything beyond fluids and stopping nephrotoxins?', 'background': 'Pneumonia, day 3. Ramipril held.',
    });
    db.put('notes', {
      'id': 'demo-n1', 'patient_id': 'demo-1', 'kind': 'progress', 'title': 'Ward round, day 3', //
      'body': 'Overnight:\nSettled. Off oxygen since 02:00.\n\nVitals:\nT 37.2, HR 84, BP 128/74, RR 18, SpO₂ 95% on air\n\n'
          'Exam:\nCrackles at the right base, less than yesterday.\n\nImpression:\nImproving pneumonia. AKI recovering.\n\nPlan:\n1. Oral antibiotics tomorrow if stable\n2. Repeat creatinine this evening',
    });
    db.put('cme', {'id': 'demo-m1', 'title': 'Acute medicine update', 'provider': 'Regional deanery', 'kind': 'conference', 'credits': 12.0, 'date': at(-40, 9)});
    db.put('cme', {'id': 'demo-m2', 'title': 'Journal club: SGLT2 inhibitors in CKD', 'kind': 'journal', 'credits': 1.5, 'date': at(-9, 13)});
    db.put('logbook', {'id': 'demo-l1', 'procedure': 'Lumbar puncture', 'role': 'supervised', 'date': at(-3, 11)});
    db.put('logbook', {'id': 'demo-l2', 'procedure': 'Central venous line', 'role': 'assisted', 'date': at(-6, 15)});

    for (final (p, cat, title, day, w, h, paint) in <(String?, Category, String, int, int, int, void Function(Canvas, Size))>[
      ('demo-1', Category.xray, 'Chest X-ray, admission', -3, 900, 1000, paintChest),
      ('demo-1', Category.bloods, 'Renal profile', -1, 1200, 1600, (c, z) => paintReport(c, z, taken: bloods.subtract(const Duration(days: 1)), dob: born)),
      ('demo-2', Category.ecg, '12-lead on arrival', -2, 1400, 900, paintEcg),
      ('demo-4', Category.document, 'Clinic history sheet', -6, 1200, 1600, paintHistory),
      ('demo-4', Category.microscopy, 'Duodenal biopsy, H&E', -6, 1100, 1100, paintHisto),
      ('demo-3', Category.ct, 'CT head', 0, 1000, 1000, paintCt),
      (null, Category.ecg, 'Rhythm strip', 0, 1400, 700, paintEcg),
    ]) {
      final t = at(day, 9, 10);
      final added = await addImage(s, await drawSample(w, h, paint), category: cat, patientId: p, title: title, taken: t.isAfter(now) ? now : t, consent: p != null);
      if (p == null) db.setKv('demo.loose', added.id); // nothing else marks it as a sample
    }
  }
}

Future<Uint8List> drawSample(int w, int h, void Function(Canvas, Size) paint) async {
  final rec = ui.PictureRecorder();
  final size = Size(w.toDouble(), h.toDouble());
  final c = Canvas(rec, Offset.zero & size);
  c.clipRect(Offset.zero & size);
  paint(c, size);
  _text(c, 'SAMPLE, NOT A REAL PATIENT', Offset(size.width * .03, size.height * .955), size.shortestSide * .022, const Color(0xFF8A9691));
  final pic = rec.endRecording();
  final im = await pic.toImage(w, h);
  pic.dispose();
  final out = await encodeJpeg(im, quality: 88);
  im.dispose();
  return out;
}

void _text(Canvas c, String s, Offset at, double size, Color color, {bool mono = false}) {
  final p = TextPainter(
    text: TextSpan(text: s, style: TextStyle(fontFamily: mono ? 'AtkinsonMono' : 'Atkinson', fontSize: size, color: color)),
    textDirection: TextDirection.ltr,
  )..layout();
  p.paint(c, at);
}

Paint _soft(Color c, double blur) => Paint()
  ..color = c
  ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);

void paintChest(Canvas c, Size s) {
  final w = s.width, h = s.height;
  c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF07090A));
  // Chest wall
  final wall = Path()
    ..moveTo(w * .06, h * .3)
    ..quadraticBezierTo(w * .16, h * .08, w * .4, h * .06)
    ..lineTo(w * .6, h * .06)
    ..quadraticBezierTo(w * .84, h * .08, w * .94, h * .3)
    ..lineTo(w * .97, h)
    ..lineTo(w * .03, h)
    ..close();
  c.drawPath(wall, _soft(const Color(0xFF7E8587), 26));
  // Lungs
  for (final m in [1.0, -1.0]) {
    double x(double v) => m > 0 ? v * w : (1 - v) * w;
    final lung = Path()
      ..moveTo(x(.42), h * .15)
      ..quadraticBezierTo(x(.2), h * .16, x(.14), h * .5)
      ..quadraticBezierTo(x(.11), h * .7, x(.13), h * (m > 0 ? .77 : .8))
      ..quadraticBezierTo(x(.3), h * (m > 0 ? .66 : .7), x(.43), h * (m > 0 ? .73 : .76))
      ..close();
    c.drawPath(lung, _soft(const Color(0xFF14181A), 18));
  }
  // Ribs
  for (var i = 0; i < 9; i++) {
    final y = h * (.14 + i * .072);
    for (final m in [1.0, -1.0]) {
      double x(double v) => m > 0 ? v * w : (1 - v) * w;
      final rib = Path()
        ..moveTo(x(.47), y)
        ..quadraticBezierTo(x(.2), y - h * .035, x(.1 + (i < 3 ? .04 * (3 - i) : 0)), y + h * .1);
      c.drawPath(
          rib,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * .02
            ..color = const Color(0x30DDE3E3)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
    }
  }
  // Spine, heart, clavicles
  c.drawRect(Rect.fromLTWH(w * .455, h * .04, w * .09, h * .9), _soft(const Color(0xAAC6CCCC), 14));
  c.drawPath(
      Path()
        ..moveTo(w * .46, h * .38)
        ..quadraticBezierTo(w * .38, h * .55, w * .42, h * .74)
        ..lineTo(w * .7, h * .77)
        ..quadraticBezierTo(w * .74, h * .6, w * .56, h * .4)
        ..close(),
      _soft(const Color(0xFFB9C0C1), 16));
  for (final m in [1.0, -1.0]) {
    double x(double v) => m > 0 ? v * w : (1 - v) * w;
    c.drawLine(
        Offset(x(.46), h * .15),
        Offset(x(.15), h * .1),
        Paint()
          ..strokeWidth = w * .026
          ..color = const Color(0x88DDE3E3)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
  }
  // Right lower zone shadowing
  final r = Random(4);
  for (var i = 0; i < 46; i++) {
    c.drawCircle(Offset(w * (.2 + r.nextDouble() * .17), h * (.54 + r.nextDouble() * .16)), w * (.012 + r.nextDouble() * .03), _soft(const Color(0x3CDCE2E2), 12));
  }
  _text(c, 'R', Offset(w * .06, h * .05), w * .05, const Color(0xFFE8ECEC));
}

void paintCt(Canvas c, Size s) {
  final o = Offset(s.width / 2, s.height * .49), w = s.width;
  c.drawRect(Offset.zero & s, Paint()..color = Colors.black);
  Rect e(double rx, double ry, [double dx = 0, double dy = 0]) => Rect.fromCenter(center: o + Offset(dx * w, dy * w), width: rx * 2 * w, height: ry * 2 * w);
  c.drawOval(e(.36, .43), Paint()..color = const Color(0xFF3C3E3F));
  c.drawOval(e(.35, .42), Paint()..color = const Color(0xFFEDEFEF));
  c.drawOval(e(.315, .385), Paint()..color = const Color(0xFF5A5D5E));
  final r = Random(9);
  for (var i = 0; i < 80; i++) {
    final a = r.nextDouble() * 2 * pi, d = .27 + r.nextDouble() * .035;
    c.drawCircle(o + Offset(cos(a) * d * w, sin(a) * d * 1.22 * w), w * .012, _soft(const Color(0xFF383B3C), 4));
  }
  c.drawRect(Rect.fromCenter(center: o - Offset(0, w * .2), width: 3, height: w * .34), _soft(const Color(0xFFB4B8B9), 1.5));
  for (final m in [1.0, -1.0]) {
    c.drawPath(
        Path()
          ..moveTo(o.dx + m * w * .012, o.dy - w * .1)
          ..quadraticBezierTo(o.dx + m * w * .09, o.dy - w * .15, o.dx + m * w * .055, o.dy - w * .02)
          ..quadraticBezierTo(o.dx + m * w * .02, o.dy + w * .03, o.dx + m * w * .1, o.dy + w * .13)
          ..quadraticBezierTo(o.dx + m * w * .01, o.dy + w * .06, o.dx + m * w * .012, o.dy - w * .1),
        _soft(const Color(0xFF1C1E1F), 4));
  }
}

void paintEcg(Canvas c, Size s) {
  c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFFFF4F1));
  final mm = s.width / 140;
  for (var i = 0; i * mm < max(s.width, s.height); i++) {
    final p = Paint()
      ..color = i % 5 == 0 ? const Color(0xFFF0A9A0) : const Color(0xFFF9D9D3)
      ..strokeWidth = i % 5 == 0 ? 1.6 : 1;
    c.drawLine(Offset(i * mm, 0), Offset(i * mm, s.height), p);
    c.drawLine(Offset(0, i * mm), Offset(s.width, i * mm), p);
  }
  double g(double t, double m, double w, double a) => a * exp(-pow((t - m) / w, 2));
  double beat(double t, double st) => g(t, .16, .025, 1.2) + g(t, .245, .009, -1) + g(t, .27, .011, 11) + g(t, .3, .01, -2.6) + g(t, .37, .07, st * .8) + g(t, .5, .05, 2.6 + st * .5);
  final rows = s.height < s.width * .55 ? 2 : 3;
  const leads = ['I', 'aVR', 'V1', 'V4', 'II', 'aVL', 'V2', 'V5', 'III', 'aVF', 'V3', 'V6'];
  for (var row = 0; row < rows; row++) {
    final y0 = s.height * (row + .62) / (rows + .15);
    final path = Path();
    for (var x = 0.0; x < s.width; x += 1.5) {
      final sec = x / mm / 25, t = sec % .84;
      final v = beat(t, row == 2 ? 3 : (row == 1 && x < s.width / 4 ? 2.4 : 0)) + sin(sec * 1.7 + row) * .4;
      x == 0 ? path.moveTo(x, y0 - v * mm) : path.lineTo(x, y0 - v * mm);
    }
    c.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xFF1A1A22));
    for (var k = 0; k < 4 && rows == 3; k++) {
      _text(c, leads[row * 4 + k], Offset(s.width * k / 4 + 10, y0 - mm * 17), s.height * .028, const Color(0xFF1A1A22));
    }
  }
}

void paintHisto(Canvas c, Size s) {
  c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFF6E9F1));
  final r = Random(21), w = s.width;
  for (var i = 0; i < 260; i++) {
    c.drawCircle(Offset(r.nextDouble() * w, r.nextDouble() * s.height), w * (.02 + r.nextDouble() * .05), _soft(const Color(0x26D987B4), 16));
  }
  for (var g = 0; g < 17; g++) {
    final o = Offset(r.nextDouble() * w, r.nextDouble() * s.height), rad = w * (.055 + r.nextDouble() * .045);
    c.drawCircle(o, rad * 1.3, _soft(const Color(0xFFE3A0C6), 6));
    c.drawCircle(o, rad * .5, _soft(const Color(0xFFFBF3F8), 5));
    final n = (rad / w * 330).round();
    for (var i = 0; i < n; i++) {
      final a = i / n * 2 * pi;
      final q = o + Offset(cos(a), sin(a)) * rad * (1.02 + r.nextDouble() * .1);
      c.save();
      c.translate(q.dx, q.dy);
      c.rotate(a);
      c.drawOval(Rect.fromCenter(center: Offset.zero, width: w * .017, height: w * .0095), Paint()..color = const Color(0xFF5B3A8C));
      c.restore();
    }
  }
  for (var i = 0; i < 900; i++) {
    c.drawCircle(Offset(r.nextDouble() * w, r.nextDouble() * s.height), w * (.003 + r.nextDouble() * .0025), Paint()..color = const Color(0xCC5A3B93));
  }
}

String _day(DateTime d) => '${'${d.day}'.padLeft(2, '0')} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year}';

void paintReport(Canvas c, Size s, {required DateTime taken, required DateTime dob}) {
  final w = s.width;
  c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFFCFCFA));
  _text(c, 'SAMPLE HOSPITAL', Offset(w * .08, w * .07), w * .038, const Color(0xFF1B2A27));
  _text(c, 'Department of Clinical Biochemistry', Offset(w * .08, w * .125), w * .024, const Color(0xFF52625E));
  c.drawLine(Offset(w * .08, w * .18), Offset(w * .92, w * .18), Paint()..color = const Color(0xFF9BA8A4));
  const ink = Color(0xFF1B2A27);
  _text(c, 'Name: Meera Sample', Offset(w * .08, w * .205), w * .026, ink);
  _text(c, 'Hospital No: TEST-0412', Offset(w * .55, w * .205), w * .026, ink);
  _text(c, 'DOB: ${_day(dob)}', Offset(w * .08, w * .245), w * .026, ink);
  _text(c, 'Collected: ${_day(taken)} ${'${taken.hour}'.padLeft(2, '0')}:${'${taken.minute}'.padLeft(2, '0')}', Offset(w * .55, w * .245), w * .026, ink);
  for (final (i, (a, b, d, f)) in const [
    ('Sodium', '136', '135-145 mmol/L', ''), ('Potassium', '5.4', '3.5-5.0 mmol/L', 'H'), ('Chloride', '104', '98-107 mmol/L', ''), //
    ('Bicarbonate', '19', '22-29 mmol/L', 'L'), ('Urea nitrogen', '48', '7-20 mg/dL', 'H'), ('Creatinine', '2.6', '0.5-1.1 mg/dL', 'H'), ('Glucose', '168', '70-140 mg/dL', 'H'),
  ].indexed) {
    final y = w * (.31 + i * .075);
    _text(c, a, Offset(w * .08, y), w * .029, const Color(0xFF1B2A27));
    _text(c, b, Offset(w * .43, y), w * .031, const Color(0xFF1B2A27), mono: true);
    _text(c, f, Offset(w * .55, y), w * .031, const Color(0xFF1B2A27), mono: true);
    _text(c, d, Offset(w * .62, y), w * .024, const Color(0xFF52625E), mono: true);
    c.drawLine(Offset(w * .08, y + w * .053), Offset(w * .92, y + w * .053), Paint()..color = const Color(0xFFE2E7E5));
  }
}

/// A typed clinic sheet, with one heading left empty.
void paintHistory(Canvas c, Size s) {
  final w = s.width;
  const ink = Color(0xFF1B2A27);
  c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFFCFCFA));
  _text(c, 'SAMPLE HOSPITAL', Offset(w * .08, w * .06), w * .036, ink);
  _text(c, 'Name: Omar Sample', Offset(w * .08, w * .13), w * .026, ink);
  _text(c, 'Hospital No: TEST-0377', Offset(w * .55, w * .13), w * .026, ink);
  var y = w * .21;
  for (final (h, l) in const [
    ('Presenting complaint:', ['Bloating and loose stools for eight months']),
    ('History of presenting complaint:', ['Symptoms settle when he avoids bread and pasta.', 'Has lost four kilograms without trying.']),
    ('Past medical history:', ['Iron deficiency anaemia, treated last year']),
    ('Allergies:', ['Latex, itchy rash']),
    ('Drug history:', ['Ferrous fumarate 210 mg once a day']),
    ('Family history:', <String>[]),
    ('Social history:', ['Works as a baker. Never smoked.']),
  ]) {
    _text(c, h, Offset(w * .08, y), w * .027, ink);
    y += w * .045;
    for (final t in l) {
      _text(c, t, Offset(w * .08, y), w * .027, ink);
      y += w * .042;
    }
    y += w * .028;
  }
}
