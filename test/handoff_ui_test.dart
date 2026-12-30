// The ward board, handover and scanning as someone would use them.
import 'dart:convert';
import 'dart:io';

import 'package:doc_companion/app.dart';
import 'package:doc_companion/core/session.dart';
import 'package:doc_companion/core/theme.dart';
import 'package:doc_companion/data/models.dart';
import 'package:doc_companion/features/home/shell.dart';
import 'package:doc_companion/features/home/toolkit_tab.dart';
import 'package:doc_companion/features/scan/scan_page.dart';
import 'package:doc_companion/features/settings/sample_data.dart';
import 'package:doc_companion/features/scan/reader.dart';
import 'package:doc_companion/features/ward/draft.dart';
import 'package:doc_companion/features/ward/job_sheet.dart';
import 'package:doc_companion/features/ward/ward_tab.dart';
import 'package:doc_companion/features/work/handover_page.dart';
import 'package:doc_companion/features/work/receive_page.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'screens_test.dart' show RecordedReader, loadFonts;

extension on WidgetTester {
  Future<void> settle([int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await pump(const Duration(milliseconds: 160));
    }
  }

  /// Scrolls the page on top until [f] has been built.
  Future<void> find_(Finder f) async {
    for (final step in [-250.0, 250.0]) {
      for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
        final l = find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical && w.physics is! NeverScrollableScrollPhysics).hitTestable();
        if (l.evaluate().isEmpty) break;
        await drag(l.last, Offset(0, step), warnIfMissed: false);
        await pump(const Duration(milliseconds: 300));
      }
    }
  }

  Future<void> hit(Finder f) async {
    await find_(f);
    await ensureVisible(f.first);
    await settle(2);
    await tap(f.first);
    await settle(4);
  }

  Future<void> say(String s) => hit(find.text(s));
}

void main() {
  setUpAll(loadFonts);

  Future<Session> boot(WidgetTester t, {bool sample = true, bool dark = false, double text = 1}) async {
    t.view
      ..physicalSize = const Size(412, 892) * 2
      ..devicePixelRatio = 2;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    late Session s;
    await t.runAsync(() async {
      s = await testSession();
      s.settings.name = 'Ada Example';
      if (sample) await SampleData.add(s);
    });
    s.settings.theme = dark ? ThemeMode.dark : ThemeMode.light;
    await t.pumpWidget(DocCompanionApp(keys: s.keys, initialSession: s));
    await t.settle();
    return s;
  }

  NavigatorState nav(WidgetTester t) => t.state<DocCompanionAppState>(find.byType(DocCompanionApp)).navigator.currentState!;
  Future<void> open(WidgetTester t, Widget w) async {
    nav(t).push(MaterialPageRoute<void>(builder: (_) => w)).ignore();
    await t.settle();
    for (var i = 0; i < 40 && find.byType(LinearProgressIndicator).evaluate().isNotEmpty; i++) {
      await t.settle(2);
    }
  }

  String media(Session s, String title) => s.db.one('SELECT id FROM media WHERE title = ?', [title])!['id'] as String;

  testWidgets('opens on the ward when someone is on it, otherwise on today', (t) async {
    await boot(t);
    expect(find.byType(WardCard), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await boot(t, sample: false);
    expect(find.byType(WardCard), findsNothing);
    t.state<ShellState>(find.byType(Shell)).go(1);
    await t.settle();
    expect(find.text('No inpatients'), findsOneWidget);
  });

  testWidgets('a job in one line, shown as understood before it is saved', (t) async {
    final s = await boot(t);
    final n = s.db.count('SELECT count(*) FROM tasks');
    await t.say('Add job');
    await t.enterText(find.byType(TextField), 'bed 12 repeat K+ 11pm @Lena !');
    await t.settle(2);
    for (final x in ['Meera Sample', 'Lena', 'Waits for Potassium', 'Urgent']) {
      expect(find.descendant(of: find.byType(BottomSheet), matching: find.text(x)), findsOneWidget, reason: x);
    }
    await t.say('Cancel');
    expect(s.db.count('SELECT count(*) FROM tasks'), n);
    await t.say('Add job');
    await t.enterText(find.byType(TextField), 'bed 99 cannula');
    await t.settle(2);
    await t.tap(find.widgetWithText(FilledButton, 'Add job').last);
    await t.settle();
    expect(s.db.count('SELECT count(*) FROM tasks'), n); // no such bed: refused, not guessed
    await t.enterText(find.byType(TextField), 'bed 12 repeat K+ 11pm @Lena !');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.settle();
    final r = Task(s.db.one("SELECT * FROM tasks WHERE title = 'Repeat K+'")!);
    expect((r.patientId, r.owner, r.ack, r.test, r.urgent), ('demo-1', 'Lena', null, 'k', true));
    await t.pump(const Duration(seconds: 8));
  });

  testWidgets('done with undo; not done with a reason; someone else’s', (t) async {
    final s = await boot(t);
    Task job(String id) => Task(s.db.byId('tasks', id)!);
    final row = find.ancestor(of: find.text('Repeat potassium'), matching: find.byType(JobRow));
    await t.hit(find.descendant(of: row, matching: find.byType(Checkbox)));
    expect(job('demo-t1').done, isTrue);
    await t.say('Undo');
    expect(job('demo-t1').done, isFalse);
    await t.say('Repeat potassium');
    await t.say('Not done');
    await t.say('Patient away');
    expect((job('demo-t1').state, job('demo-t1').reason, job('demo-t1').done), ('notdone', 'Patient away', false));
    expect(find.textContaining('Not done: Patient away'), findsOneWidget);
    await t.say('Repeat potassium');
    await t.say('Lena Example');
    expect((job('demo-t1').owner, job('demo-t1').ack), ('Lena Example', null));
    await t.say('Lena Example has it');
    expect(job('demo-t1').ack, isNotNull);
    await t.pump(const Duration(seconds: 8));
  });

  testWidgets('a handover from draft to accepted, with a stop in the middle', (t) async {
    final s = await boot(t);
    final chart = jsonEncode([s.db.all('SELECT * FROM patients'), s.db.all('SELECT * FROM labs')]);
    await t.say('Hand over');
    final id = s.db.one('SELECT id FROM handovers')!['id'] as String;
    Item item(String p) => handoverItems(s.db, id).firstWhere((i) => i.patientId == p);

    // A slip while editing is caught, and put right from the chart in one tap.
    await t.hit(find.textContaining('Potassium 4.4'));
    await t.enterText(find.byType(TextField).last, 'Potassium 4.3 mmol/L');
    await t.say('Save');
    await t.say('Use the chart’s');
    expect(item('demo-3').lines.firstWhere((l) => l.id == 'lab:k').text, contains('3.4'));

    // Something typed by hand, then the app goes away.
    await t.say('Add a line');
    await t.enterText(find.byType(TextField).last, 'If drowsy, call the registrar');
    await t.say('Save');
    expect(find.text('Not checked against the chart'), findsOneWidget);
    expect(find.text('1 not checked'), findsOneWidget);
    // Partly understood: it says which words weren't.
    await t.say('Add a line');
    await t.enterText(find.byType(TextField).last, 'Potassium 3.4, haemolysed');
    await t.say('Save');
    expect(find.textContaining('Not checked: “haemolysed”'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(DocCompanionApp(keys: s.keys, initialSession: s));
    await t.settle();
    expect(t.renderObject<RenderParagraph>(find.text('Continue handover')).didExceedMaxLines, isFalse);
    await t.say('Continue handover');
    expect(find.text('If drowsy, call the registrar'), findsOneWidget);
    expect(s.db.count('SELECT count(*) FROM handovers'), 1);

    // Leaving out something that matters asks first, and records it if you go on.
    await t.hit(find.textContaining('Urgent: Repeat potassium'));
    await t.say('Remove');
    await t.say('Confirm Ruth Sample');
    expect(find.textContaining('to check for Ruth Sample'), findsOneWidget);
    await t.say('Cancel');
    expect(item('demo-3').confirmed, isNull);
    await t.say('Confirm Ruth Sample');
    await t.say('Confirm anyway');
    expect(item('demo-3').confirmed, isNotNull);
    expect(item('demo-3').open, isNotEmpty);

    // Can't be given half-confirmed, or to nobody.
    await t.say('1 of 3 confirmed');
    expect(s.db.byId('handovers', id)!['status'], 'draft');
    await t.pump(const Duration(seconds: 8));
    for (final n in ['Meera Sample', 'Daniel Sample']) {
      await t.say('Confirm $n');
      if (find.text('Confirm anyway').evaluate().isNotEmpty) await t.say('Confirm anyway');
    }
    await t.say('Hand over 3 patients');
    expect(s.db.byId('handovers', id)!['status'], 'draft');
    await t.pump(const Duration(seconds: 8));
    await t.say('Lena Example');
    await t.say('Hand over 3 patients');
    expect(find.byType(ReceivePage), findsOneWidget);
    expect(find.text('Confirmed with these unresolved'), findsWidgets);
    expect(find.textContaining('Typed by hand'), findsWidgets);
    expect(find.textContaining('Not checked'), findsNWidgets(2)); // the receiver sees which lines nobody could check
    for (var i = 0; i < 3; i++) {
      await t.hit(find.textContaining('I have '));
    }
    expect(s.db.byId('handovers', id)!['status'], 'accepted');
    expect(s.db.byId('tasks', 'demo-t1')!['owner'], 'Lena Example');
    expect(s.db.byId('tasks', 'demo-t4')!['owner'], 'Ada Example'); // no patient, so not part of it
    expect(jsonEncode([s.db.all('SELECT * FROM patients'), s.db.all('SELECT * FROM labs')]), chart);
    await t.pump(const Duration(seconds: 8));
  });

  testWidgets('every way into a handover opens the same checked draft', (t) async {
    final s = await boot(t);
    final ways = <String, Future<void> Function()>{
      'ward': () => t.say('Hand over'),
      'today': () async {
        t.state<ShellState>(find.byType(Shell)).go(0);
        await t.settle();
        await t.say('Handover');
      },
      'toolkit': () async {
        t.state<ShellState>(find.byType(Shell)).go(3);
        await t.settle();
        await t.hit(find.descendant(of: find.byType(ToolkitTab), matching: find.text('Handover')));
      },
    };
    for (final MapEntry(key: name, value: go) in ways.entries) {
      await go();
      expect(find.byType(HandoverPage), findsOneWidget, reason: name);
      if (name == 'ward') {
        await t.say('Add a line');
        await t.enterText(find.byType(TextField).last, 'If drowsy, call the registrar');
        await t.say('Save');
      }
      await t.find_(find.text('Not checked against the chart'));
      expect(find.text('Not checked against the chart'), findsOneWidget, reason: name);
      nav(t).popUntil((r) => r.isFirst);
      await t.settle();
    }
    expect(s.db.count('SELECT count(*) FROM handovers'), 1);
  });

  testWidgets('someone else’s sheet can’t be saved; the right one can, once', (t) async {
    final s = await boot(t);
    newReader = () => RecordedReader('scan_report');
    final n = s.db.count('SELECT count(*) FROM labs');
    await open(t, ScanPage(mediaId: media(s, 'Renal profile'), kind: SheetKind.lab, patientId: 'demo-2'));
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'The sheet doesn’t match Daniel Sample')).onPressed, isNull);
    await t.say('Switch to Meera Sample');
    // Three of the seven are already in the sample chart for that minute.
    await t.say('Checked against the photo. Save 4 results');
    expect(s.db.count('SELECT count(*) FROM labs'), n + 4);
    expect(jsonDecode(s.db.one("SELECT source FROM labs WHERE test = 'cl'")!['source'] as String), allOf(containsPair('raw', '104'), contains('box')));
    await t.say('Undo');
    expect(s.db.count('SELECT count(*) FROM labs'), n);
    await open(t, ScanPage(mediaId: media(s, 'Renal profile'), kind: SheetKind.lab, patientId: 'demo-1'));
    await t.say('Checked against the photo. Save 4 results');
    await t.pump(const Duration(seconds: 8));
    await open(t, ScanPage(mediaId: media(s, 'Renal profile'), kind: SheetKind.lab, patientId: 'demo-1'));
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'No results chosen')).onPressed, isNull);
    nav(t).pop();
    await t.settle();
    expect(s.db.count('SELECT count(*) FROM labs'), n + 4);

    // Nothing from any of this is readable on disk.
    for (final f in s.root.listSync(recursive: true).whereType<File>()) {
      final raw = latin1.decode(f.readAsBytesSync());
      for (final x in ['Meera', 'TEST-0412', 'Potassium']) {
        expect(raw.contains(x), isFalse, reason: '$x in ${f.path}');
      }
    }
  });

  testWidgets('a printed history becomes a draft and leaves the chart alone', (t) async {
    final s = await boot(t);
    newReader = () => RecordedReader('scan_history');
    final before = jsonEncode(s.db.byId('patients', 'demo-4'));
    await open(t, ScanPage(mediaId: media(s, 'Clinic history sheet'), kind: SheetKind.history));
    await t.find_(find.textContaining('That doesn’t mean “none”'));
    expect(find.textContaining('That doesn’t mean “none”'), findsOneWidget);
    await t.say('Checked against the photo. Save as a history');
    final text = (jsonDecode(s.db.one("SELECT data FROM histories")!['data'] as String) as Map)['text'] as Map;
    expect(text['dh.allergies'], 'Latex, itchy rash');
    expect(text.containsKey('fh.fh'), isFalse);
    expect(jsonEncode(s.db.byId('patients', 'demo-4')), before);
    await t.pumpWidget(const SizedBox());
    await t.settle(2);
  });

  for (final dark in [false, true]) {
    testWidgets('big enough to tap, labelled and readable, ${dark ? 'dark' : 'light'}', (t) async {
      final h = t.ensureSemantics();
      final s = await boot(t, dark: dark);
      newReader = () => RecordedReader('scan_report');
      Future<void> ok(String where) async {
        await expectLater(t, meetsGuideline(androidTapTargetGuideline), reason: where);
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline), reason: where);
      }

      await ok('ward');
      await t.say('Repeat potassium');
      await ok('job');
      nav(t).pop();
      await t.settle();
      await t.say('Add job');
      await ok('add job');
      nav(t).pop();
      await t.settle();
      await open(t, const HandoverPage());
      await ok('handover');
      nav(t).pop();
      await t.settle();
      await open(t, ScanPage(mediaId: media(s, 'Renal profile'), kind: SheetKind.lab, patientId: 'demo-1'));
      await ok('scan');
      nav(t).pop();
      await t.settle();
      h.dispose();
    });
  }
  test('every ink reads on every background it is used on', () {
    double c(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
    }

    for (final d in [Dc.light, Dc.dark]) {
      final tintOf = d == Dc.dark ? .16 : .09;
      for (final (n, ink) in [('ink', d.ink), ('ink2', d.ink2), ('primary', d.primary), ('ok', d.ok), ('warn', d.warn), ('danger', d.danger)]) {
        for (final (m, bg) in [('bg', d.bg), ('surface', d.surface), ('sunken', d.sunken)]) {
          expect(c(ink, bg), greaterThanOrEqualTo(4.5), reason: '$n on $m');
        }
      }
      for (final (n, x) in [('warn', d.warn), ('danger', d.danger)]) {
        expect(c(x, Color.alphaBlend(x.withValues(alpha: tintOf), d.surface)), greaterThanOrEqualTo(4.5), reason: '$n on its own tint');
      }
      expect(c(d.onPrimary, d.primary), greaterThanOrEqualTo(4.5));
      expect(c(d.onHero, d.hero), greaterThanOrEqualTo(4.5));
    }
  });

  test('sections stay in I-PASS order', () => expect(Sect.values.map((s) => s.name).toList(), ['illness', 'summary', 'plan', 'done', 'todo', 'awaiting', 'aware']));
}
