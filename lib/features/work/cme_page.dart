import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/csv.dart';
import '../../core/forms.dart';
import '../../core/pdf.dart';
import '../../core/session.dart';
import '../../core/share.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../media/image_tools.dart';
import '../media/viewer.dart';

Future<String?> editCme(BuildContext context, {Cme? c, String? title, CmeKind kind = CmeKind.course, String? notes}) => editRecord(
      context,
      table: 'cme',
      title: c == null ? 'Log CME' : 'CME entry',
      deleteNoun: 'entry',
      initial: c?.r ?? {'title': title, 'kind': kind.name, 'date': DateTime.now().millisecondsSinceEpoch, 'credits': 1, 'notes': notes},
      fields: [
        const F.text('title', 'What was it', required: true),
        F.choice('kind', 'Type', {for (final k in CmeKind.values) k.name: k.label}),
        const F.number('credits', 'Credits or hours', required: true),
        const F.day('date', 'Date'),
        const F.text('provider', 'Provider or accreditor'),
        const F.text('notes', 'What I learned and will change', lines: 3),
      ],
    );

class CmePage extends StatefulWidget {
  const CmePage({super.key});
  @override
  State<CmePage> createState() => _CmePageState();
}

class _CmePageState extends State<CmePage> {
  int _year = DateTime.now().year;

  List<Cme> _load(Db db) => [
        for (final r in db.all('SELECT * FROM cme WHERE date >= ? AND date < ? ORDER BY date DESC', [DateTime(_year), DateTime(_year + 1)])) Cme(r)
      ];

  Future<void> _export(bool pdf) async {
    final s = context.session;
    final l = _load(s.db);
    if (l.isEmpty) return toast(context, 'Nothing logged in $_year.');
    final total = l.fold(0.0, (a, c) => a + c.credits);
    if (pdf) {
      final d = PdfDoc(title: 'CME record $_year', subtitle: '${fmtNum(total)} credits')
        ..table(
          const ['Date', 'Activity', 'Type', 'Credits', 'Reflection'],
          [for (final c in l) [fmtDate(c.date), [c.title, ?c.provider].join('\n'), c.kind.label, fmtNum(c.credits), c.notes ?? '']],
          widths: const {0: FixedCol(62), 1: FlexCol(2), 2: FixedCol(78), 3: FixedCol(42), 4: FlexCol(2)},
        );
      await shareBytes(await d.build(s.settings), 'cme_$_year.pdf', 'application/pdf');
    } else {
      await shareBytes(
        csvBytes([
          ['Date', 'Activity', 'Provider', 'Type', 'Credits', 'Reflection'],
          for (final c in l) [c.date.toIso8601String().substring(0, 10), c.title, c.provider, c.kind.label, c.credits, c.notes],
        ]),
        'cme_$_year.csv',
        'text/csv',
      );
    }
  }

  Future<void> _certificate(Cme c) async {
    final s = context.session;
    final had = c.r['media_id'] as String?;
    if (had != null && s.db.byId('media', had) != null) {
      await push(context, ViewerPage(ids: [had], index: 0));
      return;
    }
    final f = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (f == null) return;
    final r = await addImage(s, await f.readAsBytes(), category: Category.document);
    s.db.put('media', {'id': r.id, 'title': 'Certificate: ${c.title}'});
    s.db.put('cme', {'id': c.id, 'media_id': r.id});
    try {
      await File(f.path).delete(); // the picker's cached copy
    } on FileSystemException {
      // Already cleared.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('CME'), actions: [
          PopupMenuButton<bool>(
            tooltip: 'Export',
            icon: const Icon(Icons.ios_share),
            onSelected: _export,
            itemBuilder: (_) => const [PopupMenuItem(value: true, child: Text('Export PDF')), PopupMenuItem(value: false, child: Text('Export spreadsheet (CSV)'))],
          ),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: () => editCme(context), icon: const Icon(Icons.add), label: const Text('Log CME')),
        body: Live(
          db: context.db,
          tables: const {'cme', 'kv'},
          query: _load,
          builder: (context, l) {
            final target = context.session.settings.cmeTarget;
            final total = l.fold(0.0, (a, c) => a + c.credits);
            final by = {for (final k in CmeKind.values) k: l.where((c) => c.kind == k).fold(0.0, (a, c) => a + c.credits)};
            return PageList(bottom: 100, children: [
              Row(children: [
                IconButton(tooltip: 'Previous year', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _year--)),
                Expanded(child: Center(child: Text('$_year', style: context.t.title))),
                IconButton(
                    tooltip: 'Next year', icon: const Icon(Icons.chevron_right), onPressed: _year >= DateTime.now().year ? null : () => setState(() => _year++)),
              ]),
              const SizedBox(height: 6),
              CmeMeter(total: total, target: target),
              if (l.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(spacing: 18, runSpacing: 8, children: [
                  for (final e in by.entries)
                    if (e.value > 0)
                      Text.rich(TextSpan(children: [
                        TextSpan(text: '${fmtNum(e.value)} ', style: context.t.mono(15, weight: 700)),
                        TextSpan(text: e.key.label, style: context.t.small),
                      ])),
                ]),
                const SectionTitle('Entries', top: 20),
                RowGroup(children: [
                  for (final c in l)
                    RowItem(
                      title: c.title,
                      subtitle: [c.kind.label, fmtShortDate(c.date), ?c.provider].join(' · '),
                      onTap: () => editCme(context, c: c),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: c.r['media_id'] == null ? 'Attach certificate' : 'View certificate',
                          icon: Icon(c.r['media_id'] == null ? Icons.attach_file : Icons.workspace_premium_outlined,
                              color: c.r['media_id'] == null ? context.dc.ink2 : context.dc.primary),
                          onPressed: () => _certificate(c),
                        ),
                        Text(fmtNum(c.credits), style: context.t.mono(16, weight: 650)),
                      ]),
                    ),
                ]),
              ] else
                const EmptyState(icon: Icons.school_outlined, title: 'Nothing logged this year', body: 'Log conferences, courses, teaching and reading, attach the certificate, and export the year for your appraisal.'),
            ]);
          },
        ),
      );
}

class CmeMeter extends StatelessWidget {
  const CmeMeter({super.key, required this.total, required this.target});
  final double total, target;

  @override
  Widget build(BuildContext context) {
    final left = target - total;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(fmtNum(total, 1), style: context.t.mono(30, weight: 700)),
          const SizedBox(width: 8),
          Expanded(child: Text('of ${fmtNum(target, 1)} credits', style: context.t.small)),
          Text(left <= 0 ? 'Target met' : '${fmtNum(left, 1)} to go', style: context.t.smallStrong),
        ]),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            minHeight: 8,
            value: target <= 0 ? 1 : (total / target).clamp(0, 1).toDouble(),
            color: context.dc.primary,
            backgroundColor: context.dc.tint,
          ),
        ),
      ]),
    );
  }
}
