import 'package:material_ui/material_ui.dart';

import '../../core/pdf.dart';
import '../../core/session.dart';
import '../../core/share.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/labs.dart';
import '../../data/models.dart';
import '../history/history_model.dart';
import '../history/history_page.dart';
import '../media/camera_page.dart';
import '../media/image_tools.dart';
import '../media/media_grid.dart';
import '../media/vault_image.dart';
import '../media/viewer.dart';
import '../notes/note_editor.dart';
import '../voice/record_page.dart';
import '../voice/recording_page.dart';
import '../work/tiles.dart';
import '../ward/job_sheet.dart';
import '../ward/ward_tab.dart' show addResults;
import 'labs_view.dart';
import 'patient_forms.dart';

class PatientPage extends StatelessWidget {
  const PatientPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'patients'},
        query: (db) => db.byId('patients', id),
        builder: (context, row) {
          if (row == null) return const Scaffold();
          final p = Patient(row);
          return DefaultTabController(
            length: 4,
            child: Scaffold(
              appBar: AppBar(
                actions: [
                  IconButton(tooltip: 'Edit patient', icon: const Icon(Icons.edit_outlined), onPressed: () => editPatient(context, p: p)),
                  PopupMenuButton<String>(
                    onSelected: (v) => _menu(context, v, p),
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'pdf', child: Text('Export summary as PDF')),
                      PopupMenuItem(
                        value: 'status',
                        child: Text(p.status == PatientStatus.discharged ? 'Move back to the list' : 'Mark as discharged'),
                      ),
                      const PopupMenuItem(value: 'delete', child: Text('Delete patient')),
                    ],
                  ),
                ],
              ),
              body: NestedScrollView(
                headerSliverBuilder: (context, _) => [
                  SliverToBoxAdapter(child: _Header(p)),
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _PinnedTabs(
                      color: context.dc.bg,
                      child: const TabBar(
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        tabs: [Tab(text: 'Timeline'), Tab(text: 'Images'), Tab(text: 'Results'), Tab(text: 'Summary')],
                      ),
                    ),
                  ),
                ],
                body: TabBarView(children: [_Timeline(p), _Images(p), LabsView(patient: p), _Summary(p)]),
              ),
            ),
          );
        },
      );

  Future<void> _menu(BuildContext context, String v, Patient p) async {
    final s = context.session;
    switch (v) {
      case 'pdf':
        await exportPatient(context, p);
      case 'status':
        s.db.put('patients', {'id': p.id, 'status': p.status == PatientStatus.discharged ? 'inpatient' : 'discharged'});
      case 'delete':
        final n = s.db.count('SELECT count(*) FROM media WHERE patient_id = ?', [p.id]);
        final choice = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Delete ${p.name}?'),
            content: Text('You can keep their ${n == 1 ? '1 image' : '$n images'}, notes and recordings in the vault without a name attached, or delete everything.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(context, 'keep'), child: const Text('Keep records')),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: context.dc.danger),
                onPressed: () => Navigator.pop(context, 'all'),
                child: const Text('Delete everything'),
              ),
            ],
          ),
        );
        if (choice == null || !context.mounted) return;
        Navigator.pop(context);
        await deletePatient(s, p.id, everything: choice == 'all');
    }
  }
}

Future<void> deletePatient(Session s, String id, {required bool everything}) async {
  final db = s.db;
  const linked = ['notes', 'histories', 'events', 'tasks', 'consults'];
  if (everything) {
    for (final m in db.all('SELECT id FROM media WHERE patient_id = ?', [id])) {
      await deleteImage(s, m['id'] as String);
    }
    for (final r in db.all('SELECT id FROM recordings WHERE patient_id = ?', [id])) {
      await s.vault.delete(r['id'] as String);
    }
  }
  db.transaction(() {
    for (final t in [...linked, 'recordings', 'media']) {
      db.run(everything ? 'DELETE FROM $t WHERE patient_id = ?' : 'UPDATE $t SET patient_id = NULL WHERE patient_id = ?', [id], table: t);
    }
    // Results and handovers mean nothing without the patient, so neither is ever kept.
    db.run('DELETE FROM labs WHERE patient_id = ?', [id], table: 'labs');
    db.run('DELETE FROM handover_items WHERE patient_id = ?', [id], table: 'handover_items');
    db.run('DELETE FROM handovers WHERE id NOT IN (SELECT handover_id FROM handover_items)', const [], table: 'handovers');
    db.run('DELETE FROM kv WHERE id = ?', ['handover.$id'], table: 'kv');
    db.delete('patients', id);
  });
}

class _PinnedTabs extends SliverPersistentHeaderDelegate {
  _PinnedTabs({required this.child, required this.color});
  final TabBar child;
  final Color color;
  @override
  double get minExtent => child.preferredSize.height;
  @override
  double get maxExtent => child.preferredSize.height;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => ColoredBox(color: color, child: child);
  @override
  bool shouldRebuild(_PinnedTabs old) => old.color != color;
}

class _Header extends StatelessWidget {
  const _Header(this.p);
  final Patient p;

  @override
  Widget build(BuildContext context) {
    final facts = [p.ageSex, ?p.mrn, p.place].where((s) => s.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          PatientBadge(p, size: 56),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: context.t.title),
              if (facts.isNotEmpty) Text(facts, style: context.t.small),
            ]),
          ),
        ]),
        if (p.diagnosis != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(p.diagnosis!, style: context.t.body)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (p.status == PatientStatus.inpatient)
            PopupMenuButton<Severity>(
              tooltip: 'Change severity',
              onSelected: (s) => context.db.put('patients', {'id': p.id, 'severity': s.name}),
              itemBuilder: (_) => [for (final s in Severity.values) PopupMenuItem(value: s, child: Text(s.label))],
              child: Pill(p.severity.label, color: severityColor(context, p.severity), icon: Icons.circle),
            )
          else
            Pill(p.status.label),
          if (p.allergies != null) Pill('Allergies: ${p.allergies}', color: allergyFree(p.allergies!) ? context.dc.ink2 : context.dc.danger, icon: Icons.warning_amber_rounded),
        ]),
        const SizedBox(height: 14),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(children: [
            for (final (icon, label, act) in [
              (Icons.photo_camera_outlined, 'Photo', () => push(context, CameraPage(patientId: p.id))),
              (Icons.mic_none, 'Record', () => push(context, RecordPage(patientId: p.id))),
              (Icons.assignment_outlined, 'History', () => startHistory(context, patientId: p.id)),
              (Icons.edit_note, 'Note', () => openNote(context, patientId: p.id, kind: NoteKind.soap)),
              (Icons.bloodtype_outlined, 'Results', () => addResults(context, p)),
              (Icons.check_box_outlined, 'Job', () => addJob(context, patient: p)),
              (Icons.forum_outlined, 'Consult', () => editConsult(context, patientId: p.id)),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44), padding: const EdgeInsets.symmetric(horizontal: 13)),
                  onPressed: act,
                  icon: Icon(icon, size: 19),
                  label: Text(label),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

bool allergyFree(String s) => RegExp(r'^\s*(no\b|none|nil|nkda|nka)', caseSensitive: false).hasMatch(s);

/// Everything about this patient in time order, newest first.
class _Timeline extends StatelessWidget {
  const _Timeline(this.p);
  final Patient p;

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'media', 'recordings', 'notes', 'histories', 'labs', 'events', 'tasks', 'consults'},
        query: (db) {
          List<Rec> q(String t) => db.all('SELECT * FROM $t WHERE patient_id = ?', [p.id]);
          final items = <(DateTime, Widget Function(BuildContext))>[];
          final media = [for (final r in q('media')) Media(r)]..sort((a, b) => b.taken.compareTo(a.taken));
          // Photos from the same sitting are one entry.
          for (var i = 0; i < media.length;) {
            var j = i + 1;
            while (j < media.length && media[i].taken.difference(media[j].taken).inMinutes < 30) {
              j++;
            }
            final set = media.sublist(i, j);
            items.add((set.first.taken, (_) => _MediaEntry(set)));
            i = j;
          }
          for (final r in q('recordings')) {
            if (r['state'] != 'recording') items.add((Recording(r).started, (_) => RowGroup(children: [RecordingTile(Recording(r), showPatient: false)])));
          }
          for (final r in q('notes')) {
            items.add((Note(r).created, (_) => RowGroup(children: [NoteTile(Note(r), showPatient: false)])));
          }
          for (final r in q('histories')) {
            items.add((HistoryRow(r).created, (_) => RowGroup(children: [HistoryTile(HistoryRow(r))])));
          }
          for (final r in q('consults')) {
            items.add((Consult(r).created, (_) => RowGroup(children: [ConsultTile(Consult(r), showPatient: false)])));
          }
          for (final r in q('events')) {
            items.add((Event(r).starts, (_) => RowGroup(children: [EventTile(Event(r), showDay: true)])));
          }
          final labs = <DateTime, List<LabResult>>{};
          for (final r in q('labs')) {
            (labs[LabResult(r).taken] ??= []).add(LabResult(r));
          }
          for (final e in labs.entries) {
            items.add((e.key, (_) => _LabEntry(e.value, p)));
          }
          items.sort((a, b) => b.$1.compareTo(a.$1));
          final tasks = [for (final r in db.all('SELECT * FROM tasks WHERE patient_id = ? AND done IS NULL ORDER BY urgent DESC, due IS NULL, due', [p.id])) Task(r)];
          return (tasks: tasks, items: items);
        },
        builder: (context, v) {
          if (v.items.isEmpty && v.tasks.isEmpty) {
            return PageList(children: const [
              EmptyState(icon: Icons.timeline, title: 'Nothing here yet', body: 'Photos, recordings, notes and results you add for this patient line up here by date.'),
            ]);
          }
          DateTime? day;
          return PageList(top: 6, children: [
            if (v.tasks.isNotEmpty) ...[
              const SectionTitle('To do', top: 10),
              RowGroup(children: [for (final t in v.tasks) TaskTile(t, showPatient: false)]),
            ],
            for (final (at, build) in v.items) ...[
              if (day == null || dayOf(at) != day) SectionTitle(fmtDay(day = dayOf(at)), top: 18) else const SizedBox(height: 8),
              build(context),
            ],
          ]);
        },
      );
}

class _MediaEntry extends StatelessWidget {
  const _MediaEntry(this.set);
  final List<Media> set;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 128,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: set.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, i) => GestureDetector(
            onTap: () => push(context, ViewerPage(ids: [for (final m in set) m.id], index: i)),
            child: SizedBox(width: 128 * set[i].aspect.clamp(.75, 1.4), child: VaultThumb(set[i])),
          ),
        ),
      );
}

class _LabEntry extends StatelessWidget {
  const _LabEntry(this.labs, this.p);
  final List<LabResult> labs;
  final Patient p;

  @override
  Widget build(BuildContext context) {
    final si = context.session.settings.si;
    final order = {for (final (i, t) in labTests.indexed) t.key: i};
    final l = [...labs]..sort((a, b) => (order[a.test] ?? 99).compareTo(order[b.test] ?? 99));
    return Panel(
      onTap: () => DefaultTabController.of(context).animateTo(2),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Results, ${fmtTime(labs.first.taken)}', style: context.t.small),
        const SizedBox(height: 8),
        Wrap(spacing: 16, runSpacing: 8, children: [
          for (final r in l)
            if (labByKey[r.test] case final t?)
              Builder(builder: (context) {
                final f = t.flag(r.value, p.sex, si: context.session.settings.si);
                return Text.rich(TextSpan(children: [
                  TextSpan(text: '${t.name} ', style: context.t.small),
                  TextSpan(
                    text: '${t.show(r.value, si).toStringAsFixed(t.dpFor(si))}${f.abnormal ? ' ${f.mark}' : ''}',
                    style: context.t.mono(14.5, weight: f.abnormal ? 700 : 500, color: flagColor(context, f)),
                  ),
                ]));
              }),
        ]),
      ]),
    );
  }
}

class HistoryTile extends StatelessWidget {
  const HistoryTile(this.h, {super.key});
  final HistoryRow h;

  @override
  Widget build(BuildContext context) => RowItem(
        title: h.title ?? 'History',
        subtitle: '${templateById(h.template).name} history · ${fmtDayTime(h.updated)}',
        leading: const Icon(Icons.assignment_outlined),
        onTap: () => push(context, HistoryPage(id: h.id)),
        onLongPress: () async {
          final db = context.db;
          if (await confirm(context, title: 'Delete this history?', body: 'This can’t be undone.', action: 'Delete')) db.delete('histories', h.id);
        },
      );
}

class _Images extends StatelessWidget {
  const _Images(this.p);
  final Patient p;

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'media'},
        query: (db) => [for (final r in db.all('SELECT * FROM media WHERE patient_id = ? ORDER BY taken DESC', [p.id])) Media(r)],
        builder: (context, items) => items.isEmpty
            ? PageList(children: [
                EmptyState(
                  icon: Icons.photo_library_outlined,
                  title: 'No images yet',
                  body: 'X-rays, scans, slides and wound photos taken here stay out of your gallery.',
                  action: 'Open camera',
                  onAction: () => push(context, CameraPage(patientId: p.id)),
                ),
              ])
            : MediaGrid(items: items, groupBy: MediaGrouping.category),
      );
}

class _Summary extends StatelessWidget {
  const _Summary(this.p);
  final Patient p;

  @override
  Widget build(BuildContext context) => PageList(top: 12, children: [
        for (final (k, v) in [
          ('Main problem', p.diagnosis),
          ('Background', p.problems),
          ('Medicines', p.meds),
          ('Allergies', p.allergies),
          ('Plan', p.plan),
          ('Phone', p.phone),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              onTap: () => editPatient(context, p: p),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(k, style: context.t.small),
                    const SizedBox(height: 2),
                    Text(v ?? 'Not recorded', style: v == null ? context.t.body.copyWith(color: context.dc.ink2) : context.t.body),
                  ]),
                ),
              ]),
            ),
          ),
        const SizedBox(height: 6),
        FilledButton.icon(icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('Export summary as PDF'), onPressed: () => exportPatient(context, p)),
      ]);
}

Future<void> exportPatient(BuildContext context, Patient p) async {
  final s = context.session;
  final db = s.db;
  final pics = [for (final r in db.all('SELECT * FROM media WHERE patient_id = ? ORDER BY starred DESC, taken DESC LIMIT 12', [p.id])) Media(r)];
  var anon = false, withPics = pics.isNotEmpty, withNotes = true;
  final go = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, set) => Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 24 + MediaQuery.paddingOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Export summary', style: context.t.title),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Leave out name and record number', style: context.t.bodyStrong),
            subtitle: Text('Free text and pictures aren’t checked', style: context.t.small),
            value: anon,
            onChanged: (v) => set(() => anon = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Include notes and histories', style: context.t.bodyStrong),
            value: withNotes,
            onChanged: (v) => set(() => withNotes = v),
          ),
          if (pics.isNotEmpty)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(pics.length == 1 ? 'Include 1 picture' : 'Include ${pics.length} pictures', style: context.t.bodyStrong),
              value: withPics,
              onChanged: (v) => set(() => withPics = v),
            ),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Create PDF'))),
        ]),
      ),
    ),
  );
  if (go != true || !context.mounted) return;
  try {
    await shareBytes(await patientPdf(s, p, anon: anon, pictures: withPics ? pics : const [], notes: withNotes), 'summary.pdf', 'application/pdf');
  } catch (e) {
    if (context.mounted) toast(context, 'Couldn’t create the PDF. $e');
  }
}

Future<dynamic> patientPdf(Session s, Patient p, {bool anon = false, List<Media> pictures = const [], bool notes = true}) async {
  final db = s.db, si = s.settings.si;
  final d = PdfDoc(title: 'Patient summary', subtitle: fmtStamp(DateTime.now()))..patientBox(p, deidentified: anon);
  for (final (k, v) in [('Main problem', p.diagnosis), ('Background', p.problems), ('Medicines', p.meds), ('Plan', p.plan)]) {
    if (v != null) {
      d.heading(k);
      d.paragraph(v);
    }
  }
  final labs = [for (final r in db.all('SELECT * FROM labs WHERE patient_id = ? ORDER BY taken DESC', [p.id])) LabResult(r)];
  if (labs.isNotEmpty) {
    final times = {for (final l in labs) l.taken}.take(5).toList();
    d.heading('Results');
    d.table([
      'Test',
      'Unit',
      for (final t in times) fmtStamp(t),
    ], [
      for (final t in labTests)
        if (labs.any((l) => l.test == t.key && times.contains(l.taken)))
          [
            t.name,
            t.unitFor(si),
            for (final at in times)
              switch (labs.where((l) => l.test == t.key && l.taken == at).firstOrNull) {
                null => '',
                final l => '${t.show(l.value, si).toStringAsFixed(t.dpFor(si))} ${t.flag(l.value, p.sex, si: si).mark}'.trim(),
              }
          ]
    ]);
  }
  if (notes) {
    for (final r in db.all('SELECT * FROM histories WHERE patient_id = ? ORDER BY created DESC', [p.id])) {
      final h = HistoryRow(r), t = templateById(h.template);
      d.heading('${t.name} history, ${fmtStamp(h.created)}');
      for (final x in compose(t, Answers(h.data))) {
        d.line('${x.title}: ${x.lines.first}');
        x.lines.skip(1).forEach(d.paragraph);
      }
    }
    for (final r in db.all('SELECT * FROM notes WHERE patient_id = ? ORDER BY created DESC', [p.id])) {
      final n = Note(r);
      d.heading('${n.title ?? n.kind.label}, ${fmtStamp(n.created)}');
      d.paragraph(n.body);
    }
  }
  if (pictures.isNotEmpty) {
    d.heading('Pictures');
    final items = <({String caption, dynamic bytes})>[];
    for (final m in pictures) {
      final im = await decodeBounded(await s.vault.readAll(m.id), maxSide: 1100);
      items.add((bytes: await encodeJpeg(im, quality: 80), caption: '${m.label}, ${fmtStamp(m.taken)}'));
      im.dispose();
    }
    d.images([for (final i in items) (bytes: i.bytes, caption: i.caption)]);
  }
  return d.build(s.settings);
}
