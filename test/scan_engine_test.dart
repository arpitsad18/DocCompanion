// Runs the app's own page reader on the two sample sheets. It needs the ONNX
// Runtime library, so it is skipped unless DC_ORT says where one is:
//   DC_ORT=/path/libonnxruntime.so flutter test test/scan_engine_test.dart
// With DC_WRITE=1 it also refreshes the readings the other tests use.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Canvas;

import 'package:doc_companion/data/models.dart';
import 'package:doc_companion/features/media/image_tools.dart';
import 'package:doc_companion/features/scan/history_sheet.dart';
import 'package:doc_companion/features/scan/lab_sheet.dart';
import 'package:doc_companion/features/scan/reader.dart';
import 'package:doc_companion/features/settings/sample_data.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  final skip = Platform.environment['DC_ORT'] == null ? 'needs DC_ORT' : null;

  testWidgets('reads the sample sheets', skip: skip != null, (t) async {
    await t.runAsync(() async {
      for (final (f, a) in [('Atkinson', 'AtkinsonHyperlegibleNext'), ('AtkinsonMono', 'AtkinsonHyperlegibleMono')]) {
        await (FontLoader(f)..addFont(rootBundle.load('assets/fonts/$a.ttf'))).load();
      }
      final s = await testSession();
      Future<ReadPage> read(void Function(Canvas, Size) paint, String name) async {
        final m = await addImage(s, await drawSample(1200, 1600, paint), category: Category.document);
        final seen = <double>[];
        final p = await PageReader().read(s, m.id, onProgress: seen.add);
        expect(seen, isNotEmpty);
        if (Platform.environment['DC_WRITE'] != null) File('test/fixtures/$name.json').writeAsStringSync(jsonEncode(p.text.toJson()));
        return p;
      }

      final lab = readLabSheet((await read((c, z) => paintReport(c, z, taken: DateTime(2026, 3, 9, 6, 30), dob: DateTime(1968, 1, 14)), 'scan_report')).text);
      expect((lab.head.name?.value, lab.head.mrn?.value, lab.head.dob?.value.date, lab.head.taken?.value.date), ('Meera Sample', 'TEST-0412', DateTime(1968, 1, 14), DateTime(2026, 3, 9, 6, 30)));
      for (final r in lab.rows) {
        printOnFailure('${r.name} ${r.raw} ${r.unit} ${r.doubts}');
      }
      expect({for (final r in lab.rows) if (r.ready) r.test!.key: r.value}, containsPair('k', 5.4));
      expect(lab.rows.length, 7);
      expect(lab.rows.where((r) => r.ready).length, 7);

      final h = readHistorySheet((await read(paintHistory, 'scan_history')).text);
      expect({for (final p in h.parts) if (p.ready) p.part}, {Part.complaint, Part.story, Part.pmh, Part.allergies, Part.meds, Part.social});
      expect(h.parts.firstWhere((p) => p.part == Part.family).blank, isTrue);

      // Called off part-way, it stops and gives nothing back.
      final m = await addImage(s, await drawSample(1200, 1600, paintHistory), category: Category.document);
      final r = PageReader();
      await expectLater(r.read(s, m.id, onProgress: (_) => r.cancel()), throwsA(isA<ReadCancelled>()));
    });
  });
}
