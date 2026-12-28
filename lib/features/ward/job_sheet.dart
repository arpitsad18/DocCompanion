import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/forms.dart';
import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../patients/patient_forms.dart';
import 'draft.dart' show clock;
import 'quick_job.dart';
import 'ward_model.dart';

Color jobColor(BuildContext context, JobState s) => switch (s) {
      JobState.unknown => context.dc.danger,
      JobState.notDone => context.dc.warn,
      JobState.done => context.dc.ok,
      _ => context.dc.ink2,
    };

void setDone(BuildContext context, Task t, bool v) {
  HapticFeedback.lightImpact();
  final db = context.db;
  db.put('tasks', {'id': t.id, 'done': v ? DateTime.now() : null});
  if (v) toast(context, 'Done: ${t.title}', action: 'Undo', onAction: () => db.put('tasks', {'id': t.id, 'done': null}));
}

/// Names that own jobs or have taken a handover, most used first.
List<String> knownPeople(Session s) => [
      for (final r in s.db.all("SELECT n, count(*) c FROM (SELECT owner n FROM tasks UNION ALL SELECT receiver FROM handovers UNION ALL SELECT giver FROM handovers) "
          "WHERE n IS NOT NULL GROUP BY n COLLATE NOCASE ORDER BY c DESC LIMIT 12"))
        if (!s.settings.isMe(r['n'] as String)) r['n'] as String
    ];

/// One line, one job. What it understood is shown before it is saved.
Future<void> addJob(BuildContext context, {Patient? patient, List<Patient> patients = const []}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _QuickJob(patient: patient, patients: patients),
    );

class _QuickJob extends StatefulWidget {
  const _QuickJob({this.patient, required this.patients});
  final Patient? patient;
  final List<Patient> patients;
  @override
  State<_QuickJob> createState() => _QuickJobState();
}

class _QuickJobState extends State<_QuickJob> {
  final _c = TextEditingController(), _f = FocusNode();
  int _added = 0;

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  QuickJob get _q => parseJob(_c.text, now: DateTime.now(), patients: widget.patients);

  void _save() {
    final q = _q, s = context.session;
    if (q.title.isEmpty) return _f.requestFocus();
    if (q.bed != null) return toast(context, 'No single patient in bed ${q.bed}. Check the bed, or add the job from their card.');
    HapticFeedback.lightImpact();
    s.db.put('tasks', jobRow(q, me: s.settings.me, now: DateTime.now(), patientId: widget.patient?.id));
    setState(() {
      _added++;
      _c.clear();
    });
    _f.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q, now = DateTime.now();
    final who = widget.patient ?? widget.patients.where((p) => p.id == q.patientId).firstOrNull;
    const ideas = ['Repeat bloods', 'Chase imaging report', 'Discharge summary', 'Update family', 'Review'];
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.patient == null ? 'New job' : 'Job for ${widget.patient!.name}', style: context.t.title),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            focusNode: _f,
            autofocus: true,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: widget.patient == null ? 'bed 12 repeat K+ 6pm @Asha !' : 'Repeat K+ 6pm @Asha !',
              suffixIcon: IconButton(tooltip: 'Add job', icon: const Icon(Icons.keyboard_return), onPressed: _save),
            ),
            onChanged: (_) => setState(() {}),
            onEditingComplete: _save,
          ),
          const SizedBox(height: 10),
          if (_c.text.trim().isEmpty) ...[
            Text(_added > 0 ? '${_added == 1 ? 'Added' : '$_added added'}. Type another, or close.' : 'Add a time, @name for whose it is, and ! if it’s urgent.', style: context.t.small),
            const SizedBox(height: 6),
            Wrap(spacing: 6, children: [
              for (final i in ideas)
                ActionChip(
                  label: Text(i),
                  onPressed: () => setState(() => _c
                    ..text = '$i '
                    ..selection = TextSelection.collapsed(offset: i.length + 1)),
                ),
            ]),
          ] else
            Semantics(
              liveRegion: true,
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                if (widget.patient == null) Pill(who?.name ?? (q.bed != null ? 'Bed ${q.bed}: no single match' : 'No patient'), icon: Icons.person_outline, color: q.bed != null ? context.dc.danger : null),
                Pill(q.due == null ? 'No time' : 'Due ${midSentence(fmtDayTime(q.due!))}', icon: Icons.schedule),
                Pill(q.owner == null ? 'Yours' : q.owner!, icon: Icons.badge_outlined),
                if (testIn(q.title) case final t?) Pill('Waits for ${midSentence(t.name)}', icon: Icons.science_outlined),
                if (q.urgent) Pill('Urgent', icon: Icons.priority_high, color: context.dc.danger),
              ]),
            ),
          const SizedBox(height: 14),
          Row(children: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(_added > 0 ? 'Close' : 'Cancel')),
            const Spacer(),
            FilledButton(onPressed: _c.text.trim().isEmpty || now.year < 2000 ? null : _save, child: const Text('Add job')),
          ]),
        ]),
      ),
    );
  }
}

/// Everything you can say about a job, one tap each.
Future<void> jobSheet(BuildContext context, Task t) => showDcSheet<void>(context, title: t.title, children: [_JobSheet(t.id)]);

class _JobSheet extends StatefulWidget {
  const _JobSheet(this.id);
  final String id;
  @override
  State<_JobSheet> createState() => _JobSheetState();
}

class _JobSheetState extends State<_JobSheet> {
  bool _why = false;
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _put(Map<String, Object?> v, {bool close = false}) {
    HapticFeedback.selectionClick();
    context.db.put('tasks', {'id': widget.id, ...v});
    if (close) Navigator.pop(context);
  }

  void _state(String? s, {String? reason}) => _put({'state': s, 'state_at': s == null ? null : DateTime.now(), 'reason': reason, 'done': null}, close: true);

  Future<void> _owner() async {
    final c = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Whose job is it?'),
        content: TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name'), onSubmitted: (v) => Navigator.pop(context, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Set')),
        ],
      ),
    );
    if (r != null && r.trim().isNotEmpty && mounted) _give(r.trim());
  }

  void _give(String who) => _put({'owner': who, 'ack': context.session.settings.isMe(who) ? DateTime.now() : null});

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'tasks'},
        query: (db) => db.byId('tasks', widget.id),
        builder: (context, row) {
          if (row == null) return const SizedBox.shrink();
          final t = Task(row), now = DateTime.now(), s = jobState(t, now), set = context.session.settings;
          final people = [set.me, ...{?t.owner, ...knownPeople(context.session)}.where((x) => !set.isMe(x)).take(5)];
          Widget choice(String label, IconData icon, bool on, VoidCallback tap, {Color? color}) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  selected: on,
                  button: true,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      alignment: Alignment.centerLeft,
                      foregroundColor: color ?? context.dc.ink,
                      backgroundColor: on ? context.dc.tint : null,
                    ),
                    icon: Icon(on ? Icons.check_circle : icon, size: 22),
                    label: Text(label),
                    onPressed: tap,
                  ),
                ),
              );
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              [
                s.label,
                if (s == JobState.done) clock(t.doneAt!, now),
                if (t.due != null) 'due ${midSentence(fmtDayTime(t.due!))}',
                ?t.reason,
              ].join(' · '),
              style: context.t.small.copyWith(color: jobColor(context, s)),
            ),
            const SizedBox(height: 12),
            if (t.done)
              choice('Not done after all', Icons.undo, false, () => _put({'done': null}, close: true))
            else ...[
              choice('Done', Icons.check, false, () {
                final outer = Navigator.of(context).context;
                Navigator.pop(context);
                setDone(outer, t, true);
              }, color: context.dc.ok),
              choice('Sent, waiting for the result', Icons.hourglass_empty, s == JobState.sent, () => _state('sent')),
              choice('Not done', Icons.block, s == JobState.notDone, () => setState(() => _why = !_why), color: context.dc.warn),
              if (_why)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 6, children: [
                      for (final r in ['Patient away', 'Couldn’t get access', 'Declined', 'No time', 'No longer needed'])
                        ActionChip(label: Text(r), onPressed: () => _state('notdone', reason: r)),
                    ]),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _reason,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: 'Why (optional)',
                        suffixIcon: IconButton(tooltip: 'Save as not done', icon: const Icon(Icons.check), onPressed: () => _state('notdone', reason: _reason.text.trim())),
                      ),
                      onSubmitted: (v) => _state('notdone', reason: v.trim()),
                    ),
                  ]),
                ),
              if (t.state != null) choice('Back to to do', Icons.undo, false, () => _state(null)),
            ],
            const SizedBox(height: 8),
            Text('Whose job', style: context.t.smallStrong),
            Wrap(spacing: 8, children: [
              for (final p in people)
                ChoiceChip(
                  label: Text(set.isMe(p) ? 'Me' : p),
                  labelStyle: context.t.smallStrong.copyWith(color: (set.isMe(p) ? set.isMe(t.owner) : t.owner == p) ? context.dc.onPrimary : context.dc.ink),
                  selected: set.isMe(p) ? set.isMe(t.owner) : t.owner == p,
                  onSelected: (_) => _give(p),
                ),
              ActionChip(label: const Text('Someone else'), onPressed: _owner),
            ]),
            if (t.owner != null && !t.done)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: t.ack == null
                    ? FilledButton.tonalIcon(
                        onPressed: () => _put({'ack': DateTime.now()}),
                        icon: const Icon(Icons.thumb_up_outlined, size: 20),
                        label: Text(set.isMe(t.owner) ? 'Got it' : '${t.owner} has it'),
                      )
                    : Text('Acknowledged ${midSentence(fmtDayTime(t.ack!))}', style: context.t.small),
              ),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: TextButton.icon(
                  icon: const Icon(Icons.schedule, size: 20),
                  label: Text(t.due == null ? 'Set a time' : 'Change time'),
                  onPressed: () async {
                    final d = await pickMoment(context, t.due ?? now.add(const Duration(hours: 1)));
                    if (d != null && mounted) _put({'due': d});
                  },
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  label: const Text('Edit details'),
                  onPressed: () => editTask(context, t: t),
                ),
              ),
            ]),
          ]);
        },
      );
}

/// A job on the board. The box is one tap; the rest of the row says more.
class JobRow extends StatelessWidget {
  const JobRow(this.t, {super.key, this.who, this.answer, this.answerText});
  final Task t;

  /// Shown when jobs are listed by time rather than under their patient.
  final String? who;
  final LabResult? answer;
  final String? answerText;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now(), s = jobState(t, now), set = context.session.settings, dc = context.dc;
    final owner = t.owner == null ? 'No owner' : (set.isMe(t.owner) ? null : t.owner);
    final bits = <(String, Color?)>[
      if (who != null) (who!, dc.ink),
      if (s == JobState.unknown)
        ('Was due ${clock(t.due!, now)}, no word', dc.danger)
      else if (s == JobState.sent)
        ('Sent${t.stateAt == null ? '' : ' ${clock(t.stateAt!, now)}'}, awaiting result', null)
      else if (s == JobState.notDone)
        ('Not done${t.reason == null ? '' : ': ${midSentence(t.reason!)}'}', dc.warn)
      else if (s == JobState.done)
        ('Done ${clock(t.doneAt!, now)}', dc.ok)
      else if (t.due != null)
        ('Due ${midSentence(clock(t.due!, now))}', null),
      if (owner != null) (owner, null),
      if (t.owner != null && t.ack == null && !t.done) ('Not acknowledged', dc.warn),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        onTap: () => jobSheet(context, t),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Semantics(
            label: '${t.done ? 'Mark as not done' : 'Mark as done'}: ${t.title}',
            child: Checkbox(value: t.done, onChanged: (v) => setDone(context, t, v!)),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.title, style: t.done ? context.t.body.copyWith(color: dc.ink2, decoration: TextDecoration.lineThrough) : context.t.bodyStrong),
                if (bits.isNotEmpty)
                  Text.rich(
                    TextSpan(children: [
                      for (final (i, b) in bits.indexed) ...[if (i > 0) const TextSpan(text: ' · '), TextSpan(text: b.$1, style: b.$2 == null ? null : TextStyle(color: b.$2))],
                    ]),
                    style: context.t.small,
                  ),
              ]),
            ),
          ),
          if (t.urgent && !t.done) Pill('Urgent', color: dc.danger),
          const SizedBox(width: 8),
        ]),
      ),
      if (answer != null && !t.done)
        Padding(
          padding: const EdgeInsets.only(left: 48, right: 8, bottom: 6),
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
            Text('Result in: $answerText', style: context.t.smallStrong.copyWith(color: dc.primary)),
            TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: () => setDone(context, t, true), child: const Text('Mark done')),
          ]),
        ),
    ]);
  }
}
