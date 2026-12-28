import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../patients/patient_forms.dart';
import '../ward/quick_job.dart';
import 'tiles.dart';

class TasksPage extends StatelessWidget {
  const TasksPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Jobs'), actions: [
          IconButton(tooltip: 'New job with details', icon: const Icon(Icons.add), onPressed: () => editTask(context)),
        ]),
        body: Column(children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 6), child: _QuickAdd()),
          Expanded(
            child: Live(
              db: context.db,
              tables: const {'tasks', 'patients'},
              query: (db) => (
                open: [for (final r in db.all('SELECT * FROM tasks WHERE done IS NULL ORDER BY urgent DESC, due IS NULL, due, created')) Task(r)],
                done: [
                  for (final r in db.all('SELECT * FROM tasks WHERE done > ? ORDER BY done DESC LIMIT 50', [DateTime.now().subtract(const Duration(days: 2))]))
                    Task(r)
                ],
              ),
              builder: (context, v) {
                final now = DateTime.now(), tomorrow = dayOf(now.add(const Duration(days: 1)));
                final groups = {
                  'Overdue': v.open.where((t) => t.due != null && t.due!.isBefore(now)),
                  'Today': v.open.where((t) => t.due != null && !t.due!.isBefore(now) && t.due!.isBefore(tomorrow)),
                  'Any time': v.open.where((t) => t.due == null),
                  'Later': v.open.where((t) => t.due != null && !t.due!.isBefore(tomorrow)),
                };
                if (v.open.isEmpty && v.done.isEmpty) {
                  return PageList(children: const [
                    EmptyState(icon: Icons.checklist, title: 'No jobs', body: 'Type a job above and press enter. Add a patient, time or urgency by tapping it afterwards.'),
                  ]);
                }
                return PageList(children: [
                  for (final g in groups.entries)
                    if (g.value.isNotEmpty) ...[SectionTitle(g.key, top: 16), RowGroup(children: [for (final t in g.value) TaskTile(t)])],
                  if (v.open.isEmpty) const EmptyState(icon: Icons.check_circle_outline, title: 'All done', body: 'Nothing left on the list.'),
                  if (v.done.isNotEmpty) ...[
                    const SectionTitle('Done in the last 2 days'),
                    RowGroup(children: [for (final t in v.done) TaskTile(t)]),
                  ],
                ]);
              },
            ),
          ),
        ]),
      );
}

class _QuickAdd extends StatefulWidget {
  const _QuickAdd();
  @override
  State<_QuickAdd> createState() => _QuickAddState();
}

class _QuickAddState extends State<_QuickAdd> {
  final _c = TextEditingController();
  final _f = FocusNode();

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  void _add() {
    final t = _c.text.trim();
    if (t.isEmpty) return;
    HapticFeedback.lightImpact();
    final db = context.db, now = DateTime.now();
    final q = parseJob(t, now: now, patients: [for (final r in db.all("SELECT * FROM patients WHERE status = 'inpatient'")) Patient(r)]);
    if (q.bed != null) return toast(context, 'No single patient in bed ${q.bed}. Leave the bed out, then choose the patient.');
    if (q.title.isEmpty) return;
    db.put('tasks', jobRow(q, me: context.session.settings.me, now: now));
    _c.clear();
    _f.requestFocus();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        focusNode: _f,
        textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (_) => _add(),
        decoration: InputDecoration(
          hintText: 'Add a job',
          prefixIcon: const Icon(Icons.add_task),
          suffixIcon: IconButton(tooltip: 'Add', icon: const Icon(Icons.keyboard_return), onPressed: _add),
        ),
      );
}

class ConsultsPage extends StatelessWidget {
  const ConsultsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Consults')),
        floatingActionButton:
            FloatingActionButton.extended(onPressed: () => editConsult(context), icon: const Icon(Icons.add), label: const Text('Consult')),
        body: Live(
          db: context.db,
          tables: const {'consults', 'patients'},
          query: (db) => [
            for (final r in db.all("SELECT * FROM consults ORDER BY status = 'done', "
                "CASE urgency WHEN 'emergency' THEN 0 WHEN 'urgent' THEN 1 ELSE 2 END, created DESC"))
              Consult(r)
          ],
          builder: (context, all) => PageList(bottom: 100, children: [
            if (all.isEmpty)
              const EmptyState(icon: Icons.forum_outlined, title: 'No consults', body: 'Track who you’ve asked, what you asked and what they said. Hold a consult to copy it as SBAR.')
            else ...[
              Text('Hold a consult to copy it as SBAR.', style: context.t.small),
              for (final (label, l) in [
                ('Waiting', all.where((c) => c.open).toList()),
                ('Answered', all.where((c) => !c.open).toList()),
              ])
                if (l.isNotEmpty) ...[SectionTitle(label, top: 14), RowGroup(children: [for (final c in l) ConsultTile(c)])],
            ],
          ]),
        ),
      );
}
