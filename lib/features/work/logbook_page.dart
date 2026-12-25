import 'package:material_ui/material_ui.dart';

import '../../core/csv.dart';
import '../../core/forms.dart';
import '../../core/pdf.dart';
import '../../core/session.dart';
import '../../core/share.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';

const procedures = [
  'Venepuncture', 'Peripheral IV cannula', 'Arterial blood gas', 'Blood cultures', 'Urinary catheter', 'NG tube', 'Lumbar puncture', 'Paracentesis', //
  'Thoracentesis', 'Chest drain', 'Central venous line', 'Arterial line', 'Endotracheal intubation', 'LMA insertion', 'CPR', 'DC cardioversion',
  'Suturing', 'Incision and drainage', 'Joint aspiration', 'Fracture reduction', 'Casting', 'Bone marrow biopsy', 'Ascitic drain', 'Bedside ultrasound',
  'Normal delivery', 'Caesarean section', 'Episiotomy repair', 'Appendicectomy', 'Hernia repair', 'Laparoscopy', 'Upper GI endoscopy', 'Dialysis line',
];

Future<String?> editLog(BuildContext context, {LogEntry? e}) {
  final past = [for (final r in context.db.all('SELECT procedure, count(*) n FROM logbook GROUP BY procedure ORDER BY n DESC LIMIT 6')) r['procedure'] as String];
  return editRecord(
    context,
    table: 'logbook',
    title: e == null ? 'Log a procedure' : 'Procedure',
    deleteNoun: 'entry',
    initial: e?.r ?? {'role': LogRole.assisted.name, 'date': DateTime.now().millisecondsSinceEpoch},
    fields: [
      F.text('procedure', 'Procedure', required: true, suggestions: {...past, ...procedures}.toList()),
      F.choice('role', 'My role', {for (final r in LogRole.values) r.name: r.label}),
      const F.day('date', 'Date'),
      const F.text('specialty', 'Specialty or place'),
      const F.text('supervisor', 'Supervisor'),
      const F.text('reference', 'Case reference (no names)', hint: 'F 54, elective', caps: false),
      const F.text('notes', 'Notes, complications, learning', lines: 3),
    ],
  );
}

class LogbookPage extends StatelessWidget {
  const LogbookPage({super.key});

  static List<LogEntry> _load(Db db) => [for (final r in db.all('SELECT * FROM logbook ORDER BY date DESC')) LogEntry(r)];

  static List<({String name, Map<LogRole, int> n, int total})> tally(List<LogEntry> l) {
    final by = <String, Map<LogRole, int>>{};
    final names = <String, String>{};
    for (final e in l) {
      final k = e.procedure.trim().toLowerCase();
      names[k] ??= e.procedure.trim();
      final m = by[k] ??= {};
      m[e.role] = (m[e.role] ?? 0) + 1;
    }
    return [for (final e in by.entries) (name: names[e.key]!, n: e.value, total: e.value.values.fold(0, (a, b) => a + b))]
      ..sort((a, b) => b.total.compareTo(a.total));
  }

  Future<void> _export(BuildContext context, bool pdf) async {
    final s = context.session;
    final l = _load(s.db);
    if (l.isEmpty) return toast(context, 'The logbook is empty.');
    if (!pdf) {
      return shareBytes(
        csvBytes([
          ['Date', 'Procedure', 'Role', 'Specialty', 'Supervisor', 'Reference', 'Notes'],
          for (final e in l) [e.date.toIso8601String().substring(0, 10), e.procedure, e.role.label, e.specialty, e.supervisor, e.reference, e.notes],
        ]),
        'logbook.csv',
        'text/csv',
      );
    }
    final d = PdfDoc(title: 'Procedure logbook', subtitle: '${l.length} procedures')
      ..heading('Totals')
      ..table(['Procedure', for (final r in LogRole.values) r.label, 'Total'],
          [for (final t in tally(l)) [t.name, for (final r in LogRole.values) '${t.n[r] ?? ''}', '${t.total}']],
          widths: const {0: FlexCol(2.4)})
      ..heading('Entries')
      ..table(
        const ['Date', 'Procedure', 'Role', 'Supervisor', 'Reference', 'Notes'],
        [for (final e in l) [fmtDate(e.date), e.procedure, e.role.label, e.supervisor ?? '', e.reference ?? '', e.notes ?? '']],
        widths: const {0: FixedCol(62), 1: FlexCol(1.6), 2: FixedCol(66), 3: FlexCol(1), 4: FlexCol(1), 5: FlexCol(1.8)},
      );
    await shareBytes(await d.build(s.settings), 'logbook.pdf', 'application/pdf');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Procedure logbook'), actions: [
          PopupMenuButton<bool>(
            tooltip: 'Export',
            icon: const Icon(Icons.ios_share),
            onSelected: (v) => _export(context, v),
            itemBuilder: (_) => const [PopupMenuItem(value: true, child: Text('Export PDF')), PopupMenuItem(value: false, child: Text('Export spreadsheet (CSV)'))],
          ),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: () => editLog(context), icon: const Icon(Icons.add), label: const Text('Procedure')),
        body: Live(
          db: context.db,
          tables: const {'logbook'},
          query: _load,
          builder: (context, l) {
            if (l.isEmpty) {
              return PageList(children: [
                EmptyState(
                  icon: Icons.fact_check_outlined,
                  title: 'No procedures yet',
                  body: 'Log what you did and in what role. Totals build up here, ready to export for your training portfolio.',
                  action: 'Log the first one',
                  onAction: () => editLog(context),
                ),
              ]);
            }
            return PageList(bottom: 100, children: [
              const SectionTitle('Totals', top: 6),
              RowGroup(children: [
                for (final t in tally(l))
                  RowItem(
                    title: t.name,
                    subtitle: [for (final r in LogRole.values) if (t.n[r] != null) '${t.n[r]} ${r.label.toLowerCase()}'].join(', '),
                    trailing: Text('${t.total}', style: context.t.mono(19, weight: 700)),
                  ),
              ]),
              const SectionTitle('Entries'),
              RowGroup(children: [
                for (final e in l)
                  RowItem(
                    title: e.procedure,
                    subtitle: [e.role.label, fmtShortDate(e.date), ?e.reference].join(' · '),
                    onTap: () => editLog(context, e: e),
                  ),
              ]),
            ]);
          },
        ),
      );
}
