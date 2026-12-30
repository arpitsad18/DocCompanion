import '../../data/lab_names.dart';
import '../../data/labs.dart';
import '../../data/models.dart';
import 'ward_model.dart';

/// Parts of the handover, in I-PASS order. Synthesis by the receiver is a step
/// of its own when they accept.
enum Sect {
  illness('Illness severity'),
  summary('Summary'),
  plan('Current plan'),
  done('Results and jobs done'),
  todo('To do'),
  awaiting('Awaiting'),
  aware('Watch for');

  const Sect(this.label);
  final String label;
}

/// One line of a handover. [id] says what in the chart it came from
/// (`task:…`, `lab:k`, `field:plan`), or `own:…` for something typed.
class Line {
  Line({required this.id, required this.section, required this.text, String? auto, this.refs = const [], this.mark}) : auto = auto ?? text;

  final String id;
  final Sect section;

  /// What will be handed over, and what the chart produced. They differ once
  /// someone has edited the line.
  String text;
  String auto;

  /// Rows this rests on, as `table:id`.
  List<String> refs;

  /// Why to be careful with it: out of date, no word, not recorded…
  String? mark;

  bool get own => id.startsWith('own:');
  bool get edited => !own && text != auto;

  Map<String, Object?> toJson() => {'id': id, 's': section.name, 't': text, if (auto != text) 'a': auto, 'r': refs, 'm': ?mark};
  factory Line.fromJson(Map<String, dynamic> j) => Line(
        id: j['id'] as String,
        section: Sect.values.byName(j['s'] as String),
        text: j['t'] as String,
        auto: j['a'] as String?,
        refs: (j['r'] as List).cast<String>(),
        mark: j['m'] as String?,
      );
}

/// "14:05", or "27 Dec 14:05" when it isn't today: a handover is read later.
String clock(DateTime t, DateTime now) => dayOf(t) == dayOf(now) ? fmtTime(t) : '${fmtShortDate(t)} ${fmtTime(t)}';

String showLab(LabTest t, double v, bool si, {bool unit = true}) => '${t.show(v, si).toStringAsFixed(t.dpFor(si))}${unit && t.unitFor(si).isNotEmpty ? ' ${t.unitFor(si)}' : ''}';

String labText(LabNow l, bool si, DateTime now) {
  final p = l.previous;
  final from = p == null ? '' : '${showLab(l.test, p.value, si, unit: false)} → ';
  return '${l.test.name} $from${showLab(l.test, l.last.value, si)}${l.flag.abnormal ? ' (${l.flag.mark})' : ''}, taken ${clock(l.last.taken, now)}';
}

String jobText(Task t, DateTime now) {
  final who = t.owner == null ? 'no owner' : '${t.owner}${t.ack == null ? ' (hasn’t acknowledged)' : ''}';
  return switch (jobState(t, now)) {
    JobState.done => '${t.title}, done ${clock(t.doneAt!, now)}',
    JobState.sent => '${t.title}, sent${t.stateAt == null ? '' : ' ${clock(t.stateAt!, now)}'}, result not back, $who',
    JobState.notDone => '${t.title}, not done${t.reason == null ? '' : ': ${t.reason}'}, $who',
    JobState.unknown => '${t.title}, was due ${clock(t.due!, now)}, no word on whether it was done, $who',
    JobState.todo => '${t.urgent ? 'Urgent: ' : ''}${t.title}${t.due == null ? '' : ', due ${clock(t.due!, now)}'}, $who',
  };
}

String consultLine(Consult c, DateTime now) {
  final name = '${c.specialty ?? 'Consult'}${c.urgency == Urgency.routine ? '' : ' (${c.urgency.label.toLowerCase()})'}';
  if (!c.open) return '$name answered${c.response == null ? '' : ': ${c.response}'}';
  return '$name asked ${clock(c.created, now)}, no answer recorded${c.question == null ? '' : ': ${c.question}'}';
}

/// Everything the chart has to say, as lines. The same chart gives the same
/// lines, which is how a later change is noticed.
List<Line> draftLines(WardPatient w, {required DateTime now, required Duration limit, bool si = false}) {
  final p = w.p, from = dayStart(now), out = <Line>[];
  final me = 'patients:${p.id}';
  String? mark(String field, Object? v) {
    final f = freshness(v, p.reviewed(field), now, limit);
    return f == Fresh.current ? null : f.label;
  }

  out.add(Line(id: 'field:severity', section: Sect.illness, text: p.severity.label, refs: [me], mark: mark('severity', p.severity)));
  out.add(Line(id: 'field:diagnosis', section: Sect.summary, text: p.diagnosis ?? 'Diagnosis: not recorded', refs: [me], mark: mark('diagnosis', p.diagnosis)));
  if (p.problems != null) out.add(Line(id: 'field:problems', section: Sect.summary, text: 'Background: ${_flat(p.problems!)}', refs: [me]));
  out.add(Line(id: 'field:allergies', section: Sect.summary, text: 'Allergies: ${p.allergies == null ? 'not recorded' : _flat(p.allergies!)}', refs: [me], mark: p.allergies == null ? Fresh.none.label : null));
  out.add(Line(id: 'field:plan', section: Sect.plan, text: p.plan == null ? 'Plan: not recorded' : _flat(p.plan!), refs: [me], mark: mark('plan', p.plan)));

  for (final t in w.done) {
    out.add(Line(id: 'task:${t.id}', section: Sect.done, text: jobText(t, now), refs: ['tasks:${t.id}']));
  }
  for (final c in w.consults.where((c) => !c.open)) {
    out.add(Line(id: 'consult:${c.id}', section: Sect.done, text: consultLine(c, now), refs: ['consults:${c.id}']));
  }
  final waited = {for (final t in w.open) ?t.test};
  for (final l in w.labs) {
    final today = !l.last.taken.isBefore(from);
    // New today, out of range, or being followed. A normal result from last week is left out.
    if (!(l.flag.abnormal || waited.contains(l.test.key) || (today && l.trend != 0))) continue;
    final old = now.difference(l.last.taken) > limit;
    out.add(Line(id: 'lab:${l.test.key}', section: Sect.done, text: labText(l, si, now), refs: ['labs:${l.last.id}'], mark: old ? '${ago(l.last.taken, now)} old' : null));
  }
  for (final t in w.open) {
    final s = jobState(t, now);
    final answered = w.answer(t);
    out.add(Line(
      id: 'task:${t.id}',
      section: s == JobState.sent ? Sect.awaiting : Sect.todo,
      text: jobText(t, now),
      refs: ['tasks:${t.id}'],
      mark: answered != null
          ? 'Result is in'
          : s == JobState.unknown || s == JobState.notDone
              ? s.label
              : null,
    ));
  }
  for (final c in w.consults.where((c) => c.open)) {
    out.add(Line(id: 'consult:${c.id}', section: Sect.awaiting, text: consultLine(c, now), refs: ['consults:${c.id}']));
  }
  if (w.watch != null) out.add(Line(id: 'field:watch', section: Sect.aware, text: w.watch!, refs: const []));
  return out;
}

String _flat(String s) => s.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).join('; ');

/// Brings a saved draft up to the chart as it is now. Lines nobody touched
/// follow the chart. Edited, typed and removed lines are left alone; the
/// checker says so when the chart has moved under them.
List<Line> refresh(List<Line> saved, List<Line> fresh, Set<String> removed) {
  final now = {for (final l in fresh) l.id: l}, seen = <String>{}, out = <Line>[];
  for (final l in saved) {
    seen.add(l.id);
    final f = now[l.id];
    if (l.own || l.edited) {
      out.add(l);
    } else if (f != null) {
      out.add(f);
    }
  }
  out.addAll(fresh.where((f) => !seen.contains(f.id) && !removed.contains(f.id)));
  return out..sort((a, b) => a.section.index - b.section.index);
}

/// Words that carry meaning in a job title.
Set<String> jobWords(String s) => {
      for (final w in foldName(s.replaceAll(RegExp(r"[^\w\s+-]"), ' ')).split(RegExp(r'\s+')))
        if (w.length > 1 && !_dull.contains(w)) w.length > 5 ? w.replaceAll(RegExp(r'(ing|ed|es|s)$'), '') : w
    };
const _dull = {'the', 'for', 'and', 'to', 'of', 'a', 'an', 'in', 'on', 'at', 'by', 'with', 'please', 'pls', 'due', 'his', 'her', 'their', 'is', 'be', 'from'};
