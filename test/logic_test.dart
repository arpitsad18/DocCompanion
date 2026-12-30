import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Canvas, Size;

import 'package:doc_companion/core/csv.dart';
import 'package:doc_companion/core/pdf.dart';
import 'package:doc_companion/data/labs.dart';
import 'package:doc_companion/data/models.dart';
import 'package:doc_companion/features/history/history_model.dart';
import 'package:doc_companion/features/home/search_page.dart';
import 'package:doc_companion/features/media/image_tools.dart';
import 'package:doc_companion/features/patients/patient_page.dart';
import 'package:doc_companion/features/research/pubmed.dart';
import 'package:doc_companion/features/schedule/reminders.dart';
import 'package:doc_companion/features/settings/sample_data.dart';
import 'package:doc_companion/features/tools/calc.dart';
import 'package:doc_companion/features/tools/calculators.dart';
import 'package:doc_companion/features/voice/transcriber.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

import 'helpers.dart';

void main() {
  group('pictures', () {
    // A sideways JPEG with a GPS position and a comment, as a phone would write it.
    Uint8List phonePhoto() {
      final im = img.Image(width: 40, height: 20);
      im.exif.imageIfd.orientation = 6;
      im.exif.imageIfd['Make'] = img.IfdValueAscii('SpyPhone');
      im.exif.gpsIfd['GPSLatitudeRef'] = img.IfdValueAscii('NORTHPOLE');
      final j = img.encodeJpg(im);
      final com = utf8.encode('taken at home');
      return Uint8List.fromList([...j.sublist(0, 2), 0xFF, 0xFE, 0, com.length + 2, ...com, ...j.sublist(2)]);
    }

    test('location, device and comments go; orientation stays', () {
      final raw = phonePhoto();
      expect(latin1.decode(raw), allOf(contains('SpyPhone'), contains('NORTHPOLE'), contains('taken at home')));
      final clean = stripJpeg(raw);
      final s = latin1.decode(clean);
      for (final x in ['SpyPhone', 'NORTHPOLE', 'taken at home']) {
        expect(s, isNot(contains(x)));
      }
      expect(jpegOrientation(raw), 6);
      expect(jpegOrientation(clean), 6);
      expect(img.decodeJpg(clean)!.width, anyOf(40, 20));
    });

    test('junk is left alone rather than crashing', () {
      for (final b in [<int>[], [0xFF, 0xD8], [0xFF, 0xD8, 0xFF, 0xE1, 0xFF, 0xFF, 1], [1, 2, 3, 4, 5]]) {
        final u = Uint8List.fromList(b);
        expect(stripJpeg(u), u);
        expect(jpegOrientation(u), 1);
      }
    });

    testWidgets('the sorter guesses each kind of picture', (t) async {
      await t.runAsync(() async {
        Future<List<Category>> guess(void Function(Canvas, Size) paint, int w, int h) async {
          final p = await prepare(await drawSample(w, h, paint));
          return p.suggestions;
        }

        expect((await guess(paintChest, 900, 1000)).first, Category.xray);
        expect((await guess(paintCt, 800, 800)).take(2), contains(Category.ct));
        expect((await guess(paintEcg, 1400, 900)).first, Category.ecg);
        expect((await guess(paintHisto, 900, 900)).take(2), contains(Category.microscopy));
        expect((await guess((c, z) => paintReport(c, z, taken: DateTime(2026, 3, 9), dob: DateTime(1968)), 900, 1200)).take(2), contains(Category.bloods));
      });
    });
  });

  group('history', () {
    test('only what was asked is written', () {
      final a = Answers()
        ..complaintNames.add('Chest pain')
        ..text['pc.duration'] = '2 hours';
      final c = complaintByName('Chest pain')!;
      expect(compose(templateById('medical'), a).map((s) => s.title), ['Presenting complaint']);
      a.cycle('hpc.Chest pain.assoc', c.assoc.first);
      a.cycle('hpc.Chest pain.assoc', c.assoc[1]);
      a.cycle('hpc.Chest pain.assoc', c.assoc[1]);
      final t = composeText(compose(templateById('medical'), a));
      expect(t, contains('Chest pain for 2 hours.'));
      expect(t, contains('Associated with ${lowerFirst(c.assoc.first)}.'));
      expect(t, contains('No ${lowerFirst(c.assoc[1])}.'));
      expect(t.toLowerCase(), isNot(contains(c.assoc[2].toLowerCase())));
    });

    test('survives being saved', () {
      final a = Answers()
        ..complaintNames.add('Fever')
        ..text['hpc.story'] = 'Three days'
        ..denyRest('ros', ['Cough', 'Rash']);
      final b = Answers(jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>);
      expect(composeText(compose(templates.first, b)), composeText(compose(templates.first, a)));
    });

    test('abbreviations keep their capitals', () {
      expect(lowerFirst('COPD'), 'COPD');
      expect(lowerFirst('Chest pain'), 'chest pain');
    });

    test('every template refers to real sections', () {
      for (final t in templates) {
        for (final s in t.sections) {
          expect(sections.containsKey(s), true, reason: '${t.id}: $s');
        }
      }
    });
  });

  group('transcripts', () {
    test('spoken punctuation and headings', () {
      expect(tidyDictation('[FINDINGS] the heart is normal {period} no effusion {comma} no pneumothorax {period}'),
          'Findings: The heart is normal. No effusion, no pneumothorax.'.replaceFirst('The', 'the'));
    });
    test('captions over silence are dropped', () {
      for (final g in ['[Music]', ' (inaudible) ', 'Thanks for watching!', 'you']) {
        expect(tidyWhisper(g), '', reason: g);
      }
      expect(tidyWhisper(' Thank you. '), 'Thank you.');
      expect(tidyWhisper('Any chest pain?'), 'Any chest pain?');
    });
    test('one speaker, one paragraph', () {
      final j = joinUtterances([Utterance(0, 2, 0, 'Hello.'), Utterance(2.5, 4, 0, 'Sit down.'), Utterance(4, 5, 1, 'Thanks.')]);
      expect(j.map((u) => u.text), ['Hello. Sit down.', 'Thanks.']);
    });
  });

  group('PubMed', () {
    final xml = File('test/fixtures/efetch.xml').readAsStringSync();
    test('reads an article', () {
      final [a, b] = PubMed.parse(xml);
      expect(a.title, 'Effect of placebo on CO2 & sleep: a randomised trial.');
      expect(a.doi, '10.1000/right.1'); // not the one in the reference list
      expect(a.pmc, 'PMC1234567');
      expect(a.authors, ['Sample AB', 'COIN Trial Group']);
      expect(a.abstract, [('Background', 'Sleep matters.'), ('Methods', 'We tossed coins (P<0.05).')]);
      expect(a.citation, allOf(contains('Sample AB'), contains('J Made Up Trials'), contains('2024'), contains('12(3):101-9')));
      expect(b.year, '1998');
      expect(b.abstract, isEmpty);
      final again = Article.fromJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>);
      expect(again.citation, a.citation);
      expect(again.abstract, a.abstract);
    });

    test('searches, keeps the order, and sends nothing personal', () async {
      final asked = <Uri>[];
      final p = PubMed(MockClient((r) async {
        asked.add(r.url);
        return r.url.path.contains('esearch')
            ? http.Response(jsonEncode({'esearchresult': {'count': '57', 'idlist': ['22222222', '11111111']}}), 200)
            : http.Response.bytes(utf8.encode(xml), 200);
      }));
      final r = await p.search('sleep', study: Study.rct, core: true, years: 5);
      expect(r.total, 57);
      expect(r.items.map((a) => a.pmid), ['22222222', '11111111']);
      final term = asked.first.queryParameters['term']!;
      expect(term, startsWith('(sleep) AND randomized controlled trial[pt] AND ("N Engl J Med"[ta] OR "Lancet"[ta] OR '));
      expect('[ta]'.allMatches(term).length, majorJournals.length);
      expect(majorJournals.toSet().length, majorJournals.length);
      expect('${asked.first}'.length, lessThan(4000)); // sent as a web address
      expect(asked.first.queryParameters['reldate'], '1825');
      expect(asked.first.queryParameters.keys, isNot(contains('email')));
    });

    test('failures read as sentences', () async {
      Future<void> says(MockClient c, String what) =>
          expectLater(PubMed(c).search('x'), throwsA(isA<PubMedError>().having((e) => e.message, 'message', contains(what))));
      await says(MockClient((_) async => throw const SocketException('x')), 'No connection');
      await says(MockClient((_) async => http.Response('nope', 403)), '403');
      await says(MockClient((_) async => http.Response('<html>', 200)), 'unexpected');
      await says(MockClient((r) async => r.url.path.contains('esearch') ? http.Response('{"esearchresult":{"count":"1","idlist":["1"]}}', 200) : http.Response('<html>', 200)), 'unexpected');
    });
  });

  testWidgets('PDFs print units and admit what they can’t print', (t) async {
    await t.runAsync(() async {
      final s = await testSession();
      expect(pdfSafe('5 \u00b5g, SpO₂ 95%, ×10⁹/L'), '5 \u03bcg, SpO2 95%, x10^9/L');
      Future<int> size(String body) async => (await (PdfDoc(title: 'T')..paragraph(body)).build(s.settings)).length;
      final plain = await size('Noradrenaline 0.1 \u00b5g/kg/min → 0.2');
      expect(await size('नमस्ते'), greaterThan(plain)); // carries the notice
    });
  });

  test('documents and saved labels never say "today"', () {
    final now = DateTime.now();
    expect(fmtStamp(now), startsWith('${now.day} '));
    expect(fmtStamp(now), contains('${now.year}'));
    final r = Recording({'id': 'x', 'kind': 'visit', 'started': now.millisecondsSinceEpoch});
    expect(r.label, isNot(contains('oday')));
    final edd = calcById['edd']!;
    expect(edd.run(V({...edd.initial, 'lmp': now.subtract(const Duration(days: 70))})).text, allOf(contains('10 weeks 0 days'), isNot(contains('Today'))));
    // Exports are built from strings, so check the source: relative dates are for the screen.
    for (final (file, from) in [
      ('lib/features/patients/patient_page.dart', 'Future<dynamic> patientPdf('),
      ('lib/features/history/history_export.dart', ''),
      ('lib/core/pdf.dart', ''),
      ('lib/features/work/cme_page.dart', '_export('),
      ('lib/features/work/logbook_page.dart', '_export('),
    ]) {
      final src = File(file).readAsStringSync();
      expect(src.substring(src.indexOf(from)), isNot(matches(RegExp(r'fmtDay(Time)?\('))), reason: file);
    }
  });

  test('spreadsheet cells can’t run as formulas', () {
    final s = utf8.decode(csvBytes([['=1+1', 'a,b', 'say "hi"', -3, '-x'], [null, 'two\nlines']]).sublist(3));
    expect(s, '\'=1+1,"a,b","say ""hi""",-3,\'-x\r\n,"two\nlines"');
  });

  test('lab flags agree with the range on screen', () {
    final cr = labByKey['cr']!, glu = labByKey['glu']!, k = labByKey['k']!;
    expect(cr.flag(cr.store(115, true), 'male', si: true), Flag.normal);
    expect(cr.flag(cr.store(116, true), 'male', si: true), Flag.high);
    expect(cr.flag(1.2, 'female', si: false), Flag.high);
    expect(cr.flag(1.2, 'male', si: false), Flag.normal);
    expect(glu.flag(glu.store(7.8, true), null, si: true), Flag.normal);
    expect(glu.flag(141, null, si: false), Flag.high);
    expect(k.flag(6.5, null, si: false), Flag.critHigh);
    expect(k.flag(2.5, null, si: false), Flag.critLow);
  });

  test('“no known allergies” isn’t shown as an allergy', () {
    for (final s in ['None known', 'NKDA', 'nil', 'No known drug allergies']) {
      expect(allergyFree(s), true, reason: s);
    }
    for (final s in ['Penicillin', 'Novobiocin', 'Nickel', 'Noradrenaline']) {
      expect(allergyFree(s), false, reason: s);
    }
  });

  testWidgets('sample data, search, reminders and clean removal', (t) async {
    await t.runAsync(() async {
      final s = await testSession(), db = s.db;
      await SampleData.add(s);
      expect(SampleData.present(db), true);
      expect(db.count('SELECT count(*) FROM media'), greaterThan(4));

      final f = searchAll(db, 'meera');
      expect(f.patients.single.name, 'Meera Sample');
      expect(f.media, isNotEmpty); // filed under her
      expect(searchAll(db, 'x-ray').media, isNotEmpty);
      expect(searchAll(db, '100%_nothing').patients, isEmpty);
      expect(searchAll(db, 'sample pneumonia').patients.single.id, 'demo-1');

      // Reminders say nothing about the patient unless asked to.
      final now = DateTime.now();
      db.put('events', {'title': 'Review Meera', 'kind': 'appointment', 'starts': now.add(const Duration(hours: 5)), 'ends': now.add(const Duration(hours: 6)), 'remind_min': 60, 'location': 'Bed 12'});
      db.put('events', {'title': 'Too late', 'kind': 'appointment', 'starts': now.add(const Duration(minutes: 5)), 'ends': now.add(const Duration(hours: 1)), 'remind_min': 60});
      final quiet = Reminders.plan(db, detail: false, now: now), full = Reminders.plan(db, detail: true, now: now);
      expect(quiet.map((x) => '${x.title} ${x.body}').join(), isNot(anyOf(contains('Meera'), contains('Bed 12'), contains('potassium'))));
      expect(full.map((x) => x.title), allOf(contains('Review Meera'), contains('Repeat potassium'), isNot(contains('Too late'))));
      expect([for (final x in full) x.at], [for (final x in full) x.at]..sort());

      final before = s.vault.dir.listSync().length;
      expect(before, greaterThan(8));
      db.run("DELETE FROM events WHERE id NOT LIKE 'demo-%'", const [], table: 'events');
      await SampleData.remove(s);
      expect(SampleData.present(db), false);
      expect(s.vault.dir.listSync(), isEmpty);
      for (final x in ['patients', 'media', 'labs', 'events', 'tasks', 'consults', 'notes', 'recordings', 'histories', 'cme', 'logbook']) {
        expect(db.count('SELECT count(*) FROM $x'), 0, reason: x);
      }
    });
  });
}
