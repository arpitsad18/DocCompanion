import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/lab_names.dart';
import '../../data/labs.dart';
import '../../data/models.dart';
import '../patients/labs_view.dart';
import '../patients/patient_forms.dart';
import '../patients/patient_page.dart';
import '../scan/scan_page.dart';
import '../work/handover_page.dart';
import 'draft.dart';
import 'job_sheet.dart';
import 'ward_model.dart';

enum _View {
  all('Everyone'),
  mine('My jobs'),
  unknown('No word'),
  sent('Awaiting'),
  unack('Not acknowledged'),
  outpatient('Outpatients'),
  discharged('Discharged');

  const _View(this.label);
  final String label;
  bool get board => index < outpatient.index;
}

/// The list you carry round the ward: who they are, what the plan is, what has
/// been done today and what hasn't, without opening anything.
class WardTab extends StatefulWidget {
  const WardTab({super.key});
  @override
  State<WardTab> createState() => _WardTabState();
}

class _WardTabState extends State<WardTab> {
  _View _view = _View.all;
  String? _ward;
  String _q = '';
  bool _search = false, _byTime = false;

  bool _match(Task t, DateTime now) {
    final s = jobState(t, now);
    return switch (_view) {
      _View.mine => s.open && context.session.settings.isMe(t.owner),
      _View.unknown => s == JobState.unknown,
      _View.sent => s == JobState.sent,
      _View.unack => s.open && t.owner != null && t.ack == null,
      _ => true,
    };
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.session.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Live(
        db: context.db,
        tables: const {'patients', 'tasks', 'labs', 'consults', 'kv', 'handovers'},
        query: (db) => (
          ward: loadWard(db, DateTime.now(), si: settings.si)
            ..sort((a, b) {
              final s = b.p.severity.index - a.p.severity.index;
              return s != 0 ? s : _bedOrder(a.p, b.p);
            }),
          others: [for (final r in db.all("SELECT * FROM patients WHERE status != 'inpatient' ORDER BY name COLLATE NOCASE")) Patient(r)],
          draft: db.count("SELECT count(*) FROM handovers WHERE status != 'accepted'") > 0,
        ),
        builder: (context, v) {
          final now = DateTime.now(), q = _q.trim().toLowerCase();
          bool hit(Patient p) => '${p.name} ${p.mrn ?? ''} ${p.place} ${p.diagnosis ?? ''}'.toLowerCase().contains(q);
          final wards = {for (final w in v.ward) ?w.p.ward}.toList()..sort();
          if (_ward != null && !wards.contains(_ward)) _ward = null;
          final here = [for (final w in v.ward) if (_ward == null || w.p.ward == _ward) w];
          int n(_View x) => here.fold(0, (s, w) => s + w.open.where((t) => _count(x, t, now)).length);
          final counts = {
            for (final x in _View.values)
              x: x == _View.all ? here.length : x == _View.outpatient ? v.others.where((p) => p.status == PatientStatus.outpatient).length : x == _View.discharged ? v.others.where((p) => p.status == PatientStatus.discharged).length : n(x)
          };
          final board = q.isEmpty && _view.board;
          final shown = q.isNotEmpty
              ? v.ward.where((w) => hit(w.p)).toList()
              : _view == _View.all
                  ? here
                  : here.where((w) => w.jobs.any((t) => _match(t, now))).toList();
          final rest = q.isNotEmpty ? v.others.where(hit).toList() : board ? const <Patient>[] : v.others.where((p) => p.status.name == _view.name).toList();
          final patients = [for (final w in v.ward) w.p], big = _big(context);
          return PageList(top: 0, bottom: 30, children: [
            Row(children: [
              Expanded(child: Semantics(header: true, child: Text('Ward', style: context.t.display))),
              IconButton(
                tooltip: _search ? 'Close search' : 'Find a patient',
                icon: Icon(_search ? Icons.search_off : Icons.search),
                onPressed: () => setState(() {
                  _search = !_search;
                  _q = '';
                }),
              ),
              if (v.ward.isNotEmpty)
                IconButton(
                  tooltip: _byTime ? 'List by patient' : 'List jobs by time',
                  isSelected: _byTime,
                  icon: Icon(_byTime ? Icons.people_outline : Icons.schedule),
                  onPressed: () => setState(() => _byTime = !_byTime),
                ),
              IconButton(tooltip: 'Add a patient', icon: const Icon(Icons.person_add_alt), onPressed: () => editPatient(context)),
            ]),
            if (_search) ...[
              const SizedBox(height: 8),
              TextField(
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Name, record number, ward or diagnosis', prefixIcon: Icon(Icons.search)),
                onChanged: (x) => setState(() => _q = x),
              ),
            ],
            const SizedBox(height: 6),
            if (v.ward.isNotEmpty && q.isEmpty)
              Row(children: [
                Expanded(
                  flex: v.draft && !big ? 3 : 2, // room for the longer label
                  child: FilledButton.icon(
                    style: big || v.draft ? FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)) : null,
                    onPressed: () => openHandover(context, ward: _ward),
                    icon: big || v.draft ? null : const Icon(Icons.sync_alt, size: 20),
                    label: Text(v.draft ? (big ? 'Continue' : 'Continue handover') : 'Hand over', maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: OutlinedButton.icon(
                    style: big ? OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)) : null,
                    onPressed: () => addJob(context, patients: [for (final w in here) w.p]),
                    icon: big ? null : const Icon(Icons.add_task, size: 20),
                    label: const Text('Add job', maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ]),
            const SizedBox(height: 8),
            if (q.isEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                child: Row(children: [
                  if (wards.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: PopupMenuButton<String>(
                        tooltip: 'Choose a ward',
                        onSelected: (w) => setState(() => _ward = w.isEmpty ? null : w),
                        itemBuilder: (_) => [const PopupMenuItem(value: '', child: Text('All wards')), for (final w in wards) PopupMenuItem(value: w, child: Text(w))],
                        child: IgnorePointer(
                          child: Chip(
                            materialTapTargetSize: MaterialTapTargetSize.padded,
                            avatar: Icon(Icons.expand_more, size: 18, color: context.dc.ink2),
                            label: Text(_ward ?? 'All wards', style: context.t.smallStrong),
                          ),
                        ),
                      ),
                    ),
                  for (final x in _View.values)
                    if (x == _View.all || x == _view || counts[x]! > 0 || x == _View.outpatient || x == _View.discharged)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(counts[x] == 0 ? x.label : '${x.label} ${counts[x]}'),
                          labelStyle: context.t.smallStrong.copyWith(color: x == _view ? context.dc.onPrimary : x == _View.unknown ? context.dc.danger : context.dc.ink),
                          selected: x == _view,
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setState(() => _view = x);
                          },
                        ),
                      ),
                ]),
              ),
            const SizedBox(height: 10),
            if (board && _byTime && shown.isNotEmpty)
              ..._timed(context, shown, now)
            else
              for (final w in shown)
                Padding(
                  key: ValueKey(w.p.id),
                  padding: const EdgeInsets.only(bottom: 12),
                  child: WardCard(w, only: _view == _View.all || !board ? null : (t) => _match(t, now)),
                ),
            if (rest.isNotEmpty)
              RowGroup(children: [
                for (final p in rest)
                  RowItem(
                    title: p.name,
                    subtitle: [[p.ageSex, p.place].where((s) => s.isNotEmpty).join(' · '), ?p.diagnosis].where((s) => s.isNotEmpty).join('\n'),
                    leading: PatientBadge(p),
                    trailing: board || q.isEmpty ? null : Pill(p.status.label),
                    onTap: () => push(context, PatientPage(id: p.id)),
                  ),
              ]),
            if (shown.isEmpty && rest.isEmpty)
              q.isNotEmpty
                  ? EmptyState(
                      icon: Icons.person_search_outlined,
                      title: 'No match for “${_q.trim()}”',
                      body: 'Check the spelling, or add them now.',
                      action: 'Add as a new patient',
                      onAction: () => editPatient(context, name: _q.trim()),
                    )
                  : _view != _View.all && _view.board && patients.isNotEmpty
                      ? EmptyState(icon: Icons.check_circle_outline, title: 'Nothing here', body: 'No jobs match “${_view.label}”.', action: 'Show everyone', onAction: () => setState(() => _view = _View.all))
                      : EmptyState(
                          icon: Icons.people_outline,
                          title: _view.board ? 'No inpatients' : 'No ${_view.label.toLowerCase()}',
                          body: 'Plans, results and jobs show here once there is a patient. Initials are fine if your hospital prefers that.',
                          action: 'Add a patient',
                          onAction: () => editPatient(context),
                        ),
          ]);
        },
      ),
    );
  }

  bool _count(_View x, Task t, DateTime now) {
    final s = jobState(t, now);
    return switch (x) {
      _View.mine => context.session.settings.isMe(t.owner),
      _View.unknown => s == JobState.unknown,
      _View.sent => s == JobState.sent,
      _View.unack => t.owner != null && t.ack == null,
      _ => false,
    };
  }

  static int _bedOrder(Patient a, Patient b) {
    final w = (a.ward ?? '~').compareTo(b.ward ?? '~');
    if (w != 0) return w;
    int num(String? s) => int.tryParse(RegExp(r'\d+').firstMatch(s ?? '')?[0] ?? '') ?? 1 << 30;
    final n = num(a.bed).compareTo(num(b.bed));
    return n != 0 ? n : a.name.compareTo(b.name);
  }

  List<Widget> _timed(BuildContext context, List<WardPatient> l, DateTime now) {
    final si = context.session.settings.si;
    final jobs = [for (final w in l) for (final t in w.open) if (_match(t, now)) (w, t)]
      ..sort((a, b) => (a.$2.due ?? DateTime(9999)).compareTo(b.$2.due ?? DateTime(9999)));
    final groups = {
      'Past due': jobs.where((x) => x.$2.due != null && x.$2.due!.isBefore(now)),
      'Coming up': jobs.where((x) => x.$2.due != null && !x.$2.due!.isBefore(now)),
      'Any time': jobs.where((x) => x.$2.due == null),
    };
    return [
      for (final g in groups.entries)
        if (g.value.isNotEmpty) ...[
          SectionTitle(g.key, top: 8),
          RowGroup(children: [
            for (final (w, t) in g.value) JobRow(t, who: [if (w.p.bed != null) 'Bed ${w.p.bed}', w.p.name].join(', '), answer: w.answer(t), answerText: answerText(w, t, si, now)),
          ]),
          const SizedBox(height: 10),
        ],
      if (jobs.isEmpty) const EmptyState(icon: Icons.check_circle_outline, title: 'No open jobs', body: 'Nothing left on the list.'),
    ];
  }
}

bool _big(BuildContext context) => MediaQuery.textScalerOf(context).scale(1) > 1.35;

String? answerText(WardPatient w, Task t, bool si, DateTime now) {
  final r = w.answer(t);
  if (r == null) return null;
  final test = labByKey[r.test]!;
  return '${labShort(test)} ${showLab(test, r.value, si)}, ${clock(r.taken, now)}';
}

/// One patient at a glance.
class WardCard extends StatefulWidget {
  const WardCard(this.w, {super.key, this.only});
  final WardPatient w;

  /// When set, only these jobs are shown.
  final bool Function(Task)? only;
  @override
  State<WardCard> createState() => _WardCardState();
}

class _WardCardState extends State<WardCard> {
  bool _more = false, _done = false;

  @override
  Widget build(BuildContext context) {
    final w = widget.w, p = w.p, dc = context.dc, now = DateTime.now(), set = context.session.settings;
    final open = widget.only == null ? w.open : w.open.where(widget.only!).toList();
    final done = widget.only == null ? w.done : const <Task>[];
    final fresh = freshness(p.plan, p.reviewed('plan'), now, set.stale);
    final strip = w.strip();
    const few = 4;
    final list = _more || open.length <= few + 1 ? open : open.take(few).toList();
    final waiting = w.consults.where((c) => c.open).toList();
    final severity = Pill(p.severity.label, color: severityColor(context, p.severity), icon: Icons.circle);
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => push(context, PatientPage(id: p.id)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Bed(p),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(p.name, style: context.t.heading),
                    Text([p.ageSex, ?p.ward].where((s) => s.isNotEmpty).join(' · '), style: context.t.small),
                  ]),
                  if (_big(context)) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: severity),
                  Text(p.diagnosis ?? 'No diagnosis recorded', style: context.t.body.copyWith(color: p.diagnosis == null ? dc.ink2 : null)),
                ]),
              ),
              if (!_big(context)) ...[const SizedBox(width: 8), severity],
            ]),
          ),
        ),
        InkWell(
          onTap: () => planSheet(context, p),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.flag_outlined, size: 20, color: dc.ink2, semanticLabel: 'Plan'),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.plan?.split('\n').where((s) => s.trim().isNotEmpty).join('; ') ?? 'No plan recorded. Tap to write one',
                      style: context.t.body.copyWith(color: p.plan == null ? dc.ink2 : null), maxLines: 3, overflow: TextOverflow.ellipsis),
                  if (p.plan != null)
                    Text(
                      switch (fresh) {
                        Fresh.undated => 'No record of when this was reviewed. Still right?',
                        Fresh.stale => 'Reviewed ${ago(p.reviewed('plan')!, now)} ago. Still right?',
                        _ => 'Reviewed ${ago(p.reviewed('plan')!, now) == 'now' ? 'just now' : '${ago(p.reviewed('plan')!, now)} ago'}',
                      },
                      style: context.t.small.copyWith(color: fresh == Fresh.current ? dc.ink2 : dc.warn),
                    ),
                ]),
              ),
            ]),
          ),
        ),
        if (strip.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: Wrap(spacing: 8, runSpacing: 0, children: [for (final l in strip) LabChip(l, p, now: now)]),
          ),
        if (list.isNotEmpty || waiting.isNotEmpty) const Divider(height: 1),
        for (final t in list) Padding(padding: const EdgeInsets.only(left: 2), child: JobRow(t, answer: w.answer(t), answerText: answerText(w, t, set.si, now))),
        if (list.length < open.length)
          TextButton(onPressed: () => setState(() => _more = true), child: Text('${open.length - list.length} more to do')),
        if (widget.only == null)
          for (final c in waiting)
            InkWell(
              onTap: () => editConsult(context, c: c),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Row(children: [
                  Icon(Icons.forum_outlined, size: 20, color: dc.ink2),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.specialty ?? 'Consult', style: context.t.bodyStrong),
                      Text('Asked ${clock(c.created, now)}, no answer yet', style: context.t.small),
                    ]),
                  ),
                  if (c.urgency != Urgency.routine) Pill(c.urgency.label, color: c.urgency == Urgency.emergency ? dc.danger : dc.warn),
                ]),
              ),
            ),
        if (_done) for (final t in done) Padding(padding: const EdgeInsets.only(left: 2), child: JobRow(t)),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            TextButton.icon(onPressed: () => addJob(context, patient: p), icon: const Icon(Icons.add, size: 20), label: const Text('Job')),
            TextButton.icon(onPressed: () => addResults(context, p), icon: const Icon(Icons.science_outlined, size: 20), label: const Text('Results')),
            if (done.isNotEmpty)
              TextButton.icon(
                onPressed: () => setState(() => _done = !_done),
                icon: Icon(_done ? Icons.expand_less : Icons.check_circle_outline, size: 20, color: dc.ok),
                label: Text('${done.length} done today'),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _Bed extends StatelessWidget {
  const _Bed(this.p);
  final Patient p;
  @override
  Widget build(BuildContext context) => p.bed == null
      ? PatientBadge(p, size: 44)
      : Semantics(
          label: 'Bed ${p.bed}',
          excludeSemantics: true,
          child: Container(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(color: context.dc.tint, borderRadius: BorderRadius.circular(12)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
              Text('Bed', style: context.t.micro.copyWith(color: context.dc.primary, fontSize: 10.5)),
              Text(p.bed!, style: context.t.mono(17, weight: 700, color: context.dc.primary)),
            ]),
          ),
        );
}

/// "K 4.9 ↓ 10 h": value, direction, age. Tap for the trend.
class LabChip extends StatelessWidget {
  const LabChip(this.l, this.p, {super.key, required this.now});
  final LabNow l;
  final Patient p;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final si = context.session.settings.si, c = flagColor(context, l.flag), dc = context.dc;
    final v = showLab(l.test, l.last.value, si, unit: false), old = ago(l.last.taken, now);
    final way = switch (l.trend) { 1 => 'up', -1 => 'down', _ => null };
    return Semantics(
      button: true,
      label: '${l.test.name} $v ${l.test.unitFor(si)}${l.flag == Flag.normal ? '' : ', ${l.flag.critical ? 'far outside range' : 'outside range'}'}${way == null ? '' : ', $way from ${showLab(l.test, l.previous!.value, si, unit: false)}'}, $old old',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => showTrend(context, p, l.test),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: l.flag.critical ? dc.danger.withValues(alpha: context.isDark ? .22 : .1) : dc.sunken,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${labShort(l.test)} ', style: context.t.smallStrong),
                  TextSpan(text: v, style: context.t.mono(15, weight: l.flag.abnormal ? 700 : 500, color: c)),
                  if (l.flag.abnormal) TextSpan(text: ' ${l.flag.mark}', style: context.t.micro.copyWith(color: c)),
                  if (way != null) WidgetSpan(alignment: PlaceholderAlignment.middle, child: Icon(way == 'up' ? Icons.arrow_upward : Icons.arrow_downward, size: 15, color: dc.ink)),
                  TextSpan(text: '  $old', style: context.t.micro.copyWith(color: now.difference(l.last.taken) > context.session.settings.stale ? dc.warn : dc.ink2)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two ways to get results in: photograph the printout, or type them.
Future<void> addResults(BuildContext context, Patient p) async {
  final go = await showDcSheet<int>(context, title: 'Results for ${p.name}', children: [
    RowItem(title: 'Scan a printed report', subtitle: 'Read on this phone. You check every value', leading: const Icon(Icons.document_scanner_outlined), onTap: () => Navigator.pop(context, 0)),
    RowItem(title: 'Type them in', leading: const Icon(Icons.keyboard_outlined), onTap: () => Navigator.pop(context, 1)),
  ]);
  if (go == null || !context.mounted) return;
  await (go == 0 ? startScan(context, SheetKind.lab, patientId: p.id) : push(context, LabEntryPage(patient: p), dialog: true));
}

/// Change the plan and how sick they are, or say both are still right.
Future<void> planSheet(BuildContext context, Patient p) => showDcSheet<void>(context, title: p.name, children: [_Plan(p)]);

class _Plan extends StatefulWidget {
  const _Plan(this.p);
  final Patient p;
  @override
  State<_Plan> createState() => _PlanState();
}

class _PlanState extends State<_Plan> {
  late final _c = TextEditingController(text: widget.p.plan ?? ''), _d = TextEditingController(text: widget.p.diagnosis ?? '');
  late Severity _s = widget.p.severity;

  @override
  void dispose() {
    _c.dispose();
    _d.dispose();
    super.dispose();
  }

  bool get _changed => _c.text.trim() != (widget.p.plan ?? '').trim() || _d.text.trim() != (widget.p.diagnosis ?? '').trim() || _s != widget.p.severity;

  void _save() {
    final now = DateTime.now();
    // Saving from here means someone looked, whether or not the words changed.
    context.db.put('patients', {
      'id': widget.p.id,
      'plan': _c.text.trim(),
      'diagnosis': _d.text.trim(),
      'severity': _s.name,
      if (_c.text.trim().isNotEmpty) 'plan_at': now,
      if (_d.text.trim().isNotEmpty) 'diagnosis_at': now,
      'severity_at': now,
    });
    HapticFeedback.lightImpact();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Choice<Severity>(options: {for (final s in Severity.values) s: s.label}, value: _s, onChanged: (s) => setState(() => _s = s)),
        const SizedBox(height: 10),
        TextField(controller: _d, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Main diagnosis or problem'), onChanged: (_) => setState(() {})),
        const SizedBox(height: 10),
        TextField(
          controller: _c,
          minLines: 3,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Current plan', alignLabelWithHint: true),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 6),
        if (widget.p.plan != null) Text(widget.p.reviewed('plan') == null ? 'Last review not known' : 'Last reviewed ${midSentence(fmtDayTime(widget.p.reviewed('plan')!))}', style: context.t.small),
        const SizedBox(height: 14),
        FilledButton(onPressed: _save, child: Text(_changed || widget.p.plan == null ? 'Save' : 'Still right')),
      ]);
}
