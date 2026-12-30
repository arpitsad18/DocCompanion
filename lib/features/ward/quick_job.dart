import '../../data/models.dart';
import 'ward_model.dart';

/// A job typed the way people write on a paper list:
/// "bed 12 repeat K+ 6pm @Asha !"
class QuickJob {
  QuickJob({required this.title, this.patientId, this.due, this.owner, this.urgent = false, this.bed});
  final String title;
  final String? patientId, owner;
  final DateTime? due;
  final bool urgent;

  /// A bed that was typed but matches nobody, or more than one patient.
  final String? bed;
}

QuickJob parseJob(String text, {required DateTime now, List<Patient> patients = const []}) {
  var s = ' ${text.trim()} ';
  String? take(RegExp r) {
    final m = r.firstMatch(s);
    if (m == null) return null;
    s = s.replaceRange(m.start, m.end, ' ');
    return m.groupCount == 0 ? m[0] : m[1] ?? m[0];
  }

  final urgent = take(RegExp(r'\s(!+|urgent(?:ly)?|asap|stat)(?=\s)', caseSensitive: false)) != null;
  final owner = take(RegExp(r"\s@([A-Za-zÀ-ÿ][\wÀ-ÿ.'’-]*)"));

  String? id, unknownBed;
  final bed = take(RegExp(r'\s(?:bed|b)\s?(\d+[a-z]?)(?=\s)', caseSensitive: false));
  if (bed != null) {
    final hits = patients.where((p) => p.bed?.toLowerCase() == bed.toLowerCase()).toList();
    hits.length == 1 ? id = hits.single.id : unknownBed = bed;
  }

  DateTime? due;
  DateTime day(DateTime d, int h, int m) => DateTime(d.year, d.month, d.day, h, m);
  final tomorrow = take(RegExp(r'\s(tomorrow|tmrw|tom)(?=\s)', caseSensitive: false)) != null;
  final base = tomorrow ? DateTime(now.year, now.month, now.day + 1) : now;
  DateTime clock(int h, int m) {
    final t = day(base, h, m);
    // 2am typed at 11pm is the coming 2am, not one that has gone.
    return tomorrow || now.difference(t) < const Duration(hours: 4) ? t : DateTime(t.year, t.month, t.day + 1, h, m);
  }

  final rel = RegExp(r'\s(?:in\s+|\+)(\d{1,3})\s?(m|min|mins|minutes?|h|hr|hrs|hours?)(?=\s)', caseSensitive: false).firstMatch(s);
  final ampm = RegExp(r'\s(?:at\s+|by\s+)?(1[0-2]|0?[1-9])(?:[:.]([0-5]\d))?\s?(am|pm)(?=\s)', caseSensitive: false).firstMatch(s);
  final hm = RegExp(r'\s(?:at\s+|by\s+)?([01]?\d|2[0-3]):([0-5]\d)(?=\s)', caseSensitive: false).firstMatch(s) ??
      RegExp(r'\s(?:at|by)\s+([01]\d|2[0-3])\.?([0-5]\d)(?:h|hrs)?(?=\s)', caseSensitive: false).firstMatch(s);
  final word = RegExp(r'\s(noon|midday|midnight|tonight)(?=\s)', caseSensitive: false).firstMatch(s);
  Match? used;
  if (rel != null) {
    final n = int.parse(rel[1]!);
    due = now.add(rel[2]!.toLowerCase().startsWith('m') ? Duration(minutes: n) : Duration(hours: n));
    used = rel;
  } else if (ampm != null) {
    due = clock(int.parse(ampm[1]!) % 12 + (ampm[3]!.toLowerCase() == 'pm' ? 12 : 0), int.parse(ampm[2] ?? '0'));
    used = ampm;
  } else if (hm != null) {
    due = clock(int.parse(hm[1]!), int.parse(hm[2]!));
    used = hm;
  } else if (word != null) {
    due = switch (word[1]!.toLowerCase()) { 'tonight' => day(base, 20, 0), 'midnight' => DateTime(base.year, base.month, base.day + 1), _ => day(base, 12, 0) };
    used = word;
  } else if (tomorrow) {
    due = day(base, 9, 0);
  }
  if (used != null) s = s.replaceRange(used.start, used.end, ' ');
  final title = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return QuickJob(title: title.isEmpty ? '' : title[0].toUpperCase() + title.substring(1), patientId: id, due: due, owner: owner, urgent: urgent, bed: unknownBed);
}

/// The row a quick job becomes. Your own jobs count as acknowledged; anyone
/// else's wait for them to say so.
Map<String, Object?> jobRow(QuickJob q, {required String me, required DateTime now, String? patientId}) {
  final mine = q.owner == null || q.owner!.toLowerCase() == 'me' || q.owner!.toLowerCase() == me.toLowerCase();
  return {
    'title': q.title,
    'patient_id': patientId ?? q.patientId,
    'due': q.due,
    'urgent': q.urgent,
    'owner': mine ? me : q.owner,
    'ack': mine ? now : null,
    'test': testIn(q.title)?.key,
  };
}
