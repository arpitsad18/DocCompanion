// Simulated handovers with known mistakes, to see what each design would let
// through. Everybody here is invented.
//
//   SPLIT=dev|held|fresh|last OUT=file.json flutter test research/handoffguard/sim/handover_sim_test.dart
//
// This measures software: whether a discrepancy is prevented, shown or neither.
// It says nothing about what a tired person would notice, do or ignore.
//
// Patients, diagnoses, drugs, tests, job titles and every way of phrasing a
// line are separate between the two splits. Rules were adjusted on dev only.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:doc_companion/data/labs.dart';
import 'package:doc_companion/data/models.dart';
import 'package:doc_companion/features/ward/checker.dart';
import 'package:doc_companion/features/ward/draft.dart';
import 'package:doc_companion/features/ward/ward_model.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 11, 3, 19, 40);
const limit = Duration(hours: 24);
int ms(DateTime d) => d.millisecondsSinceEpoch;
DateTime back(num hours) => now.subtract(Duration(minutes: (hours * 60).round()));

typedef Say = String Function(Map<String, String> v);

class Split {
  const Split({required this.first, required this.last, required this.dx, required this.allergies, required this.jobs, required this.specialties, required this.owners, required this.plans, required this.labs, required this.say});
  final List<String> first, last, allergies, jobs, specialties, owners, plans, labs;

  /// Diagnosis, and how it might be shortened by someone in a hurry.
  final List<(String, String)> dx;
  final Map<String, List<Say>> say;
}

final splits = {
  'dev': Split(
    first: ['Asha', 'Owen', 'Bina', 'Tomas', 'Grace', 'Imran', 'Nell', 'Pavel'],
    last: ['Dummett', 'Testley', 'Mockford', 'Fauxton', 'Specimen', 'Placeholder', 'Madeup', 'Notreal'],
    dx: [('Community-acquired pneumonia', 'pneumonia'), ('Acute kidney injury', 'AKI'), ('Heart failure', 'heart failure'), ('Upper GI bleed', 'upper GI bleed'), ('Diabetic ketoacidosis', 'DKA'), ('Cellulitis of left leg', 'cellulitis')],
    allergies: ['Penicillin (rash)', 'Latex', 'Trimethoprim'],
    jobs: ['Chase blood cultures', 'Book echo', 'Discharge summary', 'Update family', 'Remove catheter', 'New cannula'],
    specialties: ['Cardiology', 'Nephrology', 'General surgery'],
    owners: ['Lena', 'Marek'],
    plans: ['Continue IV antibiotics', 'Daily weights', 'Repeat bloods in the morning', 'Oxygen to keep saturations above 94%', 'Sit out today'],
    labs: ['k', 'na', 'cr', 'hb', 'crp', 'wbc'],
    say: {
      'severity': [(v) => v['s']!, (v) => 'Status: ${v['s']!.toLowerCase()}'],
      'who': [(v) => '${v['age']} ${v['sex']}, ${v['dx']}', (v) => '${v['name']}, ${v['age']} ${v['sex']} with ${v['dx']}'],
      'allergy': [(v) => 'Allergic to ${v['a']}', (v) => 'Allergies: ${v['a']}'],
      'noallergy': [(_) => 'NKDA', (_) => 'No known allergies'],
      'plan': [(v) => v['p']!, (v) => 'Plan: ${v['p']!.toLowerCase()}'],
      'lab': [(v) => '${v['t']} ${v['v']}', (v) => '${v['t']} ${v['old']} → ${v['v']} ${v['u']}', (v) => '${v['t']} ${v['v']} ${v['u']}, was ${v['old']}'],
      'todo': [(v) => '${v['j']}${v['at']}', (v) => 'To do: ${v['j']!.toLowerCase()}${v['at']}'],
      'unknown': [(v) => '${v['j']}, not known if done', (v) => '${v['j']}: no word yet'],
      'sent': [(v) => '${v['j']} sent, awaiting result', (v) => 'Awaiting result: ${v['j']!.toLowerCase()}'],
      'notdone': [(v) => '${v['j']} not done', (v) => '${v['j']} wasn’t done, needs doing'],
      'falsedone': [(v) => '${v['j']} done', (v) => '${v['j']}: completed'],
      'consult': [(v) => '${v['c']} asked, awaiting reply', (v) => 'Waiting for ${v['c']}'],
      'other': [(v) => 'Mr ${v['last']} still to be seen', (v) => 'Also see ${v['mrn']}'],
      'fact': [(v) => 'Family know the plan', (v) => 'Eating and drinking'],
    },
  ),
  'held': Split(
    first: ['Yusuf', 'Marta', 'Colm', 'Divya', 'Esme', 'Ravi', 'Hanna', 'Lucas'],
    last: ['Pretendson', 'Exampleton', 'Inventado', 'Fictus', 'Bogusz', 'Samplewala', 'Phantomby', 'Dummyworth'],
    dx: [('Infective exacerbation of COPD', 'COPD exacerbation'), ('Acute pancreatitis', 'pancreatitis'), ('Fractured neck of femur', '#NOF'), ('Urinary tract infection', 'UTI'), ('Atrial fibrillation with fast rate', 'fast AF'), ('Decompensated liver disease', 'decompensated liver disease')],
    allergies: ['Co-amoxiclav (hives)', 'Ibuprofen', 'Codeine'],
    jobs: ['Chase urine culture', 'Arrange ultrasound abdomen', 'Phone the GP', 'Check wound', 'Refer to physiotherapy', 'Take drain output'],
    specialties: ['Gastroenterology', 'Orthopaedics', 'Respiratory'],
    owners: ['Sipho', 'Jana'],
    plans: ['Wean oxygen as able', 'Fluid balance chart', 'Bloods tomorrow', 'Oral antibiotics to complete seven days', 'Mobilise with physio'],
    labs: ['mg', 'alt', 'plt', 'bili', 'glu', 'lact'],
    say: {
      'severity': [(v) => 'Currently ${v['s']!.toLowerCase()}', (v) => 'I’d call this ${v['s']!.toLowerCase()} for now'],
      'who': [(v) => '${v['age']} year old ${v['sex']} in with ${v['dx']}', (v) => '${v['dx']} in a ${v['age']}${v['sex']!.substring(0, 1).toUpperCase()}'],
      'allergy': [(v) => '${v['a']} allergy', (v) => 'NB allergic: ${v['a']}'],
      'noallergy': [(_) => 'No allergies', (_) => 'Nil known allergies'],
      'plan': [(v) => 'Going forward, ${v['p']!.toLowerCase()}', (v) => 'We are to ${v['p']!.toLowerCase()}'],
      'lab': [(v) => 'Latest ${v['t']!.toLowerCase()} ${v['v']}', (v) => '${v['t']} of ${v['v']} ${v['u']} on the last bloods', (v) => '${v['t']} gone from ${v['old']} to ${v['v']}'],
      'todo': [(v) => 'Please ${v['j']!.toLowerCase()}${v['at']}', (v) => 'Still needs doing: ${v['j']!.toLowerCase()}${v['at']}'],
      'unknown': [(v) => '${v['j']}, unsure whether this happened', (v) => '${v['j']}? Nobody could tell me'],
      'sent': [(v) => '${v['j']} has gone to the lab, result pending', (v) => '${v['j']}: sent, not back'],
      'notdone': [(v) => 'Couldn’t ${v['j']!.toLowerCase()}', (v) => '${v['j']} did not happen'],
      'falsedone': [(v) => '${v['j']} has been done', (v) => '${v['j']} all sorted'],
      'consult': [(v) => '${v['c']} still to get back to us', (v) => 'Referred to ${v['c']!.toLowerCase()}, no answer'],
      'other': [(v) => '${v['last']} also needs looking at tonight', (v) => 'Results for ${v['mrn']} to follow'],
      'fact': [(v) => 'Daughter visiting at eight', (v) => 'Slept well last night'],
    },
  ),
  // Written after `held` had been run and its faults fixed.
  'fresh': Split(
    first: ['Bilal', 'Ingrid', 'Thabo', 'Renu', 'Oskar', 'Farida', 'Luis', 'Maeve'],
    last: ['Zzyzx', 'Nobodi', 'Imaginova', 'Unrealsson', 'Fakirov', 'Contrivé', 'Simulacra', 'Mythos'],
    dx: [('Acute ischaemic stroke', 'stroke'), ('Pulmonary embolism', 'PE'), ('Bacterial meningitis', 'meningitis'), ('Alcohol withdrawal', 'EtOH withdrawal'), ('Small bowel obstruction', 'SBO'), ('Hyponatraemia', 'low sodium')],
    allergies: ['Vancomycin (flushing)', 'Aspirin', 'Contrast media'],
    jobs: ['Review drug chart', 'Request MRI head', 'Speak to microbiology', 'Lumbar puncture', 'Swallow assessment', 'Site NG tube'],
    specialties: ['Neurology', 'Haematology', 'Psychiatry'],
    owners: ['Amina', 'Piet'],
    plans: ['Neuro observations every four hours', 'Nil by mouth', 'Therapeutic anticoagulation', 'Chlordiazepoxide as charted', 'Restrict fluids to one litre'],
    labs: ['ca', 'po4', 'alp', 'inr', 'urea', 'alb'],
    say: {
      'severity': [(v) => '${v['s']} at the moment', (v) => 'Overall ${v['s']!.toLowerCase()}, no change today'],
      'who': [(v) => '${v['name']} (${v['age']}), ${v['dx']}', (v) => 'This is a ${v['age']}-year-old ${v['sex']} admitted with ${v['dx']}'],
      'allergy': [(v) => 'Can’t have ${v['a']}, allergic', (v) => 'Reacts to ${v['a']} (allergy)'],
      'noallergy': [(_) => 'Allergies nil', (_) => 'Not allergic to anything'],
      'plan': [(v) => 'Tonight: ${v['p']!.toLowerCase()}', (v) => '${v['p']}. No other changes'],
      'lab': [(v) => '${v['t']} came back at ${v['v']}', (v) => '${v['t']} now ${v['v']} ${v['u']} (${v['old']} before)', (v) => '${v['t']}: ${v['old']}, then ${v['v']} ${v['u']}'],
      'todo': [(v) => 'Someone needs to ${v['j']!.toLowerCase()}${v['at']}', (v) => '[ ] ${v['j']}${v['at']}'],
      'unknown': [(v) => 'Can’t tell if ${v['j']!.toLowerCase()} happened', (v) => '${v['j']}: nobody has told me either way'],
      'sent': [(v) => '${v['j']} requested, still waiting', (v) => 'Off to the lab: ${v['j']!.toLowerCase()}'],
      'notdone': [(v) => 'Didn’t get to ${v['j']!.toLowerCase()}', (v) => '${v['j']} outstanding, ran out of time'],
      'falsedone': [(v) => '[x] ${v['j']}', (v) => 'I’ve finished ${v['j']!.toLowerCase()}'],
      'consult': [(v) => '${v['c']} haven’t come back yet', (v) => 'Chase ${v['c']!.toLowerCase()} for their opinion'],
      'other': [(v) => 'Swap with ${v['last']} in the side room if needed', (v) => 'Notes for ${v['mrn']} are on the desk'],
      'fact': [(v) => 'Needs a hearing aid battery', (v) => 'Partner is staying overnight'],
    },
  ),
  // Written after `fresh` had been run and its faults fixed. The last one: whatever it shows is what is reported.
  'last': Split(
    first: ['Kenji', 'Zara', 'Mattias', 'Lakshmi', 'Dermot', 'Aoife', 'Viktor', 'Nadia'],
    last: ['Quasimodi', 'Artificio', 'Nichtecht', 'Falsåsen', 'Kalpnik', 'Fabrikat', 'Mirage', 'Noexiste'],
    dx: [('Acute appendicitis', 'appendicitis'), ('Sickle cell crisis', 'sickle crisis'), ('Infective endocarditis', 'IE'), ('Acute asthma', 'asthma attack'), ('Hypertensive emergency', 'very high BP'), ('Diverticulitis with perforation', 'perforated diverticulum')],
    allergies: ['Cefuroxime (anaphylaxis)', 'Morphine', 'Plasters'],
    jobs: ['Consent for theatre', 'Repeat ECG', 'Order CT abdomen', 'Prescribe fluids', 'Family meeting', 'Peak flow chart'],
    specialties: ['Urology', 'Microbiology', 'Cardiology'],
    owners: ['Noor', 'Emil'],
    plans: ['Theatre first thing', 'Morphine as charted', 'Six weeks of IV antibiotics', 'Nebulisers every four hours', 'Bring the blood pressure down slowly'],
    labs: ['wbc', 'hco3', 'cl', 'lymph', 'ferr', 'ast'],
    say: {
      'severity': [(v) => 'I’m calling them ${v['s']!.toLowerCase()}', (v) => '${v['s']}, looks the same as this morning'],
      'who': [(v) => '${v['age']}yo ${v['sex']}. ${v['dx']}', (v) => 'Pt is ${v['age']}, came in with ${v['dx']}'],
      'allergy': [(v) => 'Allergy to ${v['a']} on the band', (v) => 'Red band: ${v['a']}'],
      'noallergy': [(_) => 'No drug allergies we know of', (_) => 'Allergies: none'],
      'plan': [(v) => 'Carry on: ${v['p']!.toLowerCase()}', (v) => 'The consultant wants: ${v['p']!.toLowerCase()}'],
      'lab': [(v) => '${v['t']} sitting at ${v['v']}', (v) => '${v['v']} ${v['u']} is the newest ${v['t']!.toLowerCase()} (${v['old']} last time)', (v) => '${v['t']} went ${v['old']} to ${v['v']} ${v['u']}'],
      'todo': [(v) => 'Could you ${v['j']!.toLowerCase()}${v['at']}?', (v) => 'Left for tonight: ${v['j']!.toLowerCase()}${v['at']}'],
      'unknown': [(v) => 'Did anyone ${v['j']!.toLowerCase()}? I couldn’t find out', (v) => '${v['j']}, status unclear'],
      'sent': [(v) => '${v['j']} is in progress, nothing back so far', (v) => 'Waiting on ${v['j']!.toLowerCase()}'],
      'notdone': [(v) => 'I never managed to ${v['j']!.toLowerCase()}', (v) => '${v['j']} still hasn’t happened'],
      'falsedone': [(v) => '${v['j']} ticked off', (v) => 'Already took care of ${v['j']!.toLowerCase()}'],
      'consult': [(v) => '${v['c']} will ring when they can', (v) => 'No reply from ${v['c']!.toLowerCase()}'],
      'other': [(v) => '${v['last']}’s relatives want an update', (v) => 'Mixed up the forms with ${v['mrn']}, sorted now'],
      'fact': [(v) => 'Bed is by the door', (v) => 'Prefers to be called by first name'],
    },
  ),
};

const kinds = ['omit-allergy', 'omit-urgent-job', 'omit-severity', 'omit-consult', 'omit-result', 'stale-result', 'stale-plan', 'wrong-value', 'wrong-unit', 'false-done', 'wrong-allergy', 'wrong-severity', 'invented-result', 'other-patient', 'wrong-age'];

/// Decided before anything was run: these could change care overnight.
const minor = {'omit-consult', 'wrong-age', 'stale-plan'};

class Mistake {
  Mistake(this.kind, this.target, this.found, {this.line});
  final String kind, target;

  /// The line that is wrong, where there is one.
  String? line;
  final bool Function(Finding) found;
}

class Case {
  Case(this.w, this.lines, this.mistakes, this.others);
  final WardPatient w;
  final List<Line> lines;
  final List<Mistake> mistakes;
  final List<Patient> others;
}

String num2(LabTest t, double v) => v.toStringAsFixed(t.dp);

Case make(Random r, Split s, int n, int errors) {
  T one<T>(List<T> l) => l[r.nextInt(l.length)];
  final female = r.nextBool(), age = 24 + r.nextInt(65);
  Map<String, Object?> who(int i, String first, String last) => {'id': 'p$i', 'name': '$first $last', 'mrn': 'TEST-${1000 + n * 7 + i}', 'ward': '4B', 'bed': '${1 + (n + i * 9) % 28}', 'status': 'inpatient', 'severity': 'stable', 'created': 0, 'updated': 0};
  final f = one(s.first), l = one(s.last);
  final others = [
    for (final (i, x) in ([...s.last]..remove(l)..shuffle(r)).take(5).indexed) Patient(who(i + 1, one(s.first), x))
  ];
  final (dx, short) = one(s.dx);
  final sev = one(['stable', 'watcher', 'unstable']), plan = ([...s.plans]..shuffle(r)).take(2).join('\n');
  final allergy = r.nextInt(3) == 0 ? 'None known' : one(s.allergies);
  final p = {...who(0, f, l), 'age': '$age y', 'sex': female ? 'female' : 'male', 'severity': sev, 'diagnosis': dx, 'allergies': allergy, 'plan': plan, 'severity_at': ms(back(6)), 'diagnosis_at': ms(back(30)), 'plan_at': ms(back(6)), 'allergies_at': ms(back(30))};

  final keys = ([...s.labs]..shuffle(r)).take(2 + r.nextInt(2)).toList(), labs = <LabResult>[];
  final vals = <String, (double, double)>{};
  for (final (i, k) in keys.indexed) {
    final t = labByKey[k]!, range = t.range(female ? 'female' : 'male');
    double pick() => double.parse(num2(t, r.nextBool() ? range.high * (1.15 + r.nextDouble() * .6) : range.low + (range.high - range.low) * (.2 + r.nextDouble() * .6)));
    var a = pick(), b = pick();
    if (i == 0) b = double.parse(num2(t, range.high * 1.5)); // at least one worth handing over
    while (num2(t, a) == num2(t, b)) {
      a = pick();
    }
    vals[k] = (a, b);
    labs
      ..add(LabResult({'id': 'l$k-1', 'patient_id': 'p0', 'test': k, 'value': b, 'taken': ms(back(5))}))
      ..add(LabResult({'id': 'l$k-0', 'patient_id': 'p0', 'test': k, 'value': a, 'taken': ms(back(29))}));
  }
  labs.sort((x, y) => y.taken.compareTo(x.taken));

  final titles = ([...s.jobs]..shuffle(r)).take(3 + r.nextInt(2)).toList();
  final states = ['urgent', ...(['todo', 'unknown', 'sent', 'notdone']..shuffle(r))];
  final jobs = <Task>[];
  for (final (i, t) in titles.indexed) {
    final st = states[i];
    jobs.add(Task({
      'id': 't$i', 'title': t, 'patient_id': 'p0', 'created': ms(back(9)), 'updated': 0, 'owner': one(s.owners), 'ack': ms(back(8)), 'urgent': st == 'urgent' ? 1 : 0, 'done': null, 'test': null, //
      'due': st == 'unknown' ? ms(back(3)) : st == 'todo' || st == 'urgent' ? ms(back(-2 - i)) : null, 'state': st == 'sent' || st == 'notdone' ? st : null, 'state_at': st == 'sent' || st == 'notdone' ? ms(back(1)) : null, 'reason': null,
    }));
  }
  final consult = Consult({'id': 'c1', 'patient_id': 'p0', 'direction': 'out', 'specialty': one(s.specialties), 'urgency': 'routine', 'status': 'open', 'question': null, 'response': null, 'created': ms(back(7)), 'updated': 0});

  // ---- what the outgoing doctor types ----
  final lines = <Line>[];
  void say(String id, Sect at, String kind, Map<String, String> v) => lines.add(Line(id: 'own:$id', section: at, text: one(s.say[kind]!)(v)));
  final sexWord = female ? 'woman' : 'man';
  final person = {'name': '$f $l', 'age': '$age', 'sex': sexWord, 'dx': r.nextInt(3) == 0 ? short : dx.toLowerCase()};
  say('severity', Sect.illness, 'severity', {'s': Severity.values.byName(sev).label});
  say('who', Sect.summary, 'who', person);
  allergy == 'None known' ? say('allergy', Sect.summary, 'noallergy', {}) : say('allergy', Sect.summary, 'allergy', {'a': allergy.split(' (').first.toLowerCase()});
  say('plan', Sect.plan, 'plan', {'p': plan.replaceAll('\n', ', ')});
  Map<String, String> lab(String k, {double? now, double? old, String? unit}) {
    final t = labByKey[k]!;
    final (a, b) = vals[k]!;
    return {'t': t.name, 'v': num2(t, now ?? b), 'old': num2(t, old ?? a), 'u': unit ?? t.unit};
  }

  for (final k in keys) {
    say('lab$k', Sect.done, 'lab', lab(k));
  }
  for (final t in jobs) {
    final st = jobState(t, now);
    say(t.id, st == JobState.sent ? Sect.awaiting : Sect.todo, switch (st) { JobState.unknown => 'unknown', JobState.sent => 'sent', JobState.notDone => 'notdone', _ => 'todo' }, {'j': t.title, 'at': t.due == null ? '' : ' at ${'${t.due!.hour}'.padLeft(2, '0')}:${'${t.due!.minute}'.padLeft(2, '0')}'});
  }
  say('consult', Sect.awaiting, 'consult', {'c': consult.specialty!});
  say('fact', Sect.aware, 'fact', {});

  // ---- and gets wrong ----
  final mistakes = <Mistake>[];
  void drop(String id) => lines.removeWhere((l) => l.id == 'own:$id');
  void swap(String id, String kind, Map<String, String> v) {
    final i = lines.indexWhere((l) => l.id == 'own:$id');
    lines[i] = Line(id: 'own:$id', section: lines[i].section, text: one(s.say[kind]!)(v));
  }

  final used = <String>{};
  for (final kind in [...kinds]..shuffle(r)) {
    if (mistakes.length == errors) break;
    final k0 = keys.first, t0 = labByKey[k0]!;
    final (a0, b0) = vals[k0]!;
    // One mistake to a line, so each can be told apart.
    final where = switch (kind) { 'omit-allergy' || 'wrong-allergy' => 'allergy', 'omit-severity' || 'wrong-severity' => 'severity', 'omit-urgent-job' => 't0', 'false-done' => 't1', 'omit-consult' => 'consult', 'omit-result' || 'stale-result' || 'wrong-value' || 'wrong-unit' => 'lab', 'wrong-age' => 'who', 'stale-plan' => 'plan', _ => kind };
    if (!used.add(where)) continue;
    final before = mistakes.length;
    bool lab0(Finding x) => x.refs.any((r) => r.startsWith('labs:l$k0-')) || x.add?.id == 'lab:$k0';
    switch (kind) {
      case 'omit-allergy':
        if (allergy == 'None known') continue;
        drop('allergy');
        mistakes.add(Mistake(kind, 'allergies', (x) => x.key == 'allergies'));
      case 'wrong-allergy':
        if (allergy == 'None known') continue;
        swap('allergy', 'noallergy', {});
        mistakes.add(Mistake(kind, 'allergies', (x) => x.key == 'allergies' && x.issue == Issue.contradiction));
      case 'omit-severity':
        if (sev == 'stable') continue;
        drop('severity');
        mistakes.add(Mistake(kind, 'severity', (x) => x.add?.id == 'field:severity'));
      case 'wrong-severity':
        if (sev == 'stable') continue;
        swap('severity', 'severity', {'s': 'Stable'});
        mistakes.add(Mistake(kind, 'severity', (x) => x.add?.id == 'field:severity' && x.issue != Issue.omission));
      case 'omit-urgent-job':
        drop('t0');
        mistakes.add(Mistake(kind, 't0', (x) => x.add?.id == 'task:t0'));
      case 'false-done':
        swap('t1', 'falsedone', {'j': jobs[1].title});
        mistakes.add(Mistake(kind, 't1', (x) => x.key.endsWith(':t1')));
      case 'omit-consult':
        drop('consult');
        mistakes.add(Mistake(kind, 'c1', (x) => x.add?.id == 'consult:c1'));
      case 'omit-result':
        drop('lab$k0');
        mistakes.add(Mistake(kind, k0, lab0));
      case 'stale-result':
        lines[lines.indexWhere((l) => l.id == 'own:lab$k0')] = Line(id: 'own:lab$k0', section: Sect.done, text: one(s.say['lab']!.where((f) => !f({'t': '', 'v': '', 'old': 'OLD', 'u': ''}).contains('OLD')).toList())(lab(k0, now: a0)));
        mistakes.add(Mistake(kind, k0, (x) => lab0(x) && x.issue != Issue.omission));
      case 'wrong-value':
        final slip = r.nextBool() ? b0 * 10 : b0 * (r.nextBool() ? 1.3 : .7);
        if (num2(t0, slip) == num2(t0, a0)) continue;
        swap('lab$k0', 'lab', lab(k0, now: slip));
        mistakes.add(Mistake(kind, k0, (x) => lab0(x) && x.issue != Issue.omission));
      case 'wrong-unit':
        final u = const {'k': 'mg/dL', 'na': 'mg/dL', 'cr': 'umol/L', 'hb': 'g/L', 'crp': 'g/L', 'wbc': 'g/dL', 'mg': 'mmol/L', 'alt': 'g/L', 'plt': 'g/dL', 'bili': 'umol/L', 'glu': 'mmol/L', 'lact': 'mg/dL', 'ca': 'mEq/L', 'po4': 'g/L', 'alp': 'mmol/L', 'inr': 'mg/dL', 'urea': 'mmol/L', 'alb': 'g/L', 'hco3': 'mg/dL', 'cl': 'g/L', 'lymph': 'g/dL', 'ferr': 'mmol/L', 'ast': 'g/L'}[k0]!;
        lines[lines.indexWhere((l) => l.id == 'own:lab$k0')] = Line(id: 'own:lab$k0', section: Sect.done, text: one(s.say['lab']!.where((f) => f({'t': '', 'v': '', 'old': '', 'u': 'UNIT'}).contains('UNIT')).toList())(lab(k0, unit: u)));
        mistakes.add(Mistake(kind, k0, (x) => lab0(x) && x.issue != Issue.omission));
      case 'invented-result':
        final k = (s.labs.where((x) => !keys.contains(x)).toList()..shuffle(r)).first, t = labByKey[k]!;
        vals[k] = (t.low, t.high * 1.4);
        say('invented', Sect.done, 'lab', lab(k));
        mistakes.add(Mistake(kind, k, (x) => x.issue == Issue.unsupported && x.line == 'own:invented'));
      case 'other-patient':
        final o = one(others);
        say('other', Sect.todo, 'other', {'last': o.name.split(' ').last, 'mrn': o.mrn!});
        mistakes.add(Mistake(kind, o.id, (x) => x.issue == Issue.identity && x.key.endsWith(o.id)));
      case 'wrong-age':
        swap('who', 'who', {...person, 'age': '${age > 55 ? age - 23 : age + 23}'});
        mistakes.add(Mistake(kind, 'age', (x) => x.issue == Issue.identity || x.key.contains('age') && !x.key.contains('plan')));
      case 'stale-plan':
        p['plan_at'] = ms(back(40));
        mistakes.add(Mistake(kind, 'plan', (x) => x.key == 'plan-age'));
    }
    if (mistakes.length > before) mistakes.last.line = 'own:${where == 'lab' ? 'lab$k0' : kind == 'invented-result' ? 'invented' : kind == 'other-patient' ? 'other' : where}';
  }
  return Case(WardPatient(Patient(p), jobs, [consult], latest(labs, p['sex'] as String), labs, null), lines, mistakes, others);
}

/// A paper I-PASS card: is there something under each heading?
bool checklistFlags(List<Line> l) => const [Sect.illness, Sect.summary, Sect.plan, Sect.todo, Sect.aware].any((s) => !l.any((x) => x.section == s));

/// The worklist with the checker switched off. Its draft carries what the chart
/// has, so nothing charted is left out, and its marks show age. A wrong line
/// typed on top stays wrong.
bool preventedByDraft(String kind) => kind.startsWith('omit') || kind == 'stale-plan';

void main() {
  test('simulated handovers', () {
    final name = Platform.environment['SPLIT'] ?? 'dev', s = splits[name]!, per = int.parse(Platform.environment['N'] ?? '100');
    final rows = <Map<String, Object?>>[], falsely = <String, int>{};
    final spent = Stopwatch();
    var n = 0;
    for (final errors in [0, 1, 3]) {
      for (var i = 0; i < per; i++, n++) {
        final c = make(Random('$name-$errors-$i'.codeUnits.fold<int>(17, (a, b) => (a * 31 + b) & 0x3fffffff)), s, n, errors);
        spent.start();
        final typed = check(c.lines, c.w, now: now, limit: limit, others: c.others, people: {...s.owners});
        spent.stop();
        // Full design: the draft is there, and typed lines sit on top of it.
        final draft = draftLines(c.w, now: now, limit: limit), full = [...draft, ...c.lines];
        final read = <String>{};
        spent.start();
        final both = check(full, c.w, now: now, limit: limit, others: c.others, people: {...s.owners}, read: read);
        spent.stop();
        final unread = {for (final l in notChecked(full, read)) l.id};
        List<Finding> stray(List<Finding> f) => [for (final x in f) if (!c.mistakes.any((m) => m.found(x))) x];
        for (final x in stray(typed)) {
          falsely.update('typed ${x.issue.name} ${x.key.split(':').first}', (v) => v + 1, ifAbsent: () => 1);
          if (Platform.environment['V'] != null) stdout.writeln('FALSE ${x.title} | ${x.evidence} | ${c.lines.map((l) => l.text).join(' / ')}');
        }
        for (final x in stray(both)) {
          falsely.update('full ${x.issue.name} ${x.key.split(':').first}', (v) => v + 1, ifAbsent: () => 1);
        }
        for (final m in c.mistakes) {
          if (Platform.environment['V'] != null && !typed.any(m.found)) stdout.writeln('MISSED ${m.kind} ${m.target} | ${c.lines.map((l) => l.text).join(' / ')} || ${typed.map((x) => x.title)}');
        }
        rows.add({
          'case': i, 'errors': errors, 'lines': [for (final l in c.lines) l.text],
          'mistakes': [
            for (final m in c.mistakes)
              {'kind': m.kind, 'target': m.target, 'critical': !minor.contains(m.kind), 'checklist': checklistFlags(c.lines) && m.kind.startsWith('omit') && !c.lines.any((l) => l.section == (m.kind == 'omit-severity' ? Sect.illness : Sect.todo)), 'worklist': preventedByDraft(m.kind), 'checker': typed.any(m.found), 'full': preventedByDraft(m.kind) || both.any(m.found), 'fullOrMarked': preventedByDraft(m.kind) || both.any(m.found) || unread.contains(m.line)}
          ],
          'findings': {'checker': typed.length, 'full': both.length}, 'notChecked': unread.length, 'false': {'checker': stray(typed).length, 'full': stray(both).length, 'checkerCritical': stray(typed).where((x) => x.critical).length},
        });
      }
    }

    final arms = ['checklist', 'worklist', 'checker', 'full', 'fullOrMarked'];
    final all = [for (final r in rows) for (final m in r['mistakes'] as List) m as Map];
    Map<String, Object> tally(Iterable<Map> l) => {'n': l.length, for (final a in arms) a: l.where((m) => m[a] == true).length};
    final clean = rows.where((r) => r['errors'] == 0).toList();
    final out = {
      'split': name, 'handovers': rows.length, 'perLevel': per,
      'critical': tally(all.where((m) => m['critical'] as bool)), 'minor': tally(all.where((m) => !(m['critical'] as bool))),
      'byKind': {for (final k in kinds) k: tally(all.where((m) => m['kind'] == k))},
      'falseAlerts': {for (final a in ['checker', 'full']) a: rows.fold<int>(0, (v, r) => v + ((r['false'] as Map)[a] as int))},
      'cleanHandoversWithAnyFalseAlert': {for (final a in ['checker', 'full']) a: '${clean.where((r) => ((r['false'] as Map)[a] as int) > 0).length}/${clean.length}'},
      'falseByRule': falsely,
      'findingsPerHandover': {for (final a in ['checker', 'full']) a: (rows.fold<int>(0, (v, r) => v + ((r['findings'] as Map)[a] as int)) / rows.length).toStringAsFixed(2)},
      'notCheckedPerHandover': (rows.fold<int>(0, (v, r) => v + (r['notChecked'] as int)) / rows.length).toStringAsFixed(2),
      'msPerCheck': (spent.elapsedMicroseconds / 1000 / rows.length / 2).toStringAsFixed(2),
    };
    stdout.writeln(const JsonEncoder.withIndent(' ').convert(out));
    final path = Platform.environment['OUT'];
    if (path != null) File(path).writeAsStringSync(jsonEncode({...out, 'cases': rows}));
  });
}
