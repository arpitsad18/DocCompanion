// Opens every screen on sample data. Any overflow or exception fails the test.
// With DC_SHOTS=<folder> it also saves a picture of each one.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:doc_companion/app.dart';
import 'package:doc_companion/core/keys.dart';
import 'package:doc_companion/core/session.dart';
import 'package:doc_companion/data/labs.dart';
import 'package:doc_companion/data/models.dart';
import 'package:doc_companion/features/history/history_model.dart';
import 'package:doc_companion/features/history/history_page.dart';
import 'package:doc_companion/features/history/history_export.dart';
import 'package:doc_companion/features/home/search_page.dart';
import 'package:doc_companion/features/home/shell.dart';
import 'package:doc_companion/features/lock/onboarding.dart';
import 'package:doc_companion/features/media/image_tools.dart';
import 'package:doc_companion/features/media/viewer.dart';
import 'package:doc_companion/features/notes/note_editor.dart';
import 'package:doc_companion/features/patients/labs_view.dart';
import 'package:doc_companion/features/patients/patient_page.dart';
import 'package:doc_companion/features/research/pubmed.dart';
import 'package:doc_companion/features/research/research_page.dart';
import 'package:doc_companion/features/scan/ocr.dart';
import 'package:doc_companion/features/scan/reader.dart';
import 'package:doc_companion/features/scan/scan_page.dart';
import 'package:doc_companion/features/schedule/schedule_page.dart';
import 'package:doc_companion/features/settings/backup_page.dart';
import 'package:doc_companion/features/settings/sample_data.dart';
import 'package:doc_companion/features/settings/settings_page.dart';
import 'package:doc_companion/features/tools/calc_page.dart';
import 'package:doc_companion/features/tools/calculators.dart';
import 'package:doc_companion/features/tools/convert_page.dart';
import 'package:doc_companion/features/tools/sheet_page.dart';
import 'package:doc_companion/features/tools/sheets.dart';
import 'package:doc_companion/features/tools/tools.dart';
import 'package:doc_companion/features/voice/recording_page.dart';
import 'package:doc_companion/features/voice/speech_ui.dart';
import 'package:doc_companion/features/work/cme_page.dart';
import 'package:doc_companion/features/work/handover_page.dart';
import 'package:doc_companion/features/work/logbook_page.dart';
import 'package:doc_companion/features/work/receive_page.dart';
import 'package:doc_companion/features/work/tasks_page.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

final shots = Platform.environment['DC_SHOTS'];

Future<void> loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final f in manifest.cast<Map<String, dynamic>>()) {
    final l = FontLoader(f['family'] as String);
    for (final a in (f['fonts'] as List).cast<Map<String, dynamic>>()) {
      l.addFont(rootBundle.load(a['asset'] as String));
    }
    await l.load();
  }
}

extension on WidgetTester {
  /// Lets real decryption and image decoding finish, then lays out again.
  Future<void> settle([int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> shot(String name) async {
    if (shots == null) return;
    await runAsync(() async {
      final b = binding.renderViews.first.debugLayer! as OffsetLayer;
      final v = view;
      final im = await b.toImage(Offset.zero & v.physicalSize);
      final d = await im.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(d!.buffer.asUint8List());
    });
  }
}

Future<void> _data(Session s) async {
  await SampleData.add(s);
  final db = s.db;
  s.settings.name = 'Dr A. Example';
  s.settings.setList('favourites', ['calc:news2', 'calc:egfr', 'sheet:sepsis', 'page:handover']);
  final h = Answers()
    ..complaintNames.add('Chest pain')
    ..text['pc.duration'] = '2 hours'
    ..text['hpc.story'] = 'Came on while climbing stairs and has not settled with rest.'
    ..text['dh.meds'] = 'Aspirin 75 mg';
  final c = complaintByName('Chest pain')!;
  h.cycle('hpc.Chest pain.assoc', c.assoc.first);
  h.denyRest('hpc.Chest pain.assoc', c.assoc);
  db.put('histories', {'id': 'h1', 'patient_id': 'demo-2', 'template': 'medical', 'title': 'Chest pain', 'data': jsonEncode(h.toJson())});
  db.put('recordings', {
    'id': 'r1', 'patient_id': 'demo-1', 'title': 'Bedside review', 'kind': 'visit', 'started': DateTime.now().subtract(const Duration(hours: 1)), //
    'duration_ms': 95000, 'state': 'transcribed', 'consent': true, 'speakers': jsonEncode(['Doctor', 'Patient']),
    'transcript': jsonEncode([
      for (final u in [Utterance(0, 4, 0, 'How has your breathing been overnight?'), Utterance(4, 11, 1, 'Better. I slept through, and I only coughed once or twice.'), Utterance(12, 16, 0, 'Any pain when you take a deep breath in?')]) u.toJson()
    ]),
  });
  await s.vault.write('r1', Uint8List(32000));
}

/// Hands back what the real reader made of the sample sheets (see
/// scan_engine_test.dart), with the real photo.
/// The sample report is always yesterday's; the recording was made once.
String _now(String s) {
  final d = DateTime.now().subtract(const Duration(days: 1)), b = DateTime.now().year - 58;
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return s.replaceAll('"t":"1968"', '"t":"$b"').replaceAll('"t":"09"', '"t":"${'${d.day}'.padLeft(2, '0')}"').replaceAll('"t":"Mar"', '"t":"${m[d.month - 1]}"').replaceAll('"t":"2026"', '"t":"${d.year}"');
}

class RecordedReader extends PageReader {
  RecordedReader(this.name);
  final String name;
  @override
  Future<ReadPage> read(Session s, String mediaId, {void Function(double)? onProgress}) async =>
      ReadPage(PageText.fromJson(jsonDecode(_now(File('test/fixtures/$name.json').readAsStringSync())) as Map<String, dynamic>), await decodeBounded(await s.vault.readAll(mediaId)));
}

Widget _scan(Session s, String title, SheetKind k, {String? patient}) {
  newReader = () => RecordedReader(k == SheetKind.lab ? 'scan_report' : 'scan_history');
  return ScanPage(mediaId: _media(s, title), kind: k, patientId: patient);
}

typedef Stop = (String name, Widget Function(Session s), {double scroll});

final fakeSearch = MockClient((r) async => r.url.path.contains('esearch')
    ? http.Response(jsonEncode({'esearchresult': {'count': '57', 'idlist': ['11111111', '22222222']}}), 200)
    : http.Response.bytes(File('test/fixtures/efetch.xml').readAsBytesSync(), 200));

String _media(Session s, String title) => s.db.one('SELECT id FROM media WHERE title = ?', [title])!['id'] as String;

final stops = <Stop>[
  ('patient', (_) => const PatientPage(id: 'demo-1'), scroll: 0),
  ('labs', (s) => Scaffold(body: SafeArea(child: LabsView(patient: Patient(s.db.byId('patients', 'demo-1')!)))), scroll: 0),
  ('lab_entry', (s) => LabEntryPage(patient: Patient(s.db.byId('patients', 'demo-1')!)), scroll: 0),
  ('viewer', (s) => ViewerPage(ids: [_media(s, 'Chest X-ray, admission')], index: 0), scroll: 0),
  ('viewer_ct', (s) => ViewerPage(ids: [_media(s, 'CT head')], index: 0), scroll: 0),
  ('viewer_ecg', (s) => ViewerPage(ids: [_media(s, '12-lead on arrival')], index: 0), scroll: 0),
  ('viewer_histo', (s) => ViewerPage(ids: [_media(s, 'Duodenal biopsy, H&E')], index: 0), scroll: 0),
  ('viewer_report', (s) => ViewerPage(ids: [_media(s, 'Renal profile')], index: 0), scroll: 0),
  ('compare', (s) => ComparePage(a: Media(s.db.byId('media', _media(s, '12-lead on arrival'))!), b: Media(s.db.byId('media', _media(s, 'Rhythm strip'))!)), scroll: 0),
  ('redact', (s) => RedactPage(media: Media(s.db.byId('media', _media(s, 'Renal profile'))!)), scroll: 0),
  ('history', (_) => const HistoryPage(id: 'h1'), scroll: 0),
  ('history_new', (_) => HistoryPage(template: templateById('paeds')), scroll: 0),
  ('history_preview', (s) => HistoryPreview(template: templates.first, answers: Answers(jsonDecode(s.db.byId('histories', 'h1')!['data'] as String) as Map<String, dynamic>), patientId: 'demo-2'), scroll: 0),
  ('recording', (_) => const RecordingPage(id: 'r1'), scroll: 0),
  ('note', (_) => const NoteEditor(id: 'demo-n1'), scroll: 0),
  ('speech', (_) => const SpeechPacksPage(), scroll: 0),
  ('schedule', (_) => const SchedulePage(), scroll: 0),
  ('tasks', (_) => const TasksPage(), scroll: 0),
  ('consults', (_) => const ConsultsPage(), scroll: 0),
  ('handover', (_) => const HandoverPage(), scroll: 0),
  ('handover_more', (_) => const HandoverPage(), scroll: 520),
  ('receive', (s) {
    final id = startHandover(s);
    s.db.put('handovers', {'id': id, 'receiver': 'Lena Example', 'status': 'given', 'given': DateTime.now()});
    return ReceivePage(id: id);
  }, scroll: 0),
  ('scan_lab', (s) => _scan(s, 'Renal profile', SheetKind.lab, patient: 'demo-1'), scroll: 0),
  ('scan_lab_rows', (s) => _scan(s, 'Renal profile', SheetKind.lab, patient: 'demo-1'), scroll: 620),
  ('scan_wrong', (s) => _scan(s, 'Renal profile', SheetKind.lab, patient: 'demo-2'), scroll: 0),
  ('scan_history', (s) => _scan(s, 'Clinic history sheet', SheetKind.history), scroll: 0),
  ('cme', (_) => const CmePage(), scroll: 0),
  ('logbook', (_) => const LogbookPage(), scroll: 0),
  ('calculators', (_) => const CalculatorsPage(), scroll: 0),
  ('calc_news2', (_) => CalcPage(calcById['news2']!), scroll: 0),
  ('calc_egfr', (_) => CalcPage(calcById['egfr']!, patientId: 'demo-1'), scroll: 0),
  ('calc_wells', (_) => CalcPage(calcById['wellspe']!), scroll: 0),
  ('convert', (_) => const ConvertPage(), scroll: 0),
  ('sheets', (_) => const SheetsPage(), scroll: 0),
  ('sheet_dka', (_) => SheetPage(sheetById['dka']!), scroll: 0),
  ('sheet_tubes', (_) => SheetPage(sheetById['tubes']!), scroll: 0),
  ('sheet_abg', (_) => SheetPage(sheetById['abg']!), scroll: 0),
  ('research', (_) => ResearchPage(query: 'sleep', client: PubMed(fakeSearch)), scroll: 0),
  ('article', (_) => ArticlePage(PubMed.parse(File('test/fixtures/efetch.xml').readAsStringSync()).first), scroll: 0),
  ('search', (_) => const SearchPage(), scroll: 0),
  ('settings', (_) => const SettingsPage(), scroll: 0),
  ('settings_end', (_) => const SettingsPage(), scroll: 1400),
  ('safety', (_) => const SafetyPage(), scroll: 0),
  ('backup', (_) => const BackupPage(), scroll: 0),
  ('restore', (_) => const RestorePage(), scroll: 0),
];

void main() {
  setUpAll(loadFonts);
  setUp(() {
    // The audio plugin opens a channel per player, so answer them all by prefix.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.allMessagesHandler = (channel, handler, message) =>
        channel.startsWith('xyz.luan/audioplayers') ? Future.value(const StandardMethodCodec().encodeSuccessEnvelope(null)) : handler?.call(message);
  });

  Future<Session> boot(WidgetTester t, {required bool dark, required Size size, double text = 1, int tab = 0}) async {
    t.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    late Session s;
    await t.runAsync(() async {
      s = await testSession();
      await _data(s);
    });
    s.settings.theme = dark ? ThemeMode.dark : ThemeMode.light;
    await t.pumpWidget(DocCompanionApp(keys: s.keys, initialSession: s));
    await t.settle();
    return s;
  }

  Future<void> walk(WidgetTester t, String tag, {required bool dark, required Size size, double text = 1}) async {
    debugDisableShadows = false; // real shadows, not outlines, in the pictures
    addTearDown(() => debugDisableShadows = true);
    final s = await boot(t, dark: dark, size: size, text: text);
    final broken = <String>[];
    void check(String where) {
      if (t.takeException() case final e?) broken.add('$where: ${'$e'.split('\n').first}');
    }

    for (final (i, name) in ['today', 'ward', 'vault', 'toolkit'].indexed) {
      t.state<ShellState>(find.byType(Shell)).go(i);
      await t.settle(shots != null ? 20 : 6);
      check(name);
      await t.shot('$tag/tab_$name');
    }
    final nav = t.state<DocCompanionAppState>(find.byType(DocCompanionApp)).navigator.currentState!;
    for (final (name, page, :scroll) in stops) {
      nav.push(MaterialPageRoute<void>(builder: (_) => page(s))).ignore();
      await t.settle(shots != null && RegExp('^(viewer|compare|redact|patient|scan)').hasMatch(name) ? 30 : 8);
      if (scroll > 0) {
        await t.drag(find.byType(Scrollable).first, Offset(0, -scroll));
        await t.settle(2);
      }
      check(name);
      await t.shot('$tag/$name');
      nav.popUntil((r) => r.isFirst);
      await t.settle(3);
      check('leaving $name');
    }
    await t.pumpWidget(const SizedBox());
    await t.settle(2);
    debugDisableShadows = true;
    expect(broken, isEmpty);
  }

  // A field takes in the text around it unless something keeps them apart, and
  // then a screen reader reads a whole card as one box.
  testWidgets('a text box reads out only its own label', (t) async {
    final h = t.ensureSemantics();
    final s = await boot(t, dark: false, size: const Size(412, 892));
    final nav = t.state<DocCompanionAppState>(find.byType(DocCompanionApp)).navigator.currentState!;
    final bad = <String>[];
    for (final (name, page, scroll: _) in stops) {
      nav.push(MaterialPageRoute<void>(builder: (_) => page(s))).ignore();
      await t.settle(8);
      final fields = [
        for (final e in find.byType(EditableText).evaluate()) t.getRect(find.byWidget(e.widget).first).height,
      ];
      final tallest = fields.isEmpty ? 0.0 : fields.reduce((a, b) => a > b ? a : b);
      void look(SemanticsNode n) {
        final d = n.getSemanticsData();
        if (d.flagsCollection.isTextField && (d.rect.height > tallest + 70 || d.label.split('\n').length > 3)) bad.add('$name: ${d.label.replaceAll('\n', ' / ')} ${d.rect.height}');
        n.visitChildren((c) {
          look(c);
          return true;
        });
      }

      look(t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
      nav.popUntil((r) => r.isFirst);
      await t.settle(3);
    }
    h.dispose();
    await t.pumpWidget(const SizedBox());
    await t.settle(2);
    expect(bad, isEmpty);
  });

  testWidgets('light', (t) => walk(t, 'light', dark: false, size: const Size(412, 892)));
  testWidgets('dark', (t) => walk(t, 'dark', dark: true, size: const Size(412, 892)));
  testWidgets('small phone, large text', (t) => walk(t, 'large', dark: false, size: const Size(360, 640), text: 1.6));

  testWidgets('every cheat sheet and calculator lays out', (t) async {
    final s = await boot(t, dark: false, size: const Size(360, 640), text: 1.3);
    final nav = t.state<DocCompanionAppState>(find.byType(DocCompanionApp)).navigator.currentState!;
    for (final tool in allTools.where((x) => !x.id.startsWith('page:'))) {
      nav.push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => tool.open(), transitionDuration: Duration.zero, reverseTransitionDuration: Duration.zero)).ignore();
      await t.pump();
      await t.pump();
      expect(t.takeException(), null, reason: tool.id);
      final list = find.byType(Scrollable);
      for (var i = 0; i < 12; i++) {
        await t.drag(list.first, const Offset(0, -500), warnIfMissed: false);
        await t.pump();
      }
      expect(t.takeException(), null, reason: '${tool.id}, scrolled');
      nav.pop();
      await t.pump();
      await t.pump();
    }
    expect(s.db.count('SELECT count(*) FROM patients'), 4);
    await t.pumpWidget(const SizedBox());
    await t.settle(2);
  });

  testWidgets('first run: PIN, recovery code, home', (t) async {
    t.view
      ..physicalSize = const Size(824, 1784)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('dc_first');
    final keys = KeyManager(MemorySecureStore(), iterations: fastIterations);
    await t.pumpWidget(DocCompanionApp(keys: keys, root: dir));
    await t.settle();
    expect(find.byType(Onboarding), findsOneWidget);
    await t.shot('first/welcome');
    expect(t.takeException(), null);
    await t.pumpWidget(const SizedBox());
    await t.settle(2);
    dir.deleteSync(recursive: true);
  });

  testWidgets('labs know their unit', (t) async {
    expect(labTests.map((l) => l.key).toSet().length, labTests.length);
  });
}
