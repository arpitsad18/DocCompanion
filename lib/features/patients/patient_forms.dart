import 'package:material_ui/material_ui.dart';

import '../../core/forms.dart';
import '../../core/session.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../ward/ward_model.dart';

const specialties = [
  'Cardiology', 'Respiratory', 'Gastroenterology', 'Neurology', 'Nephrology', 'Endocrinology', 'Infectious disease', 'Haematology', //
  'Oncology', 'Rheumatology', 'Dermatology', 'Psychiatry', 'General surgery', 'Orthopaedics', 'Neurosurgery', 'Urology', 'ENT', 'Ophthalmology',
  'Obs and gynae', 'Paediatrics', 'Anaesthesia', 'Intensive care', 'Radiology', 'Palliative care', 'Physiotherapy', 'Dietetics',
];

Future<String?> editPatient(BuildContext context, {Patient? p, String? name}) => editRecord(
      context,
      table: 'patients',
      title: p == null ? 'New patient' : 'Edit patient',
      initial: p?.r ?? {'status': 'inpatient', 'severity': 'stable', 'name': ?name},
      fields: [
        const F.text('name', 'Name or initials', required: true),
        F.choice('status', 'Status', {for (final s in PatientStatus.values) s.name: s.label}),
        F.choice('severity', 'How sick are they?', {for (final s in Severity.values) s.name: s.label}),
        const F.text('mrn', 'Record number', caps: false),
        const F.birthday('dob', 'Date of birth'),
        const F.text('age', 'Age, if date of birth isn’t known', hint: '54 y', caps: false),
        const F.choice('sex', 'Sex', {'female': 'Female', 'male': 'Male', 'other': 'Other'}),
        const F.text('ward', 'Ward'),
        const F.text('bed', 'Bed', caps: false),
        const F.text('phone', 'Phone', keyboard: TextInputType.phone, caps: false),
        const F.text('diagnosis', 'Main diagnosis or problem'),
        const F.text('allergies', 'Allergies', hint: 'None known, or drug and reaction'),
        const F.text('problems', 'Background', lines: 2),
        const F.text('meds', 'Medicines', lines: 3),
        const F.text('plan', 'Plan', lines: 3),
      ],
    );

Future<String?> editTask(BuildContext context, {Task? t, String? patientId}) => editRecord(
      context,
      table: 'tasks',
      title: t == null ? 'New job' : 'Edit job',
      deleteNoun: 'job',
      initial: t?.r ?? {'patient_id': patientId, 'urgent': 0, 'owner': context.session.settings.me},
      fields: const [
        F.text('title', 'What needs doing', required: true, suggestions: [
          'Chase bloods', 'Chase imaging report', 'Repeat potassium', 'Take blood cultures', 'Discharge summary', 'Update family', 'Review after fluids', 'Prescribe usual medicines', //
        ]),
        F.patient(),
        F.toggle('urgent', 'Urgent'),
        F.moment('due', 'Due', optional: true),
        F.text('owner', 'Whose job'),
      ],
      beforeSave: (v) {
        final who = (v['owner'] as String?)?.trim() ?? '';
        final me = context.session.settings;
        return {
          ...v,
          // An edited title may be waiting for a different test, or none.
          'test': testIn(v['title'] as String? ?? '')?.key,
          if (who != (t?.owner ?? '')) 'ack': who.isNotEmpty && me.isMe(who) ? DateTime.now() : null,
        };
      },
    );

Future<String?> editConsult(BuildContext context, {Consult? c, String? patientId}) => editRecord(
      context,
      table: 'consults',
      title: c == null ? 'New consult' : 'Consult',
      deleteNoun: 'consult',
      initial: c?.r ?? {'patient_id': patientId, 'direction': 'out', 'urgency': 'routine', 'status': 'open'},
      fields: [
        const F.choice('direction', 'Direction', {'out': 'I’m asking', 'in': 'They’re asking me'}),
        const F.text('specialty', 'Specialty', required: true, suggestions: specialties),
        const F.patient(),
        F.choice('urgency', 'Urgency', {for (final u in Urgency.values) u.name: u.label}),
        const F.text('question', 'The question', lines: 2, required: true, hint: 'One specific question gets a better answer'),
        const F.text('background', 'Background and findings', lines: 4),
        const F.text('contact', 'Spoke to (name, bleep, time)'),
        const F.text('response', 'Advice given', lines: 4),
        const F.choice('status', 'Status', {'open': 'Waiting', 'done': 'Answered'}),
      ],
    );

/// SBAR, ready to read down the phone or paste into a message.
String consultText(Db db, Consult c) {
  final r = db.byId('patients', c.patientId);
  final p = r == null ? null : Patient(r);
  return [
    'S: ${c.urgency.label} ${c.specialty ?? ''} consult.${p == null ? '' : ' ${p.name}, ${p.ageSex}${p.place.isEmpty ? '' : ', ${p.place}'}.'}',
    if (c.background != null || p?.diagnosis != null) 'B: ${[?p?.diagnosis, ?c.background].join('. ')}',
    if (p?.allergies != null) 'Allergies: ${p!.allergies}',
    'R: ${c.question ?? ''}',
  ].join('\n');
}
