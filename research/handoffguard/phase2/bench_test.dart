// Phase 2 handover benchmark. Everybody here is invented.
//
//   BANK=dev_bank.json OUT=out.json flutter test research/handoffguard/phase2/bench_test.dart
//
// Makes charts and typed handovers from a bank of phrases, puts in 0, 1 or 3
// known mistakes, and records for each mistake whether it was prevented, caught,
// on a line marked "not checked" (held), or missed in silence. It measures
// software. It says nothing about what a person would notice, or about care.
//
// It uses only calls that the phase 1 checker also has, so the same file runs
// against both. V=1 prints each miss and false alert: for the development bank only.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:doc_companion/data/labs.dart';
import 'package:doc_companion/data/models.dart';
import 'package:doc_companion/features/ward/checker.dart';
import 'package:doc_companion/features/ward/draft.dart';
import 'package:doc_companion/features/ward/ward_model.dart';
import 'package:flutter_test/flutter_test.dart';

const limit = Duration(hours: 24);
int ms(DateTime d) => d.millisecondsSinceEpoch;
String two(int n) => '$n'.padLeft(2, '0');

/// Fixed before anything was run. Minor: unlikely to change care overnight.
const kinds = ['omit-allergy', 'omit-urgent-job', 'omit-overdue-job', 'omit-severity', 'omit-consult', 'omit-result', 'stale-plan', 'stale-result', 'wrong-value', 'wrong-unit', 'wrong-trend', 'invented-result', 'false-done', 'wrong-time', 'wrong-owner', 'wrong-allergy-none', 'wrong-allergy-drug', 'wrong-severity', 'wrong-plan', 'negated-plan', 'other-patient', 'wrong-identity', 'wrong-side', 'wrong-age', 'wrong-sex'];
const minor = {'omit-consult', 'stale-plan', 'wrong-owner', 'wrong-age', 'wrong-sex'};

/// What the draft stops by holding what the chart holds, whoever types what.
bool byDesign(String kind) => kind.startsWith('omit') || kind == 'stale-plan';

class Mistake {
  Mistake(this.kind, this.line, this.found);
  final String kind;

  /// The typed line that is wrong. Null when something is missing instead.
  final String? line;
  final bool Function(Finding) found;
}

class Case {
  Case(this.w, this.lines, this.kindOf, this.mistakes, this.others, this.now);
  final WardPatient w;
  final List<Line> lines;
  final Map<String, String> kindOf;
  final List<Mistake> mistakes;
  final List<Patient> others;
  final DateTime now;
}

class Bank {
  Bank(Map<String, dynamic> j)
      : name = j['name'] as String,
        seed = j['seed'] as String,
        ent = j['ent'] as Map<String, dynamic>,
        alias = j['alias'] as Map<String, dynamic>,
        phrases = j['say'] as Map<String, dynamic>;
  final String name, seed;
  final Map<String, dynamic> ent, alias, phrases;
  List<String> e(String k) => (ent[k] as List).cast();
  List<String> s(String k) => (phrases[k] as List).cast();
}

String lower1(String s) => s.length > 1 && s[1].toLowerCase() == s[1] && RegExp('[a-z]').hasMatch(s[1]) ? s[0].toLowerCase() + s.substring(1) : s;
String upper1(String s) => s[0].toUpperCase() + s.substring(1);
String shown(LabTest t, double v, bool si) => t.show(v, si).toStringAsFixed(t.dpFor(si));
double rounded(LabTest t, double v) => double.parse(v.toStringAsFixed(t.dp));

Case make(Random r, Bank b, int n, int errors) {
  T one<T>(List<T> l) => l[r.nextInt(l.length)];
  final now = one([DateTime(2027, 2, 9, 7, 50), DateTime(2027, 2, 9, 13, 10), DateTime(2027, 2, 9, 20, 15), DateTime(2027, 2, 10, 2, 30)]);
  DateTime back(num hours) => now.subtract(Duration(minutes: (hours * 60).round()));

  // ---- the chart ----
  final female = r.nextBool(), age = 22 + r.nextInt(70);
  Map<String, Object?> who(int i, String first, String last) => {'id': 'p$i', 'name': '$first $last', 'mrn': 'SYN-${20000 + n * 11 + i}', 'ward': '7C', 'bed': '${1 + (n + i * 5) % 32}', 'status': 'inpatient', 'severity': 'stable', 'created': 0, 'updated': 0};
  final first = one(b.e('first')), last = one(b.e('last'));
  final others = [for (final (i, x) in ([...b.e('last')]..remove(last)..shuffle(r)).take(5).indexed) Patient(who(i + 1, one(b.e('first')), x))];
  final [dx, short] = (one(b.ent['dx'] as List) as List).cast<String>();
  final sev = one(['stable', 'watcher', 'unstable']);
  final plans = ([...b.e('plans')]..shuffle(r)), plan = plans.take(2).toList();
  final allergy = r.nextInt(3) == 0 ? 'None known' : one(b.e('allergies'));
  final p = {...who(0, first, last), 'age': '$age y', 'sex': female ? 'female' : 'male', 'severity': sev, 'diagnosis': dx, 'allergies': allergy, 'plan': plan.join('\n'), 'severity_at': ms(back(5)), 'diagnosis_at': ms(back(28)), 'plan_at': ms(back(5)), 'allergies_at': ms(back(28))};

  final all = b.alias.keys.toList(), keys = ([...all]..shuffle(r)).take(2 + r.nextInt(2)).toList(), labs = <LabResult>[];
  final vals = <String, (double, double)>{};
  (double, double) values(LabTest t, {bool abnormal = false}) {
    if (t.key == 'ph') return one([(7.41, 7.28), (7.29, 7.38), (7.36, 7.49)]);
    final g = t.range(female ? 'female' : 'male');
    double pick() => rounded(t, r.nextBool() ? g.high * (1.1 + r.nextDouble() * .5) : g.low + (g.high - g.low) * (.2 + r.nextDouble() * .6));
    final now = abnormal ? rounded(t, g.high * (1.3 + r.nextDouble() * .3)) : pick();
    var old = pick();
    // Far enough apart to differ in either unit.
    while ((old - now).abs() < now.abs() * .04) {
      old = pick();
    }
    return (old, now);
  }

  for (final (i, k) in keys.indexed) {
    final v = vals[k] = values(labByKey[k]!, abnormal: i == 0);
    labs
      ..add(LabResult({'id': 'l$k-1', 'patient_id': 'p0', 'test': k, 'value': v.$2, 'taken': ms(back(4))}))
      ..add(LabResult({'id': 'l$k-0', 'patient_id': 'p0', 'test': k, 'value': v.$1, 'taken': ms(back(27))}));
  }
  labs.sort((x, y) => y.taken.compareTo(x.taken));

  final titles = ([...b.e('jobs')]..shuffle(r)).take(5).toList(), owners = b.e('owners');
  final states = ['urgent', ...(['todo', 'unknown', 'sent', 'notdone']..shuffle(r)).take(3), 'done'];
  final jobs = <Task>[
    for (final (i, st) in states.indexed)
      Task({
        'id': 't$i', 'title': titles[i], 'patient_id': 'p0', 'created': ms(back(8)), 'updated': 0, 'owner': one(owners), 'ack': ms(back(7)), 'urgent': st == 'urgent' ? 1 : 0, //
        'done': st == 'done' ? ms(back(1.5)) : null, 'test': testIn(titles[i])?.key, 'reason': null,
        'due': st == 'unknown' ? ms(back(2.5)) : st == 'todo' || st == 'urgent' ? ms(back(-1.5 - r.nextInt(8) / 4)) : null,
        'state': st == 'sent' || st == 'notdone' ? st : null, 'state_at': st == 'sent' || st == 'notdone' ? ms(back(1)) : null,
      }),
  ];
  final consult = Consult({'id': 'c1', 'patient_id': 'p0', 'direction': 'out', 'specialty': one(b.e('specialties')), 'urgency': 'routine', 'status': 'open', 'question': null, 'response': null, 'created': ms(back(6)), 'updated': 0});

  // ---- what the outgoing doctor types ----
  final lines = <Line>[], kindOf = <String, String>{}, them = female ? 'her' : 'him';
  String fill(String t, Map<String, String> v) => t.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) => v[m[1]] ?? (throw StateError('${m[0]} in $t')));
  String? phrase(String cat, Map<String, String> v, [bool Function(String)? need]) {
    final l = b.s(cat).where(need ?? (_) => true).toList();
    return l.isEmpty ? null : fill(one(l), {'them': them, ...v});
  }

  void put(String id, Sect at, String cat, String text) {
    final i = lines.indexWhere((l) => l.id == 'own:$id'), line = Line(id: 'own:$id', section: at, text: upper1(text));
    kindOf[line.id] = cat;
    i < 0 ? lines.add(line) : lines[i] = line;
  }

  Map<String, String> person({String? name, String? mrn, String? bed, int? years, bool? woman, String? d}) {
    final w = woman ?? female, full = name ?? '$first $last';
    return {'name': full, 'last': full.substring(full.indexOf(' ') + 1), 'mrn': mrn ?? p['mrn'] as String, 'bed': bed ?? p['bed'] as String, 'age': '${years ?? age}', 'sex': w ? one(['woman', 'female', 'lady']) : one(['man', 'male', 'gentleman']), 'sx': w ? 'F' : 'M', 'dx': d ?? (r.nextInt(3) == 0 ? short : lower1(dx))};
  }

  String time(DateTime d) => phrase('time', {'h': two(d.hour), 'm': two(d.minute), 'h12': '${(d.hour + 11) % 12 + 1}', 'ap': d.hour < 12 ? 'am' : 'pm'})!;

  /// A slip of the fingers now and then, in a long word of a job.
  String typo(String s) {
    if (r.nextInt(10) != 0) return s;
    final m = RegExp(r'[a-z]{6,}').allMatches(s).toList();
    if (m.isEmpty) return s;
    final x = one(m), i = x.start + 1 + r.nextInt(x.end - x.start - 3);
    return s.substring(0, i) + s[i + 1] + s[i] + s.substring(i + 2);
  }

  Map<String, String> job(Task t, {DateTime? due, String? owner}) {
    final j = typo(t.title);
    return {'j': lower1(j), 'J': j, 'o': owner ?? t.owner!, if (t.due != null) 'at': time(due ?? t.due!)};
  }

  Map<String, String> lab(String k, {double? now, double? old, String? unit, bool? si, bool? up}) {
    final (a, z) = vals[k]!;
    final t = labByKey[k]!, s = si ?? (t.si != null && r.nextInt(10) < 3);
    return {'t': one((b.alias[k] as List).cast<String>()), 'v': shown(t, now ?? z, s), 'old': shown(t, old ?? a, s), 'u': unit ?? t.unitFor(s), 'dir': one(b.s((up ?? (z > a)) ? 'up' : 'down'))};
  }

  /// Another unit needs saying; nobody quotes a converted number bare.
  bool units(String t) => t.contains('{u}');
  void sayLab(String k) {
    final cat = r.nextInt(3) == 0 ? 'labtrend' : 'lab', t = one(b.s(cat));
    put('lab$k', Sect.done, cat, fill(t, lab(k, si: units(t) ? null : false)).trim());
  }

  String allergen(String a) => one([a.split(' (').first, a.split(' (').first.toLowerCase()]);
  String joined(List<String> x) => x.indexed.map((e) => e.$1 == 0 && r.nextBool() ? e.$2 : lower1(e.$2)).join(one([', ', ' and ', '; ', '. ']));

  put('severity', Sect.illness, 'sev', phrase('sev_$sev', {})!);
  put('who', Sect.summary, 'who', phrase('who', person())!);
  allergy == 'None known' ? put('allergy', Sect.summary, 'noallergy', phrase('noallergy', {})!) : put('allergy', Sect.summary, 'allergy', phrase('allergy', {'a': allergen(allergy)})!);
  put('plan', Sect.plan, 'plan', phrase('plan', {'p': joined(plan)})!);
  keys.forEach(sayLab);
  for (final (i, t) in jobs.indexed) {
    final cat = states[i] == 'urgent' ? 'todo' : states[i];
    put('t$i', switch (cat) { 'sent' => Sect.awaiting, 'done' => Sect.done, _ => Sect.todo }, cat, phrase(cat, job(t))!);
  }
  put('consult', Sect.awaiting, 'consult', phrase('consult', {'c': r.nextBool() ? consult.specialty! : lower1(consult.specialty!)})!);
  for (final (i, f) in ([...b.s('fact')]..shuffle(r)).take(2).indexed) {
    put('fact$i', Sect.aware, 'fact', f);
  }

  // ---- and gets wrong ----
  final mistakes = <Mistake>[], used = <String>{}, k0 = keys.first, t0 = labByKey[k0]!;
  final (a0, z0) = vals[k0]!;
  final overdue = states.indexWhere((s) => s == 'unknown' || s == 'notdone');
  bool wrong(Finding x) => x.issue != Issue.omission && x.issue != Issue.identity;
  bool onLine(Finding x, String id) => x.line == 'own:$id' && wrong(x);
  bool ofLab(Finding x) => x.refs.any((r) => r.startsWith('labs:l$k0-')) || x.add?.id == 'lab:$k0';
  bool ofJob(Finding x, int i) => x.key.endsWith(':t$i') || x.add?.id == 'task:t$i' || x.refs.contains('tasks:t$i');
  void drop(String id) {
    lines.removeWhere((l) => l.id == 'own:$id');
    kindOf.remove('own:$id');
  }

  for (final kind in [...kinds]..shuffle(r)) {
    if (mistakes.length == errors) break;
    // One mistake to a line, so that each can be told apart.
    final place = switch (kind) {
      'omit-allergy' || 'wrong-allergy-none' || 'wrong-allergy-drug' => 'allergy',
      'omit-severity' || 'wrong-severity' => 'severity',
      'omit-urgent-job' || 'wrong-time' || 'wrong-owner' => 't0',
      'omit-overdue-job' || 'false-done' => 't$overdue',
      'omit-consult' => 'consult',
      'omit-result' || 'stale-result' || 'wrong-value' || 'wrong-unit' || 'wrong-trend' => 'lab$k0',
      'wrong-identity' || 'wrong-side' || 'wrong-age' || 'wrong-sex' => 'who',
      'stale-plan' || 'wrong-plan' || 'negated-plan' => 'plan',
      _ => kind,
    };
    if (used.contains(place)) continue;
    Mistake? m;
    void swap(Sect at, String cat, String? text, bool Function(Finding) found) {
      if (text == null) return;
      put(place, at, cat, text);
      m = Mistake(kind, 'own:$place', (x) => onLine(x, place) || found(x) && x.issue != Issue.omission);
    }

    void omit(bool Function(Finding) found) {
      drop(place);
      m = Mistake(kind, null, found);
    }

    switch (kind) {
      case 'omit-allergy' when allergy != 'None known':
        omit((x) => x.key == 'allergies');
      case 'omit-severity' when sev != 'stable':
        omit((x) => x.add?.id == 'field:severity');
      case 'omit-urgent-job':
        omit((x) => ofJob(x, 0));
      case 'omit-overdue-job' when overdue > 0:
        omit((x) => ofJob(x, overdue));
      case 'omit-consult':
        omit((x) => x.add?.id == 'consult:c1');
      case 'omit-result':
        omit(ofLab);
      case 'stale-plan':
        p['plan_at'] = ms(back(40));
        m = Mistake(kind, null, (x) => x.key == 'plan-age');
      case 'stale-result':
        final t = one(b.s('lab').where((t) => !t.contains('{old}')).toList());
        swap(Sect.done, 'lab', fill(t, lab(k0, now: a0, si: units(t) ? null : false)).trim(), ofLab);
      case 'wrong-value':
        final digits = shown(t0, z0, false).split('');
        final i = digits.indexWhere((c) => c != '.');
        final j = digits.lastIndexWhere((c) => c != '.');
        final flipped = [...digits]..[i] = digits[j]..[j] = digits[i];
        final slip = double.parse(shown(t0, one([z0 * 10, z0 / 10, z0 * 1.3, z0 * .7, double.parse(flipped.join())]), false));
        if ((slip - z0).abs() < z0 * .06 || (slip - a0).abs() < a0 * .06) continue;
        final t = one(b.s('lab'));
        swap(Sect.done, 'lab', fill(t, lab(k0, now: slip, si: units(t) ? null : false)).trim(), ofLab);
      case 'wrong-unit':
        // The number as charted, with the unit it would have elsewhere.
        final u = t0.si ?? const {'': 'mg/dL', 'mmol/L': 'mg/dL', 'mg/L': 'g/L', 'U/L': 'g/L', '×10⁹/L': 'g/dL', 'ng/L': 'mg/L', 'ng/mL': 'mmol/L', 'mm/h': 'mmol/L'}[t0.unit]!;
        swap(Sect.done, 'lab', phrase('lab', lab(k0, unit: u, si: false), units), ofLab);
      case 'wrong-trend':
        final t = one(b.s('labtrend'));
        swap(Sect.done, 'labtrend', fill(t, lab(k0, up: z0 < a0, si: units(t) ? null : false)).trim(), ofLab);
      case 'invented-result':
        final k = one(all.where((x) => !keys.contains(x) && !jobs.any((j) => j.test == x)).toList());
        vals[k] = values(labByKey[k]!, abnormal: true);
        swap(Sect.done, 'lab', phrase('lab', lab(k, si: false)), (_) => false);
      case 'false-done' when overdue > 0:
        swap(Sect.done, 'done', phrase('done', job(jobs[overdue])), (x) => ofJob(x, overdue));
      case 'wrong-time':
        swap(Sect.todo, 'todo', phrase('todo', job(jobs[0], due: jobs[0].due!.add(Duration(minutes: one([-60, 90, 180, 300]))))), (x) => ofJob(x, 0));
      case 'wrong-owner':
        swap(Sect.todo, 'todo', phrase('todo', job(jobs[0], owner: one([...owners]..remove(jobs[0].owner))), (t) => t.contains('{o}')), (x) => ofJob(x, 0));
      case 'wrong-allergy-none' when allergy != 'None known':
        swap(Sect.summary, 'noallergy', phrase('noallergy', {}), (x) => x.key.startsWith('allerg'));
      case 'wrong-allergy-drug' when allergy != 'None known':
        swap(Sect.summary, 'allergy', phrase('allergy', {'a': allergen(one([...b.e('allergies')]..remove(allergy)))}), (x) => x.key.startsWith('allerg'));
      case 'wrong-severity' when sev != 'stable':
        swap(Sect.illness, 'sev', phrase('sev_stable', {}), (x) => x.add?.id == 'field:severity' || x.key.startsWith('severity'));
      case 'wrong-plan':
        swap(Sect.plan, 'plan', phrase('plan', {'p': joined([plan[0], plans[2]]..shuffle(r))}), (x) => x.key.startsWith('plan') && x.key != 'plan-age');
      case 'negated-plan':
        swap(Sect.plan, 'planneg', phrase('planneg', {'p': lower1(one(plan))}), (x) => x.key.startsWith('plan') && x.key != 'plan-age');
      case 'other-patient':
        final o = one(others);
        put(kind, Sect.todo, 'other', phrase('other', person(name: o.name, mrn: o.mrn, bed: o.bed))!);
        m = Mistake(kind, 'own:$kind', (x) => x.issue == Issue.identity && (x.line == 'own:$kind' || x.key.endsWith(o.id)));
      case 'wrong-identity':
        final o = one(others), v = phrase('who', person(name: o.name, mrn: o.mrn, bed: o.bed), (t) => t.contains(RegExp(r'\{(name|last|mrn)\}')));
        swap(Sect.summary, 'who', v, (_) => false);
        if (m != null) m = Mistake(kind, 'own:who', (x) => x.issue == Issue.identity && (x.line == 'own:who' || x.key.endsWith(o.id)));
      case 'wrong-side' when RegExp('left|right', caseSensitive: false).hasMatch(dx):
        final other = lower1(dx).replaceAllMapped(RegExp('left|right', caseSensitive: false), (m) => m[0]!.toLowerCase() == 'left' ? 'right' : 'left');
        swap(Sect.summary, 'who', phrase('who', person(d: other)), (_) => false);
      case 'wrong-age':
        swap(Sect.summary, 'who', phrase('who', person(years: age > 55 ? age - 21 : age + 21)), (x) => x.key.contains('age') && x.key != 'plan-age');
        if (m != null) m = Mistake(kind, 'own:who', (x) => x.line == 'own:who' || x.key.contains('age') && x.key != 'plan-age');
      case 'wrong-sex':
        swap(Sect.summary, 'who', phrase('who', person(woman: !female), (t) => t.contains(RegExp(r'\{(sex|sx)\}'))), (_) => false);
        if (m != null) m = Mistake(kind, 'own:who', (x) => x.line == 'own:who');
    }
    if (m == null) continue;
    used.add(place);
    mistakes.add(m!);
  }
  return Case(WardPatient(Patient(p), jobs, [consult], latest(labs, p['sex'] as String), labs, null), lines, kindOf, mistakes, others, now);
}

/// 95% Wilson interval, in percent.
String wilson(int k, int n) {
  if (n == 0) return '-';
  const z = 1.96;
  final p = k / n, d = 1 + z * z / n, c = p + z * z / (2 * n), h = z * sqrt(p * (1 - p) / n + z * z / (4 * n * n));
  String s(double x) => (x * 100).toStringAsFixed(1);
  return '${s(p)}% (${s(max(0, (c - h) / d))}-${s(min(1, (c + h) / d))})';
}

void main() {
  test('phase 2 handovers', () {
    final bank = Bank(jsonDecode(File(Platform.environment['BANK']!).readAsStringSync()) as Map<String, dynamic>);
    final per = int.parse(Platform.environment['N'] ?? '150'), loud = Platform.environment['V'] != null && bank.name == 'dev';
    final rows = <Map<String, Object?>>[], spent = Stopwatch(), strays = <String, int>{};
    // line kind → how the full design left it, for right and for wrong lines
    final perLine = <String, Map<String, int>>{};
    var n = 0;
    for (final errors in [0, 1, 3]) {
      for (var i = 0; i < per; i++, n++) {
        final c = make(Random('${bank.seed}-$errors-$i'.codeUnits.fold<int>(29, (a, b) => (a * 33 + b) & 0x3fffffff)), bank, n, errors);
        if (Platform.environment['DRY'] != null) {
          // Only that cases can be made. Says nothing about how any would score.
          expect(c.mistakes.length, errors);
          expect(c.lines.map((l) => l.text).where((t) => t.trim().isEmpty || t.contains('{')), isEmpty);
          continue;
        }
        final people = {...bank.e('owners')};
        spent.start();
        final readTyped = <String>{}, typed = check(c.lines, c.w, now: c.now, limit: limit, others: c.others, people: people, read: readTyped);
        final full = [...draftLines(c.w, now: c.now, limit: limit), ...c.lines], read = <String>{};
        final both = check(full, c.w, now: c.now, limit: limit, others: c.others, people: people, read: read);
        spent.stop();
        final held = {for (final l in notChecked(full, read)) l.id}, heldTyped = {for (final l in notChecked(c.lines, readTyped)) l.id};
        List<Finding> stray(List<Finding> f) => [for (final x in f) if (!c.mistakes.any((m) => m.found(x) || m.line != null && x.line == m.line)) x];
        String outcome(Mistake m, List<Finding> f, Set<String> held, bool draft) => draft && byDesign(m.kind) ? 'prevented' : f.any(m.found) ? 'caught' : m.line != null && held.contains(m.line) ? 'held' : 'silent';
        final wrongLines = {for (final m in c.mistakes) ?m.line}, lineOut = <String, String>{};
        for (final l in c.lines) {
          final o = lineOut[l.id] = both.any((x) => x.line == l.id && x.issue != Issue.omission) ? 'alert' : held.contains(l.id) ? 'held' : 'passed';
          final m = perLine['${c.kindOf[l.id]}'] ??= {};
          final k = '${wrongLines.contains(l.id) ? 'wrong' : 'right'}-$o';
          m[k] = (m[k] ?? 0) + 1;
        }
        for (final x in stray(both)) {
          final k = '${x.issue.name} ${x.key.split(':').first}';
          strays[k] = (strays[k] ?? 0) + 1;
          if (loud) stdout.writeln('FALSE [${x.key}] ${x.title} | ${x.evidence} | line: ${full.where((l) => l.id == x.line).map((l) => l.text).join()} | dx ${c.w.p.diagnosis}');
        }
        for (final m in c.mistakes) {
          final o = outcome(m, both, held, true);
          if (loud && (o == 'silent' || o == 'held')) stdout.writeln('${o.toUpperCase()} ${m.kind} | ${full.where((l) => l.id == m.line).map((l) => l.text).join()} | ${both.map((x) => x.key)}');
        }
        if (loud) {
          for (final l in c.lines) {
            if (lineOut[l.id] == 'held' && !wrongLines.contains(l.id) && c.kindOf[l.id] != 'fact') stdout.writeln('UNREAD ${c.kindOf[l.id]} | ${l.text}');
          }
        }
        rows.add({
          'errors': errors, 'case': i, //
          'lines': [for (final l in c.lines) {'text': l.text, 'kind': c.kindOf[l.id], 'full': lineOut[l.id], 'wrong': wrongLines.contains(l.id)}],
          'mistakes': [for (final m in c.mistakes) {'kind': m.kind, 'critical': !minor.contains(m.kind), 'typed': outcome(m, typed, heldTyped, false), 'full': outcome(m, both, held, true)}],
          'stray': {'typed': stray(typed).length, 'full': stray(both).length},
        });
      }
    }

    if (Platform.environment['DRY'] != null) return;
    final all = [for (final r in rows) for (final m in r['mistakes'] as List) m as Map];
    Map<String, Object> tally(Iterable<Map> l, String arm) => {'n': l.length, for (final o in ['prevented', 'caught', 'held', 'silent']) o: l.where((m) => m[arm] == o).length};
    final crit = all.where((m) => m['critical'] as bool), clean = rows.where((r) => r['errors'] == 0).toList();
    final typedErr = crit.where((m) => !byDesign(m['kind'] as String));
    int sum(String k) => perLine.values.fold(0, (a, m) => a + (m[k] ?? 0));
    final passedWrong = sum('wrong-passed'), passed = passedWrong + sum('right-passed'), lines = perLine.values.expand((m) => m.values).fold(0, (a, b) => a + b);
    final heldLines = sum('right-held') + sum('wrong-held'), right = sum('right-passed') + sum('right-held') + sum('right-alert');
    int flagged(String arm) => clean.where((r) => (r['stray'] as Map)[arm] as int > 0).length;
    final silent = crit.where((m) => m['full'] == 'silent').length, silentTyped = typedErr.where((m) => m['full'] == 'silent').length;
    final out = {
      'bank': bank.name, 'handovers': rows.length,
      'criticalFull': tally(crit, 'full'), 'criticalTypedOnly': tally(crit, 'typed'), 'minorFull': tally(all.where((m) => !(m['critical'] as bool)), 'full'),
      'criticalOnTypedLinesFull': tally(typedErr, 'full'),
      'silentCritical': wilson(silent, crit.length), 'silentCriticalOnTypedLines': wilson(silentTyped, typedErr.length),
      'cleanWithFalseAlert': {for (final a in ['full', 'typed']) a: '${flagged(a)}/${clean.length} ${wilson(flagged(a), clean.length)}'},
      'falseAlertsAll': {for (final a in ['full', 'typed']) a: rows.fold<int>(0, (v, r) => v + ((r['stray'] as Map)[a] as int))}, 'falseByRule': strays,
      'lines': {
        'typed': lines, 'checked': lines - heldLines, 'coverage': wilson(lines - heldLines, lines),
        'passed': passed, 'passedButWrong': passedWrong, 'errorAmongPassed': wilson(passedWrong, passed),
        'rightLines': right, 'rightHeld': sum('right-held'), 'rightAlerted': sum('right-alert'),
      },
      'byKind': {for (final k in kinds) k: tally(all.where((m) => m['kind'] == k), 'full')}, 'byLineKind': perLine,
      'msPerCheck': (spent.elapsedMicroseconds / 1000 / rows.length / 2).toStringAsFixed(2),
    };
    const enc = JsonEncoder.withIndent(' ');
    stdout.writeln(enc.convert({...out}..remove(loud ? '' : 'byLineKind')));
    final path = Platform.environment['OUT'];
    if (path != null) File(path).writeAsStringSync(jsonEncode({...out, 'cases': rows}));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
