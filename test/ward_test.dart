import 'package:doc_companion/data/lab_names.dart';
import 'package:doc_companion/data/labs.dart';
import 'package:doc_companion/data/models.dart';
import 'package:doc_companion/features/ward/checker.dart';
import 'package:doc_companion/features/ward/claims.dart';
import 'package:doc_companion/features/ward/draft.dart';
import 'package:doc_companion/features/ward/quick_job.dart';
import 'package:doc_companion/features/ward/ward_model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

final now = DateTime(2026, 12, 28, 16);
DateTime at(int h, [int m = 0, int day = 28]) => DateTime(2026, 12, day, h, m);
int ms(DateTime d) => d.millisecondsSinceEpoch;

Map<String, Object?> patient([Map<String, Object?> more = const {}]) => {
      'id': 'p1', 'name': 'Asha Dummett', 'mrn': 'TEST-1001', 'age': '58 y', 'sex': 'female', 'ward': '4B', 'bed': '12', 'status': 'inpatient', 'severity': 'watcher', //
      'diagnosis': 'Pneumonia with AKI', 'allergies': 'Penicillin (rash)', 'plan': 'Repeat renal function this evening', //
      'severity_at': ms(at(9)), 'plan_at': ms(at(9)), 'diagnosis_at': ms(at(9, 0, 27)), 'allergies_at': ms(at(9, 0, 26)), 'created': 0, 'updated': 0, ...more,
    };
Task job(String id, String title, {DateTime? due, bool urgent = false, String? test, String? state, DateTime? done, String? owner = 'Lena', DateTime? ack, String? reason, DateTime? created}) => Task({
      'id': id, 'title': title, 'patient_id': 'p1', 'due': due == null ? null : ms(due), 'urgent': urgent ? 1 : 0, 'test': test, 'state': state, 'reason': reason, //
      'state_at': state == null ? null : ms(at(14)), 'done': done == null ? null : ms(done), 'owner': owner, 'ack': ack == null ? null : ms(ack), 'created': ms(created ?? at(8)), 'updated': 0,
    });
LabResult lab(String id, String test, double v, DateTime t) => LabResult({'id': id, 'patient_id': 'p1', 'test': test, 'value': v, 'taken': ms(t)});
WardPatient ward({Map<String, Object?> p = const {}, List<Task> jobs = const [], List<Consult> consults = const [], List<LabResult> labs = const []}) {
  final sorted = [...labs]..sort((a, b) => b.taken.compareTo(a.taken));
  return WardPatient(Patient(patient(p)), jobs, consults, latest(sorted, 'female'), sorted, null);
}

const limit = Duration(hours: 24);
List<Line> own(Map<Sect, List<String>> m) => [for (final e in m.entries) for (final (i, t) in e.value.indexed) Line(id: 'own:${e.key.name}$i', section: e.key, text: t)];
List<Finding> run(List<Line> l, WardPatient w, {List<Patient> others = const []}) => check(l, w, now: now, limit: limit, others: others);

void main() {
  group('a job’s state', () {
    test('no word is not the same as not done', () {
      expect(jobState(job('1', 'x', due: at(12)), now), JobState.unknown);
      expect(jobState(job('1', 'x', due: at(12), state: 'notdone'), now), JobState.notDone);
      expect(jobState(job('1', 'x', due: at(12), state: 'sent'), now), JobState.sent);
      expect(jobState(job('1', 'x', due: at(18)), now), JobState.todo);
      expect(jobState(job('1', 'x', due: at(12), done: at(13)), now), JobState.done);
    });

    test('a later result is offered, and an earlier one isn’t', () {
      final t = job('1', 'Repeat K', test: 'k', created: at(8));
      expect(ward(jobs: [t], labs: [lab('a', 'k', 5.4, at(6))]).answer(t), isNull);
      expect(ward(jobs: [t], labs: [lab('b', 'k', 4.9, at(15)), lab('a', 'k', 5.4, at(6))]).answer(t)?.value, 4.9);
    });

    test('how current something is', () {
      expect(freshness(null, null, now, limit), Fresh.none);
      expect(freshness('x', null, now, limit), Fresh.undated);
      expect(freshness('x', at(15, 0, 27), now, limit), Fresh.stale);
      expect(freshness('x', at(17, 0, 27), now, limit), Fresh.current);
    });
  });

  group('typed jobs', () {
    final p = Patient(patient());
    QuickJob q(String s, {DateTime? n}) => parseJob(s, now: n ?? now, patients: [p]);
    test('everything on one line', () {
      final j = q('bed 12 repeat K+ 6pm @Asha !');
      expect((j.title, j.patientId, j.due, j.owner, j.urgent), ('Repeat K+', 'p1', at(18), 'Asha', true));
      expect(jobRow(j, me: 'Lena', now: now)['test'], 'k');
      expect(jobRow(j, me: 'Lena', now: now)['ack'], isNull);
      expect(jobRow(q('chase CT'), me: 'Lena', now: now)['ack'], now);
    });
    test('times', () {
      expect(q('bloods in 2h').due, at(18));
      expect(q('bloods +30min').due, at(16, 30));
      expect(q('bloods 18:30').due, at(18, 30));
      expect(q('bloods by 1830').due, at(18, 30));
      expect(q('review tomorrow').due, at(9, 0, 29));
      expect(q('review tomorrow 7am').due, at(7, 0, 29));
      expect(q('bloods 2am', n: at(23)).due, at(2, 0, 29));
      expect(q('bloods 15:00').due, at(15)); // an hour ago: late, not tomorrow
    });
    test('numbers that aren’t times or beds stay in the title', () {
      final j = q('Give 2 units, check Hb');
      expect((j.title, j.due, j.patientId), ('Give 2 units, check Hb', null, null));
      expect(q('bed 99 cannula').bed, '99');
      expect(q('   ').title, '');
    });
    test('which test a job is about', () {
      expect(testIn('Repeat K+')?.key, 'k');
      expect(testIn('Repeat potassium')?.key, 'k');
      expect(testIn('Chase blood cultures'), isNull);
      expect(testIn('Check Na and K'), isNull); // two: neither
      expect(testIn('ask about a ca'), isNull);
    });
  });

  group('results quoted in words', () {
    List<(String, double, String?, bool)> c(String s) => [for (final x in labClaims(s)) (x.test.key, x.value, x.unit, x.current)];
    test('found', () {
      expect(c('K+ 5.9'), [('k', 5.9, null, true)]);
      expect(c('potassium is 5.9 mmol/L, repeat at 18:00'), [('k', 5.9, 'mmol/L', true)]);
      expect(c('Creatinine 2.1 → 2.6 mg/dL'), [('cr', 2.1, 'mg/dL', false), ('cr', 2.6, 'mg/dL', true)]);
      expect(c('Hb was 9.1 yesterday'), [('hb', 9.1, null, false)]);
      expect(c('CRP down from 160 to 88.'), [('crp', 160.0, null, false), ('crp', 88.0, null, true)]);
      expect(c('Na 134, K 4.9'), [('na', 134.0, null, true), ('k', 4.9, null, true)]);
    });
    test('passed over', () {
      for (final s in ['if K above 6, call', 'potassium 40 mmol in 1 L', 'target INR 2-3', 'repeat potassium 18:00', 'repeat K in 4 hours', 'Repeat Hb 6pm', 'Hb < 7']) {
        expect(c(s), isEmpty, reason: s);
      }
    });
    test('units', () {
      final hb = labClaims('Hb 91 g/L').single;
      expect(agrees(hb, 9.1), isTrue);
      expect(wrongUnit(labClaims('Hb 91 g/dL').single, 9.1), isTrue);
      expect(foldUnit('µmol/L'), 'umol/L');
      expect(toStored(labByKey['urea']!, 'mg/dL'), isNull);
      expect(toStored(labByKey['cr']!, 'umol/L')! * 88.4, closeTo(1, .01));
    });
  });

  group('names of tests', () {
    test('close is enough only when long', () {
      expect(labNamed('Creatinlne')?.key, 'cr');
      expect(labNamed('Magneslum')?.key, 'mg');
      expect(labNamed('ALP')?.key, 'alp');
      expect(labNamed('AIP'), isNull);
      expect(labNamed('Adjusted calcium'), isNull);
    });
    test('no alias means two tests', () => expect(labByName.length, greaterThan(100)));
  });

  group('the checker', () {
    final jobs = [job('t1', 'Repeat potassium', due: at(18), test: 'k', ack: at(9)), job('t2', 'Chase blood cultures', due: at(12))];
    final labs = [lab('a', 'k', 5.4, at(6, 0, 27)), lab('b', 'k', 4.9, at(6)), lab('c', 'cr', 2.2, at(6))];
    final consult = Consult({'id': 'c1', 'patient_id': 'p1', 'direction': 'out', 'specialty': 'Nephrology', 'urgency': 'urgent', 'status': 'open', 'question': 'Anything else?', 'created': ms(at(10))});
    WardPatient w({Map<String, Object?> p = const {}}) => ward(p: p, jobs: jobs, labs: labs, consults: [consult]);
    List<Line> draft([WardPatient? x]) => draftLines(x ?? w(), now: now, limit: limit);
    List<Line> edit(String id, String text) => [for (final l in draft()) l.id == id ? (Line.fromJson(l.toJson())..text = text) : l];

    test('is silent about its own draft', () => expect(run(draft(), w()).map((f) => f.title), isEmpty));

    test('notices each thing left out', () {
      for (final (id, critical) in [('field:severity', true), ('field:allergies', true), ('field:diagnosis', true), ('field:plan', true), ('task:t1', true), ('task:t2', true), ('consult:c1', true)]) {
        final f = run(draft().where((l) => l.id != id).toList(), w());
        expect(f.map((x) => x.issue), contains(Issue.omission), reason: id);
        expect(f.first.critical, critical, reason: id);
        expect(f.first.add?.id, id);
        expect(run([...draft().where((l) => l.id != id), f.first.add!], w()), isEmpty, reason: 'accepting puts $id right');
      }
    });

    test('notices wrong values, units, old values and results nobody has', () {
      Finding one(String id, String t) => run(edit(id, t), w()).single;
      expect(one('lab:k', 'Potassium 6.9 mmol/L').issue, Issue.contradiction);
      expect(one('lab:k', 'Potassium 5.4 mmol/L').issue, Issue.outdated);
      expect(one('lab:cr', 'Creatinine 2.2 umol/L').title, contains('unit'));
      expect(one('field:diagnosis', 'Pneumonia with AKI. Lactate 4.1').issue, Issue.unsupported);
      expect(run(edit('lab:k', 'K+ 5.4 → 4.9'), w()), isEmpty);
    });

    test('notices the wrong patient', () {
      final o = Patient(patient({'id': 'p2', 'name': 'Owen Testley', 'mrn': 'TEST-2002', 'bed': '3'}));
      for (final t in ['Mr Testley to have CT', 'See TEST-2002', 'bed 3 for echo', 'Owen Testley seen']) {
        final f = run([...draft(), Line(id: 'own:1', section: Sect.aware, text: t)], w(), others: [o]);
        expect(f.first.issue, Issue.identity, reason: t);
      }
      expect(run([...draft(), Line(id: 'own:1', section: Sect.aware, text: '72 yo man')], w()).first.issue, Issue.identity);
      expect(run([...draft(), Line(id: 'own:1', section: Sect.aware, text: 'Bed 12 is by the window')], w(), others: [o]), isEmpty);
    });

    test('allergies', () {
      expect(run(edit('field:allergies', 'NKDA'), w()).single.issue, Issue.contradiction);
      expect(run(edit('field:allergies', 'Allergic to penicillin'), w()), isEmpty);
      expect(run(edit('field:allergies', 'Allergies: latex'), w()).single.critical, isTrue);
      final none = w(p: {'allergies': null, 'allergies_at': null});
      expect(run(draft(none), none), isEmpty); // says "not recorded", which is true
      expect(run([for (final l in draft(none)) l.id == 'field:allergies' ? Line(id: l.id, section: l.section, text: 'NKDA') : l], none).first.issue, Issue.unsupported);
    });

    test('jobs called done that aren’t', () {
      expect(run(edit('task:t1', 'Repeat potassium done'), w()).single.issue, Issue.contradiction);
      expect(run(edit('task:t2', 'Chase blood cultures'), w()).single.issue, Issue.outdated); // the "no word" was taken out
    });

    test('reads a handover nobody drafted here', () {
      final l = own({
        Sect.illness: ['Watcher'],
        Sect.summary: ['58F pneumonia with AKI, allergic to penicillin'],
        Sect.plan: ['Repeat renal function this evening'],
        Sect.done: ['K+ 4.9, creatinine 2.2'],
        Sect.todo: ['Repeat K+ at 18:00', 'Chase cultures, not sure if done'],
        Sect.awaiting: ['Nephrology to review'],
      });
      expect(run(l, w()).map((f) => '${f.issue.name} ${f.title}'), isEmpty);
    });

    test('a stale or undated plan', () {
      final old = w(p: {'plan_at': ms(at(8, 0, 26))}), undated = w(p: {'plan_at': null});
      expect(run(draft(old), old).single.key, 'plan-age');
      expect(run(draft(undated), undated).single.title, contains('No record'));
      expect(draft(old).firstWhere((l) => l.id == 'field:plan').mark, 'Out of date');
    });

    // Found by the simulation: each of these hid behind a correct drafted line.
    test('a wrong typed line under a right drafted one', () {
      List<Finding> typed(Sect at, String t) => run([...draft(), Line(id: 'own:1', section: at, text: t)], w());
      expect(typed(Sect.illness, 'Stable').single.key, 'severity');
      expect(typed(Sect.illness, 'Stable').single.line, 'own:1');
      expect(typed(Sect.aware, 'NKDA').single.key, 'allergies');
      expect(typed(Sect.aware, '35 woman, pneumonia').single.key, 'age');
      final j = jobs.firstWhere((t) => t.doneAt == null);
      expect(typed(Sect.todo, '${j.title} done').where((f) => f.key == 'job:${j.id}').single.issue, Issue.contradiction);
      expect(typed(Sect.todo, j.title), isEmpty, reason: 'saying it twice is not a mistake');
    });

    test('a shortened diagnosis is still a mention', () {
      for (final (chart, said) in [('Acute kidney injury', 'AKI'), ('Diabetic ketoacidosis', 'DKA'), ('Cellulitis of left leg', 'cellulitis')]) {
        final x = w(p: {'diagnosis': chart});
        final l = [for (final d in draftLines(x, now: now, limit: limit)) if (d.id != 'field:diagnosis') d];
        expect(run([...l, Line(id: 'own:1', section: Sect.summary, text: '58 woman, $said')], x).where((f) => f.key == 'diagnosis'), isEmpty, reason: said);
        expect(run(l, x).where((f) => f.key == 'diagnosis'), hasLength(1));
      }
    });

    test('reads its own words for every test the app keeps', () {
      for (final si in [false, true]) {
        for (final t in labByKey.values) {
          for (final m in [1.0, 1.7, .6]) {
            double r(double v) => double.parse(v.toStringAsFixed(t.dp));
            final a = r(t.low + (t.high - t.low) * .3), b = r(t.high * m);
            if (a == b) continue;
            final x = ward(labs: [lab('b', t.key, b, at(15)), lab('a', t.key, a, at(6))]);
            final d = draftLines(x, now: now, limit: limit, si: si), line = d.where((l) => l.id.startsWith('lab:')).single.text;
            expect(labClaims(line).lastOrNull?.test.key, t.key, reason: line);
            expect(check(d, x, now: now, limit: limit, si: si).where((f) => f.key.startsWith('lab:')).map((f) => f.title), isEmpty, reason: line);
          }
        }
      }
    });

    test('says which typed lines it couldn’t check', () {
      List<String> unread(String t) {
        final l = [...draft(), Line(id: 'own:1', section: Sect.aware, text: t)], read = <String>{};
        check(l, w(), now: now, limit: limit, read: read);
        return [for (final x in notChecked(l, read)) x.text];
      }

      expect(unread('Daughter visiting at eight'), ['Daughter visiting at eight']);
      expect(unread('Potassium much the same'), ['Potassium much the same'], reason: 'named, but no number to compare');
      expect(unread('Allergic to penicillin'), isEmpty);
      final j = jobs.firstWhere((t) => t.doneAt == null && t.test == null);
      expect(unread('${j.title}, the registrar has it in hand'), hasLength(1), reason: 'the job is known, what is said of it isn’t');
      expect(run([...draft(), Line(id: 'own:1', section: Sect.aware, text: '${j.title} ticked off')], w()).single.key, 'job:${j.id}');
      expect(unread(j.title), isEmpty);
      expect(unread('Potassium 4.9 and 6.9'), hasLength(1), reason: 'only one of the two numbers was understood');
      expect(run([...draft(), Line(id: 'own:1', section: Sect.aware, text: '6.9 is the newest potassium (5.4 last time)')], w()).single.critical, isTrue);
    });

    test('names with accents, ticks and ages in brackets', () {
      final o = Patient({...patient(), 'id': 'p2', 'name': 'Luis Contrivé', 'mrn': 'TEST-2002', 'bed': '14'});
      List<Finding> typed(Sect at, String t) => run([...draft(), Line(id: 'own:1', section: at, text: t)], w(), others: [o]);
      expect(typed(Sect.aware, 'Contrivé needs a bed').first.issue, Issue.identity);
      expect(typed(Sect.aware, 'Asha Dummett (71), pneumonia').first.key, 'age');
      final j = jobs.firstWhere((t) => t.doneAt == null);
      expect(typed(Sect.todo, '[x] ${j.title}').where((f) => f.key == 'job:${j.id}').single.issue, Issue.contradiction);
      expect(typed(Sect.todo, '[ ] ${j.title}'), isEmpty);
    });

    test('says when the chart has moved on', () {
      final before = edit('task:t1', 'Repeat potassium at six, Lena');
      final after = ward(jobs: [job('t1', 'Repeat potassium', due: at(20), test: 'k', ack: at(9)), jobs[1]], labs: labs, consults: [consult]);
      final f = run(before, after);
      expect(f.single.key, startsWith('moved:'));
      expect(refresh(before, draft(after), {}).firstWhere((l) => l.id == 'task:t1').text, 'Repeat potassium at six, Lena');
      expect(refresh(draft(), draft(after), {}).firstWhere((l) => l.id == 'task:t1').text, contains('20:00'));
      expect(refresh(draft().where((l) => l.id != 'lab:k').toList(), draft(after), {'lab:k'}).any((l) => l.id == 'lab:k'), isFalse);
    });

    test('never gives advice', () {
      final words = RegExp(r'\b(should|must|give|start|stop|consider|recommend|treat)\b', caseSensitive: false);
      final all = [for (final l in draft()) ...run(draft().where((x) => x.id != l.id).toList(), w()), ...run([], w())];
      expect(all, isNotEmpty);
      for (final f in all) {
        expect(words.hasMatch(f.title), isFalse, reason: f.title);
      }
    });
  });
  test('uses the test session helper', () => expect(testSession, isNotNull));
}
