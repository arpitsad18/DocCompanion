// What must hold underneath the screens: upgrades, all-or-nothing saves,
// wrong patients, repeats, and nothing readable left lying about.
import 'dart:convert';
import 'dart:io';

import 'package:doc_companion/core/backup.dart';
import 'package:doc_companion/core/crypto.dart';
import 'package:doc_companion/data/db.dart';
import 'package:doc_companion/data/labs.dart';
import 'package:doc_companion/data/models.dart';
import 'package:doc_companion/features/patients/patient_page.dart' show deletePatient;
import 'package:doc_companion/features/scan/identity.dart';
import 'package:doc_companion/features/scan/lab_import.dart';
import 'package:doc_companion/features/ward/draft.dart';
import 'package:doc_companion/features/work/handover_page.dart';
import 'package:doc_companion/features/work/receive_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('dc_ho');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path);
  });
  tearDown(() => tmp.delete(recursive: true));

  group('upgrading from the version before', () {
    final key = List.generate(32, (i) => i);
    String old({String extra = ''}) {
      final path = '${tmp.path}/old.db';
      final db = sqlite3.open(path)
        ..execute("PRAGMA cipher='chacha20'")
        ..execute("PRAGMA hexkey='${hex(key)}'")
        ..execute(Db.migrations.first)
        ..execute(extra.isEmpty ? 'SELECT 1' : extra)
        ..execute("INSERT INTO patients(id, name, plan, created, updated) VALUES('p1', 'Asha Dummett', 'Watch overnight', 1, 1)")
        ..execute("INSERT INTO tasks(id, title, patient_id, due, created, updated) VALUES('t1', 'Repeat K', 'p1', 5, 1, 1)")
        ..userVersion = 1;
      db.close();
      return path;
    }

    test('keeps every record, and doesn’t invent when a plan was reviewed or who owns a job', () {
      final db = Db.openAt(old(), key);
      final p = Patient(db.byId('patients', 'p1')!), t = Task(db.byId('tasks', 't1')!);
      expect((p.name, p.plan, p.reviewed('plan')), ('Asha Dummett', 'Watch overnight', null));
      expect((t.title, t.owner, t.ack, t.state), ('Repeat K', null, null, null));
      db.close();
    });

    test('if it fails part-way, nothing has changed and it can be tried again', () {
      final path = old(extra: 'CREATE TABLE handover_items(id TEXT)'); // stops the upgrade near its end
      expect(() => Db.openAt(path, key), throwsA(isA<SqliteException>()));
      final db = sqlite3.open(path)
        ..execute("PRAGMA cipher='chacha20'")
        ..execute("PRAGMA hexkey='${hex(key)}'");
      expect(db.userVersion, 1);
      expect(db.select('SELECT name FROM patients').single['name'], 'Asha Dummett');
      expect([for (final r in db.select('PRAGMA table_info(tasks)')) r['name']], isNot(contains('owner')));
      db
        ..execute('DROP TABLE handover_items')
        ..close();
      final again = Db.openAt(path, key);
      expect(again.byId('tasks', 't1')!.containsKey('owner'), isTrue);
      again.close();
    });
  });

  test('a review time moves only when the words do', () async {
    final db = (await testSession()).db;
    final then = DateTime(2020).millisecondsSinceEpoch;
    db.put('patients', {'id': 'p', 'name': 'A', 'plan': 'x', 'plan_at': then});
    db.run('UPDATE patients SET plan_at = ? WHERE id = ?', [then, 'p'], table: 'patients');
    db.put('patients', {'id': 'p', 'bed': '9', 'plan': 'x'});
    expect(db.byId('patients', 'p')!['plan_at'], then);
    db.put('patients', {'id': 'p', 'plan': 'y'});
    expect(db.byId('patients', 'p')!['plan_at'], greaterThan(then));
    db.put('patients', {'id': 'p', 'plan': ''});
    expect(db.byId('patients', 'p')!['plan_at'], isNull);
  });

  group('whose sheet', () {
    Patient p(String name, {String? mrn, String? dob}) => Patient({'id': name, 'name': name, 'mrn': mrn, 'dob': dob});
    test('names', () {
      expect(sameName('DUMMETT, Asha', 'Asha Dummett'), Same.yes);
      expect(sameName('Mrs Asha Dummett', 'Asha Dummett'), Same.yes);
      expect(sameName('A. Dummett', 'Asha Dummett'), Same.maybe);
      expect(sameName('Asha Dummet', 'Asha Dummett'), Same.maybe);
      expect(sameName('Asha Rao Dummett', 'Asha Dummett'), Same.maybe);
      expect(sameName('Usha Dummett', 'Asha Dummett'), Same.no); // siblings, twins
      expect(sameName('Owen Dummett', 'Asha Dummett'), Same.no);
      expect(sameName(null, 'Asha Dummett'), Same.unknown);
    });
    test('one disagreement is enough to stop, one agreement isn’t enough to go', () {
      final a = p('Asha Dummett', mrn: 'TEST-1001', dob: '1968-01-14');
      Verdict v(Whose w) => compareWith(a, w).verdict;
      expect(v(const Whose(name: 'Asha Dummett', mrn: 'test 1001')), Verdict.match);
      expect(v(const Whose(name: 'Asha Dummett')), Verdict.ask);
      expect(v(const Whose()), Verdict.ask);
      expect(v(const Whose(name: 'Asha Dummett', mrn: 'TEST-1007')), Verdict.differs);
      expect(v(Whose(name: 'Asha Dummett', mrn: 'TEST-1001', dob: DateTime(1968, 1, 15))), Verdict.differs);
      expect(v(const Whose(name: 'Usha Dummett', mrn: 'TEST-1001')), Verdict.differs);
    });
    test('two patients that both fit means neither is suggested', () {
      final l = [p('Asha Dummett', dob: '1968-01-14'), p('Dummett Asha', dob: '1968-01-14')];
      expect(whose(l, Whose(name: 'Asha Dummett', dob: DateTime(1968, 1, 14))), isNull);
      expect(whose(l.take(1), Whose(name: 'Asha Dummett', dob: DateTime(1968, 1, 14)))?.name, 'Asha Dummett');
    });
  });

  group('saving scanned results', () {
    final t = DateTime(2026, 3, 9, 6, 30);
    NewLab r(String k, double v) => (test: labByKey[k]!, value: v, box: null, raw: '$v', edited: false);
    Future<Db> ready() async => (await testSession()).db
      ..put('patients', {'id': 'p1', 'name': 'A'})
      ..put('media', {'id': 'm1', 'category': 'document', 'taken': t});

    test('repeats are skipped, a different value for the same minute is kept beside it', () async {
      final db = await ready();
      List<String> save(List<NewLab> l) => saveLabs(db, patientId: 'p1', mediaId: 'm1', taken: t, results: l);
      expect(save([r('k', 5.4), r('na', 136)]).length, 2);
      expect(save([r('k', 5.4), r('na', 136)]), isEmpty);
      expect(clashFor(db, 'p1', labByKey['k']!, 5.9, t).clash, Clash.different);
      expect(save([r('k', 5.9)]).length, 1);
      expect(db.count('SELECT count(*) FROM labs'), 3);
      expect(jsonDecode(db.one('SELECT source FROM labs')!['source'] as String), containsPair('media', 'm1'));
      expect(alreadyImported(db, 'm1'), isTrue);
    });

    test('all of them or none', () async {
      final db = await ready();
      expect(() => saveLabs(db, patientId: 'p1', mediaId: 'm1', taken: t, results: [r('k', 5.4), r('na', double.nan)]), throwsA(anything));
      expect(db.count('SELECT count(*) FROM labs'), 0);
      expect(db.byId('media', 'm1')!['patient_id'], isNull);
      expect(() => saveLabs(db, patientId: 'gone', mediaId: 'm1', taken: t, results: [r('k', 5.4)]), throwsStateError);
      expect(db.count('SELECT count(*) FROM labs'), 0);
    });
  });

  group('taking over', () {
    Future<(Db, Handover)> given() async {
      final s = await testSession();
      s.settings.name = 'Ada Example';
      final db = s.db;
      for (final (i, n) in ['Asha Dummett', 'Owen Testley'].indexed) {
        db.put('patients', {'id': 'p$i', 'name': n, 'plan': 'Plan $i', 'diagnosis': 'D'});
        db.put('tasks', {'id': 'mine$i', 'title': 'Mine', 'patient_id': 'p$i', 'owner': 'Ada Example', 'ack': DateTime(2026)});
        db.put('tasks', {'id': 'none$i', 'title': 'Nobody’s', 'patient_id': 'p$i'});
        db.put('tasks', {'id': 'other$i', 'title': 'Theirs', 'patient_id': 'p$i', 'owner': 'Sam Example'});
        db.put('tasks', {'id': 'hers$i', 'title': 'Given earlier', 'patient_id': 'p$i', 'owner': 'lena example'});
        db.put('tasks', {'id': 'done$i', 'title': 'Done', 'patient_id': 'p$i', 'owner': 'Ada Example', 'done': DateTime.now()});
      }
      final id = startHandover(s);
      db.put('handovers', {'id': id, 'receiver': 'Lena Example', 'status': 'given', 'given': DateTime.now()});
      return (db, Handover(db.byId('handovers', id)!));
    }

    void take(Db db, Handover h, Item i) => acceptItem(db, h, i, readback: 'Got it', now: DateTime.now(), isGiver: (o) => o == h.giver);

    test('moves the giver’s and nobody’s jobs, patient by patient, and changes nothing else', () async {
      final (db, h) = await given();
      final chart = jsonEncode([db.all('SELECT * FROM patients'), db.all('SELECT * FROM labs')]);
      final items = handoverItems(db, h.id);
      final first = items.first;
      take(db, h, first);
      final n = first.patientId.substring(1);
      expect(db.byId('tasks', 'mine$n'), allOf(containsPair('owner', 'Lena Example'), containsPair('ack', isNotNull)));
      expect(db.byId('tasks', 'none$n')!['owner'], 'Lena Example');
      expect(db.byId('tasks', 'hers$n')!['ack'], isNotNull);
      expect(db.byId('tasks', 'other$n'), allOf(containsPair('owner', 'Sam Example'), containsPair('ack', isNull)));
      expect(db.byId('tasks', 'done$n')!['owner'], 'Ada Example');
      expect(db.byId('tasks', 'mine${1 - int.parse(n)}')!['owner'], 'Ada Example');
      expect(db.byId('handovers', h.id)!['status'], 'given');
      take(db, h, items.last);
      expect(db.byId('handovers', h.id)!['status'], 'accepted');
      expect(jsonEncode([db.all('SELECT * FROM patients'), db.all('SELECT * FROM labs')]), chart);
    });

    test('interrupted part-way, nothing has moved', () async {
      final (db, h) = await given();
      db.run("CREATE TRIGGER fail BEFORE UPDATE ON tasks WHEN old.id LIKE 'none%' BEGIN SELECT RAISE(ABORT, 'power cut'); END", const [], table: 'tasks');
      final i = handoverItems(db, h.id).first;
      expect(() => take(db, h, i), throwsA(anything));
      expect(db.count('SELECT count(*) FROM tasks WHERE owner = ?', ['Lena Example']), 0);
      expect(handoverItems(db, h.id).every((x) => x.accepted == null), isTrue);
      db.run('DROP TRIGGER fail', const [], table: 'tasks');
      take(db, h, i);
      expect(db.count('SELECT count(*) FROM tasks WHERE owner = ?', ['Lena Example']), 3);
    });

    test('goes into an encrypted backup and comes back; goes when the patient does', () async {
      final a = await testSession();
      a.db.put('patients', {'id': 'p1', 'name': 'Asha Dummett', 'plan': 'x'});
      final id = startHandover(a);
      final f = await Backup.create(a, 'correct horse battery', iterations: fastIterations);
      expect(latin1.decode(await f.readAsBytes()), isNot(contains('Dummett')));
      final b = await testSession();
      await Backup.restore(b, f, 'correct horse battery');
      expect(handoverItems(b.db, id).single.lines.firstWhere((l) => l.section == Sect.plan).text, 'x');
      expect(b.db.byId('patients', 'p1')!['plan_at'], a.db.byId('patients', 'p1')!['plan_at']);
      await deletePatient(b, 'p1', everything: true);
      expect(b.db.count('SELECT count(*) FROM handovers') + b.db.count('SELECT count(*) FROM handover_items'), 0);
    });

    test('a saved handover carries no patient name of its own', () async {
      final (db, h) = await given();
      for (final r in db.all('SELECT data FROM handover_items')) {
        expect(r['data'], isNot(contains('Dummett')));
        expect(r['data'], isNot(contains('Testley')));
      }
      expect(h.receiver, 'Lena Example');
    });
  });

  test('the new code can’t reach the network, the disk, the log or the clipboard', () {
    final bad = RegExp(r"package:http|dart:io'|HttpClient|Socket|\bprint\(|debugPrint|Clipboard|Share|Printing|getTemporaryDirectory|scratch\(");
    for (final d in ['scan', 'ward']) {
      for (final f in Directory('lib/features/$d').listSync().whereType<File>()) {
        for (final (n, l) in f.readAsLinesSync().indexed) {
          // The engine's own file finds the library on Linux, for tests, by its path.
          if (f.path.endsWith('ort.dart') && l.contains("dart:io'")) continue;
          expect(bad.hasMatch(l.replaceAll(RegExp(r'//.*'), '')), isFalse, reason: '${f.path}:${n + 1} $l');
        }
      }
    }
    for (final f in ['handover_page', 'receive_page']) {
      expect(bad.hasMatch(File('lib/features/work/$f.dart').readAsStringSync()), isFalse, reason: f);
    }
  });
}
