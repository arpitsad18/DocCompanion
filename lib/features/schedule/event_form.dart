import 'package:material_ui/material_ui.dart';

import '../../core/forms.dart';
import '../../core/session.dart';
import '../../data/models.dart';
import 'reminders.dart';

String minutesLabel(int m) => switch (m) {
      0 => 'At the time',
      < 60 => '$m min',
      1440 => '1 day',
      _ => '${fmtNum(m / 60, 1)} h',
    };

Future<void> editEvent(BuildContext context, {Event? e, DateTime? day, String? patientId, EventKind kind = EventKind.appointment}) async {
  final db = context.db;
  final now = DateTime.now();
  final base = day == null || dayOf(day) == dayOf(now) ? DateTime(now.year, now.month, now.day, now.hour + 1) : DateTime(day.year, day.month, day.day, 9);
  final mins = e == null ? 60 : e.ends.difference(e.starts).inMinutes;
  var weeks = 1;
  final id = await editRecord(
    context,
    table: 'events',
    title: e == null ? 'New event' : 'Edit event',
    deleteNoun: 'event',
    initial: {
      ...?e?.r,
      if (e == null) ...{'kind': kind.name, 'starts': base.millisecondsSinceEpoch, 'patient_id': patientId, 'remind_min': 15, 'repeat': 1},
      'mins': mins,
    },
    fields: [
      const F.text('title', 'Title', required: true, suggestions: ['Outpatient clinic', 'Ward round', 'Long day', 'Night shift', 'MDT', 'Journal club', 'Grand round', 'M&M meeting', 'Follow-up']),
      F.choice('kind', 'Type', {for (final k in EventKind.values) k.name: k.label}),
      const F.moment('starts', 'Starts'),
      F.choice('mins', 'Lasts', {for (final m in {15, 30, 60, 120, 240, 480, 750, mins}.toList()..sort()) m: minutesLabel(m)}),
      const F.choice('remind_min', 'Remind me', {null: 'No', 0: 'At the time', 15: '15 min before', 60: '1 h before', 1440: '1 day before'}),
      if (e == null) const F.choice('repeat', 'Repeats', {1: 'Doesn’t repeat', 4: 'Weekly, 4 weeks', 12: 'Weekly, 12 weeks', 26: 'Weekly, 26 weeks'}),
      const F.text('location', 'Place'),
      const F.patient(),
      const F.text('notes', 'Notes', lines: 3),
    ],
    beforeSave: (v) {
      weeks = (v['repeat'] as int?) ?? 1;
      return {
        for (final x in v.entries)
          if (x.key != 'mins' && x.key != 'repeat') x.key: x.value,
        'ends': (v['starts'] as num).toInt() + (v['mins'] as int) * 60000,
      };
    },
  );
  if (id == null) return;
  final saved = db.byId('events', id);
  if (saved == null) return; // deleted
  if (weeks > 1) {
    final s = Event(saved);
    db.transaction(() {
      for (var w = 1; w < weeks; w++) {
        // Calendar arithmetic, so clinics keep their clock time across a DST change.
        DateTime shift(DateTime d) => DateTime(d.year, d.month, d.day + 7 * w, d.hour, d.minute);
        db.put('events', {...saved, 'id': null, 'created': null, 'starts': shift(s.starts), 'ends': shift(s.ends)});
      }
    });
  }
  if (saved['remind_min'] != null) await Reminders.askPermission();
}
