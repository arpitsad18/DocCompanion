import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/pdf.dart';
import '../../core/session.dart';
import '../../core/share.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../patients/patient_forms.dart';
import '../patients/patient_page.dart';

/// Shift handover in I-PASS order: illness severity, patient summary, action
/// list, situation awareness. "Synthesis by receiver" is the conversation.
class HandoverPage extends StatefulWidget {
  const HandoverPage({super.key});
  @override
  State<HandoverPage> createState() => _HandoverPageState();
}

class _HandoverPageState extends State<HandoverPage> {
  final _skip = <String>{};
  String? _ward;

  static List<Patient> _load(Db db) => [
        for (final r in db.all("SELECT * FROM patients WHERE status = 'inpatient' "
            "ORDER BY CASE severity WHEN 'unstable' THEN 0 WHEN 'watcher' THEN 1 ELSE 2 END, ward, bed, name"))
          Patient(r)
      ];

  static List<Task> _jobs(Db db, String id) =>
      [for (final r in db.all('SELECT * FROM tasks WHERE patient_id = ? AND done IS NULL ORDER BY urgent DESC, due IS NULL, due', [id])) Task(r)];

  static String _job(Task t, {bool export = false}) => '${t.urgent ? '(urgent) ' : ''}${t.title}${t.due == null ? '' : ', ${export ? fmtStamp(t.due!) : midSentence(fmtDayTime(t.due!))}'}';

  Future<void> _export(List<Patient> l, {required bool pdf}) async {
    final s = context.session, db = s.db;
    if (l.isEmpty) return toast(context, 'Tick at least one patient first.');
    if (!pdf) {
      return shareText([
        'Handover, ${fmtStamp(DateTime.now())}${s.settings.name.isEmpty ? '' : ', ${s.settings.name}'}',
        for (final p in l)
          [
            '',
            '${p.severity.label.toUpperCase()}: ${[p.name, p.ageSex, p.place].where((x) => x.isNotEmpty).join(', ')}',
            if (p.diagnosis != null || p.plan != null) 'Summary: ${[?p.diagnosis, ?p.plan].join('. ')}',
            if (p.allergies != null) 'Allergies: ${p.allergies}',
            for (final t in _jobs(db, p.id)) '[ ] ${_job(t, export: true)}',
            if (db.kv('handover.${p.id}') case final w?) 'Watch for: $w',
          ].join('\n'),
      ].join('\n'));
    }
    final d = PdfDoc(title: 'Handover', subtitle: fmtStamp(DateTime.now()), landscape: true)
      ..table(
        const ['Severity', 'Patient', 'Summary', 'To do', 'Watch for'],
        [
          for (final p in l)
            [
              p.severity.label,
              [p.name, p.ageSex, ?p.mrn, p.place].where((x) => x.isNotEmpty).join('\n'),
              [?p.diagnosis, ?p.plan, if (p.allergies != null) 'Allergies: ${p.allergies}'].join('\n'),
              _jobs(db, p.id).map((t) => '[ ] ${_job(t, export: true)}').join('\n'),
              db.kv('handover.${p.id}') ?? '',
            ]
        ],
        widths: const {0: FixedCol(58), 1: FlexCol(1.5), 2: FlexCol(2.4), 3: FlexCol(2.4), 4: FlexCol(2)},
      );
    await shareBytes(await d.build(s.settings), 'handover.pdf', 'application/pdf');
  }

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'patients', 'tasks'},
        query: _load,
        builder: (context, all) {
          final wards = {for (final p in all) ?p.ward}.toList()..sort();
          final shown = _ward == null ? all : all.where((p) => p.ward == _ward).toList();
          final picked = shown.where((p) => !_skip.contains(p.id)).toList();
          return Scaffold(
            appBar: AppBar(title: const Text('Handover'), actions: [
              IconButton(tooltip: 'Share as text', icon: const Icon(Icons.ios_share), onPressed: () => _export(picked, pdf: false)),
              IconButton(tooltip: 'Export PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => _export(picked, pdf: true)),
            ]),
            body: PageList(children: [
              if (all.isEmpty)
                EmptyState(
                  icon: Icons.sync_alt,
                  title: 'No inpatients to hand over',
                  body: 'Your inpatients appear here sickest first, with their open jobs and what to watch for.',
                  action: 'Add a patient',
                  onAction: () => editPatient(context),
                ),
              if (wards.length > 1) ...[
                Choice<String?>(scroll: true, options: {null: 'All wards', for (final w in wards) w: w}, value: _ward, onChanged: (v) => setState(() => _ward = v)),
                const SizedBox(height: 10),
              ],
              for (final p in shown)
                Padding(
                  key: ValueKey(p.id),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _Card(
                    p: p,
                    jobs: [for (final t in _jobs(context.db, p.id)) _job(t)],
                    on: !_skip.contains(p.id),
                    onToggle: () => setState(() => _skip.contains(p.id) ? _skip.remove(p.id) : _skip.add(p.id)),
                  ),
                ),
            ]),
          );
        },
      );
}

class _Card extends StatefulWidget {
  const _Card({required this.p, required this.jobs, required this.on, required this.onToggle});
  final Patient p;
  final List<String> jobs;
  final bool on;
  final VoidCallback onToggle;
  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  late final _c = TextEditingController(text: context.db.kv('handover.${widget.p.id}') ?? '');
  late final Db _db = context.db;
  Timer? _t;

  void _save() => _db.setKv('handover.${widget.p.id}', _c.text.trim().isEmpty ? null : _c.text.trim());

  @override
  void dispose() {
    if (_t?.isActive ?? false) {
      _t!.cancel();
      _save();
    }
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    return Opacity(
      opacity: widget.on ? 1 : .55,
      child: Panel(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: InkWell(
                onTap: () => push(context, PatientPage(id: p.id)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name, style: context.t.bodyStrong),
                  Text([p.ageSex, p.place].where((s) => s.isNotEmpty).join(' · '), style: context.t.small),
                ]),
              ),
            ),
            Pill(p.severity.label, color: severityColor(context, p.severity), icon: Icons.circle),
            Semantics(label: 'Include ${p.name}', child: Checkbox(value: widget.on, onChanged: (_) => widget.onToggle())),
          ]),
          if (p.diagnosis != null || p.plan != null)
            Padding(padding: const EdgeInsets.only(right: 8, bottom: 8), child: Text([?p.diagnosis, ?p.plan].join('\n'), style: context.t.body)),
          for (final j in widget.jobs)
            Padding(
              padding: const EdgeInsets.only(bottom: 3, right: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.only(top: 3, right: 8), child: Icon(Icons.check_box_outline_blank, size: 16, color: context.dc.ink2)),
                Expanded(child: Text(j, style: context.t.body)),
              ]),
            ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextField(
              controller: _c,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Watch for', hintText: 'If the potassium is above 6, then …'),
              onChanged: (_) {
                _t?.cancel();
                _t = Timer(const Duration(milliseconds: 600), _save);
              },
            ),
          ),
        ]),
      ),
    );
  }
}
