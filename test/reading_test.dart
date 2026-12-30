// What the checker does with one typed line under a correct draft: flags it,
// passes it, or shows it as not checked. Wording here was written by hand and
// isn't from any benchmark set.
import 'package:doc_companion/data/models.dart';
import 'package:doc_companion/features/ward/checker.dart';
import 'package:doc_companion/features/ward/draft.dart';
import 'package:doc_companion/features/ward/reading.dart';
import 'package:doc_companion/features/ward/ward_model.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2027, 3, 4, 16);
DateTime at(int h, [int back = 0]) => DateTime(2027, 3, 4 - back, h);
int ms(DateTime d) => d.millisecondsSinceEpoch;

Task job(String id, String title, {DateTime? due, String? state, DateTime? done, bool urgent = false, String? test}) => Task({
      'id': id, 'title': title, 'patient_id': 'p1', 'created': ms(at(8)), 'updated': 0, 'owner': 'Lena', 'ack': ms(at(9)), 'urgent': urgent ? 1 : 0, 'done': done == null ? null : ms(done), 'test': test, //
      'due': due == null ? null : ms(due), 'state': state, 'state_at': state == null ? null : ms(at(14)), 'reason': null,
    });
LabResult lab(String id, String t, double v, DateTime d) => LabResult({'id': id, 'patient_id': 'p1', 'test': t, 'value': v, 'taken': ms(d)});

final labs = [lab('a', 'k', 5.9, at(7)), lab('c', 'hb', 9.1, at(7)), lab('b', 'k', 5.1, at(7, 1)), lab('d', 'hb', 9.8, at(7, 1))];
final w = WardPatient(
  Patient({
    'id': 'p1', 'name': 'Asha Dummett', 'mrn': 'TEST-1', 'ward': 'A', 'bed': '12', 'status': 'inpatient', 'age': '58 y', 'sex': 'female', 'severity': 'watcher', //
    'diagnosis': 'Left lower lobe pneumonia', 'allergies': 'Penicillin (rash), Latex', 'plan': 'IV co-amoxiclav for five days\nKeep nil by mouth\nHold metformin',
    for (final f in ['severity', 'diagnosis', 'plan', 'allergies']) '${f}_at': ms(at(9)), 'created': 0, 'updated': 0,
  }),
  [
    job('u', 'Consent for theatre', due: at(18), urgent: true),
    job('t', 'Repeat potassium', due: at(20), test: 'k'),
    job('s', 'Urine culture', state: 'sent'),
    job('n', 'Change cannula', state: 'notdone'),
    job('o', 'Family meeting', due: at(13)),
    job('d', 'Remove catheter', done: at(11)),
  ],
  [Consult({'id': 'c1', 'patient_id': 'p1', 'direction': 'out', 'specialty': 'General surgery', 'urgency': 'routine', 'status': 'open', 'question': null, 'response': null, 'created': ms(at(10)), 'updated': 0})],
  latest(labs, 'female'),
  labs,
  null,
);
final others = [Patient({'id': 'p2', 'name': 'Will Stone', 'mrn': 'TEST-2', 'ward': 'A', 'bed': '3', 'status': 'inpatient', 'severity': 'stable', 'created': 0, 'updated': 0})];

/// The key of what was found, 'ok' if the line passed, or the words left unread.
String read(Sect at, String text) {
  final line = Line(id: 'own:1', section: at, text: text), l = [...draftLines(w, now: now, limit: const Duration(hours: 24)), line];
  final read = <String>{}, left = <String, List<String>>{};
  final f = check(l, w, now: now, limit: const Duration(hours: 24), others: others, people: {'Lena', 'Marek'}, read: read, left: left);
  expect(f.every((x) => x.line == 'own:1'), isTrue, reason: '$text: ${f.map((x) => x.key)}');
  if (f.isNotEmpty) return f.map((x) => x.key.split(':').first).join(' ');
  return read.contains('own:1') ? 'ok' : 'unread ${left['own:1']?.join(' ') ?? ''}'.trim();
}

void main() {
  void all(String name, Sect at, Map<String, String> m) => test(name, () {
        for (final e in m.entries) {
          expect(read(at, e.key), e.value, reason: e.key);
        }
      });

  all('how sick', Sect.illness, {
    'One to watch': 'unread',
    'Needs watching closely': 'ok',
    'Comfortable': 'severity',
    'Not comfortable': 'unread',
    'Not stable': 'unread',
    'Steady decline': 'unread',
    'Stable but deteriorating': 'severity',
    'Critically ill': 'severity',
  });

  all('who', Sect.summary, {
    '58F, left lower lobe pneumonia': 'ok',
    'Lower lobe pneumonia in a woman of 58': 'ok',
    '58F with right lower lobe pneumonia': 'side',
    '58M, left lower lobe pneumonia': 'sex',
    '85F, left lower lobe pneumonia': 'age',
    '58F, not pneumonia': 'unread not pneumonia',
    'Had asthma 20 years ago': 'unread',
    'Smoked for 30 years': 'unread',
    '58 year old woman, husband is a 60 year old man': 'unread husband 60 man',
    // A word that happens to be the next patient's name. Not passed, and not called another patient.
    'Known renal stone': 'unread',
    'Mr Stone, 58': 'identity',
  });

  all('allergies', Sect.summary, {
    'Allergic to penicillin and latex': 'ok',
    'Allergic to penicillin': 'allergies',
    'Not allergic to penicillin or latex': 'allergies',
    'No known drug allergies': 'allergies',
    'Allergic to penicillin, latex and codeine': 'unread codeine',
    'NKDA apart from penicillin and latex': 'unread NKDA apart',
  });

  all('the plan', Sect.plan, {
    'Continue IV co-amoxiclav for five days': 'ok',
    'Hold metformin': 'ok',
    'IV co-amoxiclav for seven days': 'unread',
    'Oral co-amoxiclav for five days': 'unread Oral',
    'Restart metformin': 'unread',
    'Do not hold metformin': 'plan-off',
    'No longer nil by mouth': 'plan-off',
    'Stop IV co-amoxiclav for five days': 'plan-off',
    'Keep nil by mouth unless surgeons say otherwise': 'unread unless surgeons say otherwise',
  });

  all('results', Sect.done, {
    'K 5.9': 'ok',
    'K up to 5.9': 'ok',
    'K 5.9, was 5.1': 'ok',
    '5.9 for the K, 5.1 yesterday': 'ok',
    'K 5.9 (prev 5.3)': 'lab',
    'K falling, now 5.9': 'trend',
    'Hb climbing: 9.8 then 9.1': 'trend',
    'K 5.9, follow up tomorrow': 'unread follow up tomorrow',
    'K normal at 5.9': 'unread normal',
    'K 5.9, haemolysed': 'unread haemolysed',
    'K 5.9?': 'unread ?',
    'K 5.9, previous 3 admissions': 'unread previous 3 admissions',
    'K 5.9, Hb 9.1, both rising': 'unread both rising',
    'Hb 91 g/L': 'ok',
    'Hb 91': 'unread', // the other unit, or a lost point?
    'Hb 91 g/dL': 'lab',
    'K 59': 'lab',
  });

  all('jobs', Sect.todo, {
    'Consent for theatre 6pm': 'ok',
    'Consent for theatre by 1800': 'ok',
    'Conesnt for theatre at 18:00': 'ok',
    'Consent for theatre at 7pm': 'time',
    'Consent for theatre, Marek to do it': 'owner',
    'Consent for theatre done': 'job',
    'Consent for theatre sent': 'job',
    'Consent for theatre cancelled': 'unread cancelled',
    'Consent for theatre not urgent': 'unread not',
    'Consent for theatre if surgeons agree': 'unread if surgeons agree',
    'Don’t consent for theatre': 'unread Don’t',
    'Not sure if consent for theatre was done': 'ok',
    'Repeat K+ at 8pm': 'ok',
    'Repeat potassium and sodium at 20:00': 'unread sodium',
    'Repeat potassium tomorrow at 20:00': 'unread tomorrow',
    'Change cannula not done': 'ok',
    'Change cannula all done': 'job',
    'Remove catheter': 'job',
    'Family meeting: nobody could tell me if it happened': 'unread could',
    'Buy milk': 'todo',
    'Bleep someone with the culture': 'unread',
  });

  test('a line that was read says so, whatever it leaves out', () {
    expect(read(Sect.awaiting, 'General surgery to review'), 'ok');
    expect(read(Sect.awaiting, 'General surgery reviewed, for theatre'), 'consult');
    expect(read(Sect.awaiting, 'General surgery not coming'), startsWith('unread'));
    expect(read(Sect.done, 'Remove catheter done'), 'ok');
    expect(read(Sect.done, 'Remove catheter done at 15:00'), 'unread 15:00');
  });

  test('times', () {
    List<Set<int>> t(String s) => [for (final x in timesIn(s)) x.minutes];
    expect(t('at 9.40 pm'), [{21 * 60 + 40}]);
    expect(t('by 0730'), [{7 * 60 + 30}]);
    expect(t('at 6'), [{360, 1080}]);
    expect(t('by 1800 ml'), isEmpty);
    expect(t('K 5.9, 2 units, bed 12'), isEmpty);
  });
}
