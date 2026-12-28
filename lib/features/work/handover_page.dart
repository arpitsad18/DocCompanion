import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/crypto.dart';
import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../patients/patient_forms.dart';
import '../patients/patient_page.dart';
import '../ward/checker.dart';
import '../ward/draft.dart';
import '../ward/job_sheet.dart' show knownPeople;
import '../ward/quick_job.dart';
import '../ward/ward_model.dart';
import '../ward/ward_tab.dart' show planSheet;
import 'receive_page.dart';

/// One patient's part of a handover, as saved.
class Item {
  Item(this.id, this.patientId, {this.lines = const [], Set<String>? removed, Set<String>? dismissed, this.open = const [], this.confirmed, this.accepted, this.readback})
      : removed = removed ?? {},
        dismissed = dismissed ?? {};
  final String id, patientId;
  List<Line> lines;

  /// Chart lines taken out on purpose, and findings called not relevant.
  final Set<String> removed, dismissed;

  /// What was still unresolved when it was confirmed.
  List<String> open;
  DateTime? confirmed, accepted;
  String? readback;

  factory Item.of(Rec r) {
    final j = jsonDecode(r['data'] as String) as Map<String, dynamic>;
    DateTime? at(String k) => r[k] == null ? null : DateTime.fromMillisecondsSinceEpoch(r[k] as int);
    return Item(
      r['id'] as String,
      r['patient_id'] as String,
      lines: [for (final l in j['lines'] as List) Line.fromJson(l as Map<String, dynamic>)],
      removed: (j['removed'] as List).cast<String>().toSet(),
      dismissed: (j['dismissed'] as List).cast<String>().toSet(),
      open: ((j['open'] as List?) ?? const []).cast<String>(),
      confirmed: at('confirmed'),
      accepted: at('accepted'),
      readback: r['readback'] as String?,
    );
  }

  Rec row(String handover) => {
        'id': id,
        'handover_id': handover,
        'patient_id': patientId,
        'data': jsonEncode({'lines': [for (final l in lines) l.toJson()], 'removed': [...removed], 'dismissed': [...dismissed], 'open': open}),
        'confirmed': confirmed,
        'accepted': accepted,
        'readback': readback,
      };
}

List<Item> handoverItems(Db db, String id) => [for (final r in db.all('SELECT * FROM handover_items WHERE handover_id = ? ORDER BY created', [id])) Item.of(r)];

/// Drafts a handover for everyone on the list, or picks up the one in hand.
/// Saved from the first moment, so a call or a locked phone loses nothing.
String startHandover(Session s, {String? ward, DateTime? at}) {
  final db = s.db, now = at ?? DateTime.now();
  final old = db.one("SELECT id FROM handovers WHERE status = 'draft' ORDER BY created DESC");
  if (old != null) return old['id'] as String;
  return db.transaction(() {
    final id = db.put('handovers', {'giver': s.settings.me, 'status': 'draft'});
    for (final w in loadWard(db, now, si: s.settings.si)) {
      if (ward != null && w.p.ward != ward) continue;
      db.put('handover_items', Item(newId(), w.p.id, lines: draftLines(w, now: now, limit: s.settings.stale, si: s.settings.si)).row(id));
    }
    return id;
  });
}

Future<void> openHandover(BuildContext context, {String? ward}) async {
  final s = context.session;
  final given = s.db.one("SELECT id FROM handovers WHERE status = 'given' ORDER BY given DESC");
  if (given != null) return push(context, ReceivePage(id: given['id'] as String));
  await push(context, HandoverPage(id: startHandover(s, ward: ward)));
}

/// Draft, check, confirm, give. Opening it without an id drafts or resumes.
class HandoverPage extends StatefulWidget {
  const HandoverPage({super.key, this.id});
  final String? id;
  @override
  State<HandoverPage> createState() => _HandoverPageState();
}

class _HandoverPageState extends State<HandoverPage> {
  String? _id;
  late final _to = TextEditingController();
  String? _open;

  @override
  void initState() {
    super.initState();
    final db = context.db;
    final given = widget.id != null ? null : db.one("SELECT id FROM handovers WHERE status = 'given' ORDER BY given DESC")?['id'] as String?;
    if (given != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ReceivePage(id: given)));
      });
      return;
    }
    if (widget.id == null && db.count("SELECT count(*) FROM patients WHERE status = 'inpatient'") == 0) return;
    _id = widget.id ?? startHandover(context.session);
    _to.text = db.byId('handovers', _id)?['receiver'] as String? ?? '';
    _follow();
  }

  @override
  void dispose() {
    _to.dispose();
    super.dispose();
  }

  /// Untouched lines follow the chart; patients who have left the list drop out.
  void _follow() {
    final s = context.session, db = s.db, now = DateTime.now();
    final here = {for (final w in loadWard(db, now, si: s.settings.si)) w.p.id: w};
    db.transaction(() {
      for (final i in handoverItems(db, _id!)) {
        final w = here[i.patientId];
        if (w == null) {
          db.delete('handover_items', i.id);
          continue;
        }
        if (i.confirmed != null) continue; // what was confirmed stays as confirmed; the checker says what moved
        i.lines = refresh(i.lines, draftLines(w, now: now, limit: s.settings.stale, si: s.settings.si), i.removed);
        db.put('handover_items', i.row(_id!));
      }
    });
  }

  void _save(Item i) {
    if (i.confirmed == null) {
      for (final l in i.lines) {
        if (l.mark == notCheckedMark) l.mark = null;
      }
    }
    context.db.put('handover_items', i.row(_id!));
  }

  /// What was found, and which typed lines weren't checked in full, with the
  /// words that weren't. No words: the whole line.
  (List<Finding>, Map<String, List<String>>) _check(Item i, WardPatient w, List<Patient> all) {
    final s = context.session, read = <String>{}, left = <String, List<String>>{};
    final found = [
      for (final f in check(i.lines, w, now: DateTime.now(), limit: s.settings.stale, si: s.settings.si, others: all, people: {s.settings.me, ...knownPeople(s)}, read: read, left: left))
        if (!i.dismissed.contains(f.key)) f
    ];
    return (found, {for (final l in notChecked(i.lines, read)) l.id: left[l.id] ?? const []});
  }

  Future<void> _confirm(Item i, WardPatient w, List<Finding> f, Set<String> unread) async {
    final bad = f.where((x) => x.critical).toList();
    if (bad.isNotEmpty) {
      final ok = await confirm(context,
          title: '${bad.length == 1 ? '1 thing' : '${bad.length} things'} to check for ${w.p.name}', body: '${bad.map((x) => '• ${x.title}').join('\n')}\n\nYou can confirm anyway. These stay on the handover for the receiver to see.', action: 'Confirm anyway', danger: false);
      if (!ok || !mounted) return;
    }
    HapticFeedback.lightImpact();
    for (final l in i.lines) {
      if (unread.contains(l.id)) l.mark ??= notCheckedMark;
    }
    i
      ..open = [for (final x in bad) x.title]
      ..confirmed = DateTime.now();
    _save(i);
    // On to the next one still waiting.
    final left = handoverItems(context.db, _id!).where((x) => x.confirmed == null).firstOrNull;
    setState(() => _open = left?.patientId ?? '');
  }

  void _give(List<Item> items) {
    final to = _to.text.trim(), s = context.session;
    if (to.isEmpty) return toast(context, 'Who are you handing over to? Enter their name at the top.');
    if (s.settings.isMe(to)) return toast(context, 'That’s you. Enter the name of the person taking over.');
    final left = items.where((i) => i.confirmed == null).length;
    if (left > 0) return toast(context, left == 1 ? 'One patient isn’t confirmed yet' : '$left patients aren’t confirmed yet');
    s.db.put('handovers', {'id': _id, 'receiver': to, 'status': 'given', 'given': DateTime.now()});
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ReceivePage(id: _id!)));
  }

  Future<void> _discard() async {
    if (!await confirm(context, title: 'Discard this draft?', body: 'Your edits to the handover go. The chart and the jobs stay as they are.', action: 'Discard')) return;
    if (!mounted) return;
    final db = context.db;
    Navigator.pop(context);
    db.transaction(() {
      db.run('DELETE FROM handover_items WHERE handover_id = ?', [_id], table: 'handover_items');
      db.delete('handovers', _id!);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bar = AppBar(title: const Text('Handover'), actions: [
      IconButton(tooltip: 'Past handovers', icon: const Icon(Icons.history), onPressed: () => push(context, const HandoverHistory())),
      if (_id != null) IconButton(tooltip: 'Discard draft', icon: const Icon(Icons.delete_outline), onPressed: _discard),
    ]);
    if (_id == null) {
      return Scaffold(
        appBar: bar,
        body: PageList(children: [
          EmptyState(
            icon: Icons.sync_alt,
            title: 'No inpatients to hand over',
            body: 'Your inpatients appear here sickest first, with what was done today, what is still open and what to watch for.',
            action: 'Add a patient',
            onAction: () async {
              final id = await editPatient(context);
              if (id == null || !context.mounted) return;
              if (Patient(context.db.byId('patients', id)!).status == PatientStatus.inpatient) setState(() => _id = startHandover(context.session));
            },
          ),
        ]),
      );
    }
    return Live(
      db: context.db,
      tables: const {'patients', 'tasks', 'labs', 'consults', 'handover_items', 'handovers', 'kv'},
      query: (db) => (
        items: handoverItems(db, _id!),
        ward: {for (final w in loadWard(db, DateTime.now(), si: context.session.settings.si)) w.p.id: w},
        all: [for (final r in db.all("SELECT * FROM patients WHERE status = 'inpatient'")) Patient(r)],
      ),
      builder: (context, v) {
        final items = v.items.where((i) => v.ward.containsKey(i.patientId)).toList()
          ..sort((a, b) {
            final x = v.ward[a.patientId]!.p, y = v.ward[b.patientId]!.p;
            return x.severity != y.severity ? y.severity.index - x.severity.index : x.place.compareTo(y.place);
          });
        final done = items.where((i) => i.confirmed != null).length;
        final open = _open ?? items.where((i) => i.confirmed == null).firstOrNull?.patientId;
        final missing = v.all.where((p) => items.every((i) => i.patientId != p.id)).toList();
        final people = knownPeople(context.session).where((n) => n != _to.text.trim()).take(4).toList();
        return Scaffold(
          appBar: bar,
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: (done == items.length ? FilledButton.new : FilledButton.tonal)(
                onPressed: items.isEmpty ? null : () => _give(items),
                child: Text(done == items.length ? 'Hand over ${items.length == 1 ? '1 patient' : '${items.length} patients'}' : '$done of ${items.length} confirmed', textAlign: TextAlign.center),
              ),
            ),
          ),
          body: PageList(children: [
            TextField(
              controller: _to,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Handing over to', prefixIcon: Icon(Icons.person_outline)),
              onChanged: (t) => context.db.put('handovers', {'id': _id, 'receiver': t.trim()}),
            ),
            if (people.isNotEmpty && _to.text.trim().isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(spacing: 8, children: [
                  for (final n in people)
                    ActionChip(
                      label: Text(n),
                      onPressed: () => setState(() {
                        _to.text = n;
                        context.db.put('handovers', {'id': _id, 'receiver': n});
                      }),
                    ),
                ]),
              ),
            const SizedBox(height: 12),
            for (final i in items)
              Padding(
                key: ValueKey(i.id),
                padding: const EdgeInsets.only(bottom: 12),
                child: _Card(
                  item: i,
                  w: v.ward[i.patientId]!,
                  checked: _check(i, v.ward[i.patientId]!, v.all),
                  expanded: open == i.patientId,
                  onTap: () => setState(() => _open = open == i.patientId ? '' : i.patientId),
                  onSave: () {
                    i.confirmed = null; // any change means looking again
                    _save(i);
                  },
                  onConfirm: (f, unread) => i.confirmed == null
                      ? _confirm(i, v.ward[i.patientId]!, f, unread)
                      : setState(() {
                          i.confirmed = null;
                          _save(i);
                          _open = i.patientId;
                        }),
                  onLeaveOut: () {
                    final db = context.db, row = i.row(_id!);
                    db.delete('handover_items', i.id);
                    toast(context, '${v.ward[i.patientId]!.p.name} left out', action: 'Undo', onAction: () => db.put('handover_items', row));
                  },
                ),
              ),
            if (missing.isNotEmpty) ...[
              const SectionTitle('Not in this handover', top: 10),
              RowGroup(children: [
                for (final p in missing)
                  RowItem(
                    title: p.name,
                    subtitle: [p.place, p.severity.label].where((s) => s.isNotEmpty).join(' · '),
                    leading: PatientBadge(p),
                    trailing: TextButton(
                      child: const Text('Add'),
                      onPressed: () {
                        final s = context.session;
                        final lines = draftLines(v.ward[p.id]!, now: DateTime.now(), limit: s.settings.stale, si: s.settings.si);
                        s.db.put('handover_items', Item(newId(), p.id, lines: lines).row(_id!));
                        setState(() => _open = p.id);
                      },
                    ),
                  ),
              ]),
            ],
            const SizedBox(height: 14),
            Text('Checks compare the words here with this chart. They can miss things and they don’t judge care. Anything not in the chart is invisible to them.', style: context.t.small),
          ]),
        );
      },
    );
  }
}

IconData issueIcon(Issue i) => switch (i) {
      Issue.omission => Icons.playlist_add,
      Issue.contradiction => Icons.compare_arrows,
      Issue.outdated => Icons.history_toggle_off,
      Issue.unsupported => Icons.help_outline,
      Issue.identity => Icons.person_off_outlined,
    };

class _Card extends StatelessWidget {
  const _Card({required this.item, required this.w, required this.checked, required this.expanded, required this.onTap, required this.onSave, required this.onConfirm, required this.onLeaveOut});
  final Item item;
  final WardPatient w;
  final (List<Finding>, Map<String, List<String>>) checked;
  final bool expanded;
  final VoidCallback onTap, onSave, onLeaveOut;
  final void Function(List<Finding>, Set<String>) onConfirm;

  void _add(Line l) {
    item.removed.remove(l.id);
    final at = item.lines.indexWhere((x) => x.id == l.id);
    at >= 0 ? item.lines[at] = l : item.lines.add(l);
    item.lines.sort((a, b) => a.section.index - b.section.index);
    onSave();
  }

  /// The chart's line goes in place of the wrong one, even when that was typed.
  void _use(Finding f) {
    if (f.line != null && f.line != f.add!.id) {
      final old = item.lines.where((l) => l.id == f.line).firstOrNull;
      if (old != null && old.own) item.lines.remove(old);
    }
    _add(f.add!);
  }

  @override
  Widget build(BuildContext context) {
    final (findings, unread) = checked;
    final p = w.p, dc = context.dc, bad = findings.where((f) => f.critical).length;
    final byLine = <String, List<Finding>>{};
    final loose = <Finding>[];
    for (final f in findings) {
      item.lines.any((l) => l.id == f.line) ? (byLine[f.line!] ??= []).add(f) : loose.add(f);
    }
    final ok = item.confirmed != null;
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          button: true,
          expanded: expanded,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, style: context.t.heading),
                    Text([p.ageSex, ?p.mrn, p.place].where((s) => s.isNotEmpty).join(' · '), style: context.t.small),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      Pill(p.severity.label, color: severityColor(context, p.severity), icon: Icons.circle),
                      if (ok) Pill('Confirmed', color: dc.ok, icon: Icons.check),
                      if (findings.isNotEmpty) Pill('${findings.length} to check', color: bad > 0 ? dc.danger : dc.warn, icon: Icons.rule) else if (!ok && unread.isEmpty) Pill('Nothing flagged', icon: Icons.rule),
                      if (unread.isNotEmpty && !ok) Pill('${unread.length} not checked', icon: Icons.help_outline),
                    ]),
                  ]),
                ),
                Icon(expanded ? Icons.expand_less : Icons.expand_more, color: dc.ink2),
              ]),
            ),
          ),
        ),
        if (expanded) ...[
          const Divider(height: 1),
          for (final f in loose) _FindingRow(f, onUse: f.add == null ? null : () => _use(f), onDismiss: () => _dismiss(f), useLabel: 'Add it'),
          for (final s in Sect.values)
            if (item.lines.any((l) => l.section == s) || s == Sect.aware) ...[
              Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 2), child: Semantics(header: true, child: Text(s.label, style: context.t.smallStrong.copyWith(color: dc.primary)))),
              for (final l in item.lines.where((l) => l.section == s)) ...[
                _LineRow(l, unread: unread[l.id], onTap: () => _edit(context, l)),
                for (final f in byLine[l.id] ?? const <Finding>[])
                  _FindingRow(
                    f,
                    onUse: f.key == 'plan-age'
                        ? () => planSheet(context, p)
                        : f.key.startsWith('todo:')
                            ? () => _asJob(context, l)
                            : f.key.startsWith('answer:')
                                ? () => _finish(context, f.key.substring(7))
                                : f.add == null
                                    ? null
                                    : () => _use(f),
                    useLabel: f.key == 'plan-age' ? 'Review plan' : f.key.startsWith('answer:') ? 'Mark job done' : f.key.startsWith('todo:') ? 'Add to jobs' : 'Use the chart’s',
                    onDismiss: () => _dismiss(f),
                  ),
              ],
              if (s == Sect.aware && item.lines.every((l) => l.section != Sect.aware))
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: Text('Nothing written', style: context.t.body.copyWith(color: dc.ink2))),
            ],
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
            child: Wrap(alignment: WrapAlignment.spaceBetween, children: [
              TextButton.icon(onPressed: () => _new(context), icon: const Icon(Icons.add, size: 20), label: const Text('Add a line')),
              TextButton(onPressed: () => push(context, PatientPage(id: p.id)), child: const Text('Open chart')),
              TextButton(onPressed: onLeaveOut, child: const Text('Leave out')),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: ok
                ? OutlinedButton(onPressed: () => onConfirm(findings, unread.keys.toSet()), child: const Text('Confirmed. Change it'))
                : FilledButton.tonal(onPressed: () => onConfirm(findings, unread.keys.toSet()), child: Text('Confirm ${p.name}', textAlign: TextAlign.center)),
          ),
        ],
      ]),
    );
  }

  void _dismiss(Finding f) {
    item.dismissed.add(f.key);
    onSave();
  }

  void _finish(BuildContext context, String task) {
    final s = context.session, now = DateTime.now();
    s.db.put('tasks', {'id': task, 'done': now});
    final w = loadWard(s.db, now, si: s.settings.si, only: item.patientId).single;
    _add(draftLines(w, now: now, limit: s.settings.stale, si: s.settings.si).firstWhere((x) => x.id == 'task:$task'));
  }

  void _asJob(BuildContext context, Line l) {
    final s = context.session, now = DateTime.now();
    final id = s.db.put('tasks', jobRow(parseJob(l.text, now: now), me: s.settings.me, now: now, patientId: item.patientId));
    final w = loadWard(s.db, now, si: s.settings.si, only: item.patientId).single;
    item.lines.remove(l);
    _add(draftLines(w, now: now, limit: s.settings.stale, si: s.settings.si).firstWhere((x) => x.id == 'task:$id'));
  }

  Future<void> _edit(BuildContext context, Line l) async {
    final r = await _lineSheet(context, l: l, name: w.p.name);
    if (r == null) return;
    if (r.remove) {
      item.lines.remove(l);
      if (!l.own) item.removed.add(l.id);
      if (l.id == 'field:watch' && context.mounted) context.db.setKv('handover.${w.p.id}', null);
    } else {
      l.text = r.text;
      // "Watch for" is kept with the patient, so the next shift starts from it.
      if (l.section == Sect.aware && context.mounted) context.db.setKv('handover.${w.p.id}', r.text);
    }
    onSave();
  }

  Future<void> _new(BuildContext context) async {
    final r = await _lineSheet(context, name: w.p.name);
    if (r == null || r.remove || r.text.isEmpty || !context.mounted) return;
    if (r.section == Sect.aware && !item.lines.any((l) => l.id == 'field:watch')) {
      context.db.setKv('handover.${w.p.id}', r.text);
      return _add(Line(id: 'field:watch', section: Sect.aware, text: r.text));
    }
    _add(Line(id: 'own:${newId()}', section: r.section, text: r.text));
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow(this.l, {this.unread, this.onTap});
  final Line l;

  /// Words that couldn't be compared with the chart, so nobody has checked them.
  /// Empty: the whole line. Null: all of it was.
  final List<String>? unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.text, style: context.t.body),
                  if (l.mark != null || l.edited || l.own || unread != null)
                    Text([if (l.mark != notCheckedMark) ?l.mark, if (l.edited) 'Edited', if (l.own) 'Typed', if (unread != null) unread!.isEmpty ? 'Not checked against the chart' : 'Not checked: “${unread!.take(5).join(' ')}”'].join(' · '), style: context.t.small.copyWith(color: l.mark == null || l.mark == notCheckedMark ? null : context.dc.warn)),
                ]),
              ),
              if (onTap != null) Padding(padding: const EdgeInsets.only(left: 8), child: Icon(Icons.edit_outlined, size: 18, color: context.dc.ink2, semanticLabel: 'Edit')),
            ]),
          ),
        ),
      );
}

class _FindingRow extends StatelessWidget {
  const _FindingRow(this.f, {required this.onDismiss, this.onUse, this.useLabel = ''});
  final Finding f;
  final VoidCallback onDismiss;
  final VoidCallback? onUse;
  final String useLabel;

  @override
  Widget build(BuildContext context) {
    final dc = context.dc, c = f.critical ? dc.danger : dc.warn;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 4),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 2),
      decoration: BoxDecoration(color: c.withValues(alpha: context.isDark ? .16 : .07), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(issueIcon(f.issue), size: 20, color: c),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.issue.label, style: context.t.micro.copyWith(color: c)),
              Text(f.title, style: context.t.bodyStrong),
              for (final e in f.evidence) Text(e, style: context.t.small),
            ]),
          ),
        ]),
        Align(
          alignment: Alignment.centerRight,
          child: Wrap(children: [
            TextButton(onPressed: onDismiss, child: const Text('Not relevant')),
            if (onUse != null) TextButton(onPressed: onUse, child: Text(useLabel)),
          ]),
        ),
      ]),
    );
  }
}

typedef _Edit = ({String text, bool remove, Sect section});

Future<_Edit?> _lineSheet(BuildContext context, {Line? l, required String name}) => showModalBottomSheet<_Edit>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _LineSheet(l, name),
    );

class _LineSheet extends StatefulWidget {
  const _LineSheet(this.l, this.name);
  final Line? l;
  final String name;
  @override
  State<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<_LineSheet> {
  late final _c = TextEditingController(text: widget.l?.text ?? '');
  late Sect _s = widget.l?.section ?? Sect.aware;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop<_Edit>(context, _c.text.trim().isEmpty && widget.l == null ? null : (text: _c.text.trim(), remove: _c.text.trim().isEmpty, section: _s));

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(widget.l == null ? 'Add a line for ${widget.name}' : '${_s.label}, ${widget.name}', style: context.t.title),
          const SizedBox(height: 12),
          if (widget.l == null) ...[
            Choice<Sect>(options: const {Sect.aware: 'Watch for', Sect.todo: 'To do', Sect.awaiting: 'Awaiting', Sect.done: 'Done', Sect.plan: 'Plan', Sect.summary: 'Summary'}, value: _s, onChanged: (s) => setState(() => _s = s)),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _c,
            autofocus: true,
            minLines: 1,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: 'What to say', hintText: _s == Sect.aware ? 'What might happen, and what you’ve agreed' : null),
          ),
          if (widget.l case final l? when l.edited || _c.text != l.auto)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: () => setState(() => _c.text = l.auto), child: const Text('Put back the chart’s words')),
            ),
          const SizedBox(height: 12),
          Row(children: [
            if (widget.l != null) TextButton(style: TextButton.styleFrom(foregroundColor: context.dc.danger), onPressed: () => Navigator.pop<_Edit>(context, (text: '', remove: true, section: _s)), child: const Text('Remove')),
            const Spacer(),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            const SizedBox(width: 6),
            FilledButton(onPressed: _save, child: const Text('Save')),
          ]),
        ]),
      );
}

/// What was handed over, to whom, and whether they took it.
class HandoverHistory extends StatelessWidget {
  const HandoverHistory({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Past handovers')),
        body: Live(
          db: context.db,
          tables: const {'handovers'},
          query: (db) => [
            for (final r in db.all("SELECT h.*, (SELECT count(*) FROM handover_items i WHERE i.handover_id = h.id) n FROM handovers h WHERE status != 'draft' ORDER BY given DESC LIMIT 200"))
              (Handover(r), r['n'] as int)
          ],
          builder: (context, l) => PageList(children: [
            if (l.isEmpty)
              const EmptyState(icon: Icons.history, title: 'None yet', body: 'Handovers you give or take are kept here, encrypted on this phone.')
            else
              RowGroup(children: [
                for (final (h, n) in l)
                  RowItem(
                    title: fmtDayTime(h.given!),
                    subtitle: '${h.giver ?? 'Unknown'} to ${h.receiver ?? 'unknown'} · ${n == 1 ? '1 patient' : '$n patients'}',
                    trailing: h.status == HandoverStatus.accepted ? Pill('Accepted', color: context.dc.ok) : Pill('Not accepted', color: context.dc.warn),
                    onTap: () => push(context, ReceivePage(id: h.id)),
                  ),
              ]),
          ]),
        ),
      );
}
