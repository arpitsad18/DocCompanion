import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import '../patients/patient_forms.dart';
import '../schedule/event_form.dart';

String? patientName(BuildContext context, String? id) => context.db.byId('patients', id)?['name'] as String?;

class TaskTile extends StatelessWidget {
  const TaskTile(this.t, {super.key, this.showPatient = true});
  final Task t;
  final bool showPatient;

  @override
  Widget build(BuildContext context) {
    final due = t.due;
    final late = due != null && !t.done && due.isBefore(DateTime.now());
    final who = showPatient ? patientName(context, t.patientId) : null;
    return InkWell(
      onTap: () => editTask(context, t: t),
      child: Padding(
        padding: const EdgeInsets.only(left: 4, right: 16, top: 2, bottom: 2),
        child: Row(children: [
          Semantics(
            label: t.done ? 'Mark as not done' : 'Mark as done',
            child: Checkbox(
              value: t.done,
              onChanged: (v) {
                HapticFeedback.lightImpact();
                final db = context.db;
                db.put('tasks', {'id': t.id, 'done': v! ? DateTime.now() : null});
                if (v) toast(context, 'Done: ${t.title}', action: 'Undo', onAction: () => db.put('tasks', {'id': t.id, 'done': null}));
              },
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.title,
                    style: context.t.bodyStrong.copyWith(
                        decoration: t.done ? TextDecoration.lineThrough : null, color: t.done ? context.dc.ink2 : null)),
                if (who != null || due != null)
                  Text.rich(
                    TextSpan(children: [
                      ?(who == null ? null : TextSpan(text: due == null ? who : '$who · ')),
                      if (due != null)
                        TextSpan(
                          text: late ? 'Overdue, ${midSentence(fmtDayTime(due))}' : fmtDayTime(due),
                          style: late ? TextStyle(color: context.dc.danger) : null,
                        ),
                    ]),
                    style: context.t.small,
                  ),
              ]),
            ),
          ),
          if (t.urgent && !t.done) Pill('Urgent', color: context.dc.danger),
        ]),
      ),
    );
  }
}

class ConsultTile extends StatelessWidget {
  const ConsultTile(this.c, {super.key, this.showPatient = true});
  final Consult c;
  final bool showPatient;

  @override
  Widget build(BuildContext context) {
    final who = showPatient ? patientName(context, c.patientId) : null;
    return RowItem(
      title: '${c.specialty ?? 'Consult'}${c.outgoing ? '' : ' (asked of me)'}',
      subtitle: [?who, c.open ? c.question : (c.response ?? c.question)].whereType<String>().join(' · '),
      leading: Icon(c.outgoing ? Icons.call_made : Icons.call_received, size: 22),
      trailing: c.open
          ? Pill(c.urgency == Urgency.routine ? 'Waiting' : c.urgency.label,
              color: c.urgency == Urgency.emergency ? context.dc.danger : (c.urgency == Urgency.urgent ? context.dc.warn : null))
          : Pill('Answered', color: context.dc.ok),
      onTap: () => editConsult(context, c: c),
      onLongPress: () => copyText(context, consultText(context.db, c), message: 'Consult copied as SBAR'),
    );
  }
}

class EventTile extends StatelessWidget {
  const EventTile(this.e, {super.key, this.showDay = false});
  final Event e;
  final bool showDay;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final on = e.starts.isBefore(now) && e.ends.isAfter(now);
    final sub = [
      if (showDay) fmtDay(e.starts),
      if (e.title.toLowerCase() != e.kind.label.toLowerCase()) e.kind.label,
      ?e.location,
      ?patientName(context, e.patientId),
    ].join(' · ');
    return InkWell(
      onTap: () => editEvent(context, e: e),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          SizedBox(
            width: 2 + MediaQuery.textScalerOf(context).scale(48),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(fmtTime(e.starts), style: context.t.mono(14.5, weight: 650)),
              Text(fmtTime(e.ends), style: context.t.mono(12.5, color: context.dc.ink2)),
            ]),
          ),
          Container(width: 4, height: MediaQuery.textScalerOf(context).scale(38), decoration: BoxDecoration(color: e.kind.color, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.title, style: context.t.bodyStrong),
              if (sub.isNotEmpty) Text(sub, style: context.t.small, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          if (on) Pill('Now', color: context.dc.primary),
        ]),
      ),
    );
  }
}
