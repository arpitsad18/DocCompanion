import 'dart:convert';

import '../../data/db.dart';
import '../../data/labs.dart';
import 'ocr.dart';

/// Something already on file for the same test at the same time.
enum Clash { none, same, different }

({Clash clash, double? old}) clashFor(Db db, String patientId, LabTest t, double value, DateTime taken) {
  final m = DateTime(taken.year, taken.month, taken.day, taken.hour, taken.minute).millisecondsSinceEpoch;
  final l = db.all('SELECT value FROM labs WHERE patient_id = ? AND test = ? AND taken >= ? AND taken < ?', [patientId, t.key, m, m + 60000]);
  if (l.isEmpty) return (clash: Clash.none, old: null);
  final old = (l.first['value'] as num).toDouble();
  // Compared as shown, in either unit.
  bool same(double v) => v.toStringAsFixed(t.dp) == value.toStringAsFixed(t.dp) || t.si != null && (v * t.factor).toStringAsFixed(t.dpFor(true)) == (value * t.factor).toStringAsFixed(t.dpFor(true));
  final hit = [for (final r in l) if (same((r['value'] as num).toDouble())) r];
  return (clash: hit.isEmpty ? Clash.different : Clash.same, old: old);
}

typedef NewLab = ({LabTest test, double value, Box? box, String raw, bool edited});

/// Saves checked results with a note of which photo each came from. All of them
/// go in, or none does. Exact repeats are skipped here too, whatever the screen
/// showed: a double tap can't file the same result twice.
List<String> saveLabs(Db db, {required String patientId, required String mediaId, required DateTime taken, required List<NewLab> results}) => db.transaction(() {
      if (db.byId('patients', patientId) == null) throw StateError('That patient is no longer here');
      final ids = [
        for (final r in results)
          if (clashFor(db, patientId, r.test, r.value, taken).clash != Clash.same)
            db.put('labs', {
              'patient_id': patientId,
              'test': r.test.key,
              'value': r.value,
              'taken': taken,
              'source': jsonEncode({'media': mediaId, if (r.box != null) 'box': r.box!.toJson(), 'raw': r.raw, if (r.edited) 'edited': true}),
            })
      ];
      db.put('media', {'id': mediaId, 'patient_id': patientId, 'taken': taken});
      return ids;
    });

/// Two sheets of the same history make two histories, so say when a photo has
/// been used before.
bool alreadyImported(Db db, String mediaId) =>
    db.count('SELECT count(*) FROM histories WHERE source LIKE ?', ['%$mediaId%']) + db.count('SELECT count(*) FROM labs WHERE source LIKE ?', ['%$mediaId%']) > 0;
