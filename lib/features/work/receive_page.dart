import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../ward/draft.dart';
import '../ward/ward_model.dart';
import 'handover_page.dart';

/// The receiver was given this job earlier and hasn't said they have it.
bool _waiting(Handover h, Task t) => t.ack == null && t.owner?.trim().toLowerCase() == h.receiver?.trim().toLowerCase() && t.owner != null;

/// Takes one patient. Their open jobs that were the giver's, or nobody's,
/// become the receiver's, acknowledged. So are any the receiver already had
/// waiting. Someone else's jobs stay theirs.
/// All of it happens, or none of it.
void acceptItem(Db db, Handover h, Item i, {String? readback, required DateTime now, required bool Function(String?) isGiver}) {
  db.transaction(() {
    if (i.accepted != null) return;
    db.put('handover_items', {'id': i.id, 'accepted': now, 'readback': readback});
    for (final r in db.all('SELECT * FROM tasks WHERE patient_id = ? AND done IS NULL', [i.patientId])) {
      final t = Task(r);
      if (t.owner == null || isGiver(t.owner) || _waiting(h, t)) db.put('tasks', {'id': t.id, 'owner': h.receiver, 'ack': now});
    }
    final left = db.count('SELECT count(*) FROM handover_items WHERE handover_id = ? AND accepted IS NULL', [h.id]);
    if (left == 0) db.put('handovers', {'id': h.id, 'status': 'accepted', 'accepted': now});
  });
}

/// For the person taking over: read each patient, say it back, take it.
class ReceivePage extends StatelessWidget {
  const ReceivePage({super.key, required this.id});
  final String id;

  Future<void> _takeBack(BuildContext context) async {
    if (!await confirm(context, title: 'Go back to editing?', body: 'Nobody has accepted a patient yet. The draft opens again as you left it.', action: 'Go back', danger: false)) return;
    if (!context.mounted) return;
    context.db.put('handovers', {'id': id, 'status': 'draft', 'given': null});
    await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => HandoverPage(id: id)));
  }

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'handovers', 'handover_items', 'patients', 'tasks'},
        query: (db) => (h: db.byId('handovers', id), items: handoverItems(db, id), now: DateTime.now()),
        builder: (context, v) {
          if (v.h == null) return const Scaffold();
          final h = Handover(v.h!), db = context.db;
          final rows = [for (final i in v.items) if (db.byId('patients', i.patientId) case final r?) (i, Patient(r))]
            ..sort((a, b) => a.$2.severity != b.$2.severity ? b.$2.severity.index - a.$2.severity.index : a.$2.place.compareTo(b.$2.place));
          final taken = rows.where((x) => x.$1.accepted != null).length;
          return Scaffold(
            appBar: AppBar(title: Text(h.status == HandoverStatus.accepted ? 'Handed over' : 'For ${h.receiver}'), actions: [
              if (h.status == HandoverStatus.given && taken == 0) TextButton(onPressed: () => _takeBack(context), child: const Text('Edit')),
              IconButton(tooltip: 'Past handovers', icon: const Icon(Icons.history), onPressed: () => push(context, const HandoverHistory())),
            ]),
            body: PageList(children: [
              Panel(
                color: h.status == HandoverStatus.accepted ? context.dc.tint : context.dc.hero,
                child: Text(
                  h.status == HandoverStatus.accepted
                      ? 'Accepted by ${h.receiver} ${midSentence(fmtDayTime(h.accepted!))}.'
                      : 'Pass this phone to ${h.receiver}. Read each patient, say it back, then take them. $taken of ${rows.length} taken.',
                  style: context.t.body.copyWith(color: h.status == HandoverStatus.accepted ? null : context.dc.onHero),
                ),
              ),
              const SizedBox(height: 12),
              for (final (i, p) in rows) Padding(key: ValueKey(i.id), padding: const EdgeInsets.only(bottom: 12), child: _Take(h: h, i: i, p: p)),
              if (h.status == HandoverStatus.accepted) FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
            ]),
          );
        },
      );
}

class _Take extends StatefulWidget {
  const _Take({required this.h, required this.i, required this.p});
  final Handover h;
  final Item i;
  final Patient p;
  @override
  State<_Take> createState() => _TakeState();
}

class _TakeState extends State<_Take> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.i, p = widget.p, h = widget.h, dc = context.dc, s = context.session;
    final now = DateTime.now();
    final jobs = [for (final r in s.db.all('SELECT * FROM tasks WHERE patient_id = ? AND done IS NULL', [i.patientId])) Task(r)].where((t) => jobState(t, now).open);
    final mine = jobs.where((t) => t.owner == null || t.owner == h.giver || (s.settings.isMe(h.giver) && s.settings.isMe(t.owner)) || _waiting(h, t)).length;
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
          Text(p.name, style: context.t.heading),
          if (i.accepted != null) Pill('Taken ${clock(i.accepted!, now)}', color: dc.ok, icon: Icons.check),
        ]),
        Text([p.ageSex, ?p.mrn, p.place].where((x) => x.isNotEmpty).join(' · '), style: context.t.small),
        for (final x in Sect.values)
          if (i.lines.any((l) => l.section == x)) ...[
            const SizedBox(height: 10),
            Semantics(header: true, child: Text(x.label, style: context.t.smallStrong.copyWith(color: dc.primary))),
            for (final l in i.lines.where((l) => l.section == x))
              Padding(
                padding: const EdgeInsets.only(top: 3),
                // Each line on its own, so a screen reader reads them one at a time.
                child: Semantics(container: true, child: Text.rich(TextSpan(children: [
                  TextSpan(text: l.text),
                  if (l.mark != null) TextSpan(text: '  ${l.mark}', style: context.t.smallStrong.copyWith(color: dc.warn)),
                  // Whoever takes over should know which words came from the chart and which from memory.
                  if (l.own || l.edited || l.id == 'field:watch') TextSpan(text: l.edited ? '  Changed by hand' : '  Typed by hand', style: context.t.small),
                ]), style: context.t.body)),
              ),
          ],
        if (i.open.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: dc.warn.withValues(alpha: context.isDark ? .18 : .09), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Confirmed with these unresolved', style: context.t.smallStrong.copyWith(color: dc.warn)),
              for (final o in i.open) Text(o, style: context.t.body),
            ]),
          ),
        ],
        const SizedBox(height: 14),
        if (i.accepted != null) ...[
          if (i.readback != null) Text('Said back: ${i.readback}', style: context.t.body),
        ] else ...[
          Semantics(
            container: true,
            child: TextField(
              controller: _c,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Say it back (optional)', hintText: 'The main point, in your own words'),
            ),
          ),

          const SizedBox(height: 10),
          FilledButton(
            onPressed: () {
              HapticFeedback.lightImpact();
              acceptItem(s.db, h, i, readback: _c.text.trim(), now: DateTime.now(), isGiver: (o) => o == h.giver || (s.settings.isMe(h.giver) && s.settings.isMe(o)));
            },
            child: Text(mine == 0 ? 'I have ${p.name}' : 'I have ${p.name} and ${mine == 1 ? '1 job' : '$mine jobs'}', textAlign: TextAlign.center),
          ),
        ],
      ]),
    );
  }
}
