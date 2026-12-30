import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import 'patient_forms.dart';
import 'patient_page.dart';

class PatientsTab extends StatefulWidget {
  const PatientsTab({super.key});
  @override
  State<PatientsTab> createState() => _PatientsTabState();
}

class _PatientsTabState extends State<PatientsTab> {
  PatientStatus _status = PatientStatus.inpatient;
  String _q = '';

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'patients', 'tasks'},
        query: (db) => (
          all: [
            for (final r in db.all("SELECT * FROM patients ORDER BY CASE severity WHEN 'unstable' THEN 0 WHEN 'watcher' THEN 1 ELSE 2 END, bed, name COLLATE NOCASE"))
              Patient(r)
          ],
          jobs: {
            for (final r in db.all('SELECT patient_id p, count(*) n FROM tasks WHERE done IS NULL AND patient_id IS NOT NULL GROUP BY patient_id'))
              r['p'] as String: r['n'] as int
          },
        ),
        builder: (context, v) {
          final q = _q.trim().toLowerCase();
          final hits = v.all
              .where((p) => q.isEmpty ? p.status == _status : '${p.name} ${p.mrn ?? ''} ${p.place} ${p.diagnosis ?? ''}'.toLowerCase().contains(q))
              .toList();
          final wards = <String, List<Patient>>{};
          for (final p in hits) {
            (wards[q.isEmpty && _status == PatientStatus.inpatient ? (p.ward ?? 'No ward set') : ''] ??= []).add(p);
          }
          final keys = wards.keys.toList()..sort((a, b) => a == 'No ward set' ? 1 : (b == 'No ward set' ? -1 : a.compareTo(b)));
          return PageList(top: 0, bottom: 30, children: [
            Row(children: [
              Expanded(child: Text('Patients', style: context.t.display)),
              IconButton.filledTonal(tooltip: 'Add a patient', icon: const Icon(Icons.person_add_alt), onPressed: () => editPatient(context)),
            ]),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(hintText: 'Name, record number, ward or diagnosis', prefixIcon: Icon(Icons.search)),
              onChanged: (x) => setState(() => _q = x),
            ),
            if (q.isEmpty) ...[
              const SizedBox(height: 10),
              Choice<PatientStatus>(
                scroll: true,
                options: {
                  for (final s in PatientStatus.values)
                    s: switch (v.all.where((p) => p.status == s).length) { 0 => s.label, final n => '${s.label} $n' }
                },
                value: _status,
                onChanged: (s) => setState(() => _status = s),
              ),
            ],
            if (hits.isEmpty)
              q.isNotEmpty
                  ? EmptyState(
                      icon: Icons.person_search_outlined,
                      title: 'No match for “${_q.trim()}”',
                      body: 'Check the spelling, or add them now.',
                      action: 'Add as a new patient',
                      onAction: () => editPatient(context, name: _q.trim()),
                    )
                  : EmptyState(
                      icon: Icons.people_outline,
                      title: 'No ${_status.label.toLowerCase()}s',
                      body: 'Photos, recordings, results and jobs all hang off a patient. Initials are fine if your hospital prefers that.',
                      action: 'Add a patient',
                      onAction: () => editPatient(context),
                    )
            else
              for (final k in keys) ...[
                if (k.isNotEmpty) SectionTitle(k, top: 18) else const SizedBox(height: 14),
                RowGroup(children: [
                  for (final p in wards[k]!)
                    RowItem(
                      title: p.name,
                      subtitle: [
                        [p.ageSex, if (p.bed != null) 'Bed ${p.bed}'].where((s) => s.isNotEmpty).join(' · '),
                        ?p.diagnosis,
                      ].where((s) => s.isNotEmpty).join('\n'),
                      leading: PatientBadge(p),
                      trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                        if (p.status == PatientStatus.inpatient && p.severity != Severity.stable)
                          Pill(p.severity.label, color: severityColor(context, p.severity)),
                        if (v.jobs[p.id] case final n?)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(n == 1 ? '1 job' : '$n jobs', style: context.t.small),
                          ),
                      ]),
                      onTap: () => push(context, PatientPage(id: p.id)),
                    ),
                ]),
              ],
          ]);
        },
      );
}
