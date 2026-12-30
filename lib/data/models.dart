import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import 'db.dart';

/// Typed views over database rows. Zero-cost: they *are* the row maps.
DateTime _d(Object? v) => DateTime.fromMillisecondsSinceEpoch((v as num?)?.toInt() ?? 0);

extension type Patient(Rec r) implements Object {
  String get id => r['id'] as String;
  String get name => r['name'] as String;
  String? get mrn => r['mrn'] as String?;
  String? get dob => r['dob'] as String?;
  String? get sex => r['sex'] as String?;
  String? get ward => r['ward'] as String?;
  String? get bed => r['bed'] as String?;
  String? get phone => r['phone'] as String?;
  String? get diagnosis => r['diagnosis'] as String?;
  String? get problems => r['problems'] as String?;
  String? get allergies => r['allergies'] as String?;
  String? get meds => r['meds'] as String?;
  String? get plan => r['plan'] as String?;
  PatientStatus get status => PatientStatus.values.byName(r['status'] as String);
  Severity get severity => Severity.values.byName(r['severity'] as String);

  /// When this field last changed or was confirmed; null if nobody knows.
  DateTime? reviewed(String field) => r['${field}_at'] == null ? null : _d(r['${field}_at']);

  String get initials {
    final p = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (p.isEmpty) return '?';
    return (p.length == 1 ? p.first.characters.take(2).toString() : '${p.first.characters.first}${p.last.characters.first}')
        .toUpperCase();
  }

  /// Age from date of birth when known, otherwise what was typed.
  String? get age {
    final b = dob == null ? null : DateTime.tryParse(dob!);
    return b == null ? r['age'] as String? : ageLabel(b, DateTime.now());
  }

  String get ageSex => [age, if (sex != null) sex!.characters.first.toUpperCase()].whereType<String>().join(' ');
  String get place => [ward, if (bed != null) 'Bed $bed'].whereType<String>().join(' · ');
}

String ageLabel(DateTime b, DateTime now) {
  var months = (now.year - b.year) * 12 + now.month - b.month;
  if (now.day < b.day) months--;
  if (months < 1) return '${now.difference(b).inDays} d';
  if (months < 24) return '$months mo';
  return '${months ~/ 12} y';
}

enum PatientStatus {
  inpatient('Inpatient'),
  outpatient('Outpatient'),
  discharged('Discharged');

  const PatientStatus(this.label);
  final String label;
}

/// I-PASS illness severity.
enum Severity {
  stable('Stable'),
  watcher('Watcher'),
  unstable('Unstable');

  const Severity(this.label);
  final String label;
}

/// Investigation types, coloured like the tube caps on a phlebotomy trolley.
enum Category {
  bloods('Bloods', 'Bloods', Color(0xFFC2343B), Icons.bloodtype_outlined),
  xray('X-ray', 'X-ray', Color(0xFF2F86B5), Icons.personal_injury_outlined),
  ct('CT', 'CT', Color(0xFF2C4C9C), Icons.donut_large_outlined),
  mri('MRI', 'MRI', Color(0xFF7657B8), Icons.blur_circular_outlined),
  ultrasound('Ultrasound', 'US', Color(0xFF66757D), Icons.sensors_outlined),
  ecg('ECG', 'ECG', Color(0xFFD0557F), Icons.monitor_heart_outlined),
  microscopy('Microscopy', 'Micro', Color(0xFFA0358A), Icons.biotech_outlined),
  pathology('Pathology', 'Path', Color(0xFFB98317), Icons.science_outlined),
  clinical('Clinical photo', 'Clinical', Color(0xFFCB6330), Icons.photo_camera_outlined),
  endoscopy('Endoscopy', 'Scope', Color(0xFF3B8553), Icons.settings_input_component_outlined),
  document('Report / document', 'Report', Color(0xFF7B7164), Icons.description_outlined);

  const Category(this.label, this.short, this.color, this.icon);
  final String label, short;
  final Color color;
  final IconData icon;
}

extension type Media(Rec r) implements Object {
  String get id => r['id'] as String;
  String? get patientId => r['patient_id'] as String?;
  Category get category => Category.values.byName(r['category'] as String);
  String? get title => r['title'] as String?;
  String? get note => r['note'] as String?;
  String? get site => r['site'] as String?;
  DateTime get taken => _d(r['taken']);
  int get bytes => (r['bytes'] as int?) ?? 0;
  double get aspect {
    final w = r['width'] as int?, h = r['height'] as int?;
    return w == null || h == null || h == 0 ? 1 : w / h;
  }

  bool get consent => r['consent'] == 1;
  bool get starred => r['starred'] == 1;
  String get label => title ?? site ?? category.label;
  String get thumbId => '$id.t';
}

enum RecordingKind {
  visit('Consultation', Icons.record_voice_over_outlined),
  dictation('Dictation', Icons.mic_none),
  memo('Memo', Icons.graphic_eq);

  const RecordingKind(this.label, this.icon);
  final String label;
  final IconData icon;
}

class Utterance {
  Utterance(this.start, this.end, this.speaker, this.text);
  final double start, end;
  final int speaker;
  final String text;

  Map<String, Object?> toJson() => {'s': start, 'e': end, 'p': speaker, 't': text};
  factory Utterance.fromJson(Map<String, dynamic> j) =>
      Utterance((j['s'] as num).toDouble(), (j['e'] as num).toDouble(), j['p'] as int, j['t'] as String);
}

extension type Recording(Rec r) implements Object {
  String get id => r['id'] as String;
  String? get patientId => r['patient_id'] as String?;
  String? get title => r['title'] as String?;
  RecordingKind get kind => RecordingKind.values.byName(r['kind'] as String);
  DateTime get started => _d(r['started']);
  Duration get duration => Duration(milliseconds: (r['duration_ms'] as int?) ?? 0);

  /// `recording` (or cut short), `saved`, `transcribed`.
  String get state => r['state'] as String;
  bool get consent => r['consent'] == 1;
  String get label => title ?? '${kind.label}, ${fmtShortDate(started)}, ${fmtTime(started)}';

  List<Utterance>? get transcript {
    final t = r['transcript'] as String?;
    return t == null ? null : [for (final u in jsonDecode(t) as List) Utterance.fromJson(u as Map<String, dynamic>)];
  }

  /// Names for diarised speakers, by index.
  List<String> get speakers {
    final s = r['speakers'] as String?;
    return s == null ? const [] : (jsonDecode(s) as List).cast<String>();
  }

  String speakerName(int i) => i < speakers.length ? speakers[i] : 'Speaker ${i + 1}';

  String get transcriptText {
    final t = transcript;
    if (t == null) return '';
    final many = t.any((u) => u.speaker > 0);
    return t.map((u) => many ? '${speakerName(u.speaker)}: ${u.text}' : u.text).join(many ? '\n' : ' ');
  }
}

enum NoteKind {
  free('Note', ''),
  soap('SOAP', 'S:\n\n\nO:\n\n\nA:\n\n\nP:\n'),
  progress('Progress', 'Overnight:\n\nVitals:\n\nExam:\n\nInvestigations:\n\nImpression:\n\nPlan:\n1. '),
  procedure('Procedure',
      'Procedure:\nIndication:\nConsent:\nOperator / supervisor:\nAnaesthesia:\nTechnique:\nFindings:\nComplications:\nSpecimens:\nPost-procedure plan:\n'),
  discharge('Discharge',
      'Admission diagnosis:\nDischarge diagnosis:\nHospital course:\n\nProcedures:\nCondition at discharge:\nMedications (new / changed / stopped):\nFollow-up:\nReturn if:\n'),
  meeting('Meeting', 'Attendees:\n\nDiscussed:\n\nDecisions:\n\nActions:\n- '),
  teaching('Teaching', 'Topic:\n\nKey points:\n- \n\nTo read:\n- ');

  const NoteKind(this.label, this.skeleton);
  final String label, skeleton;
}

extension type Note(Rec r) implements Object {
  String get id => r['id'] as String;
  String? get patientId => r['patient_id'] as String?;
  String? get title => r['title'] as String?;
  String get body => (r['body'] as String?) ?? '';
  NoteKind get kind => NoteKind.values.byName(r['kind'] as String);
  bool get pinned => r['pinned'] == 1;
  DateTime get updated => _d(r['updated']);
  DateTime get created => _d(r['created']);
  String get label {
    if (title != null) return title!;
    final l = body.split('\n').firstWhere((s) => s.trim().isNotEmpty, orElse: () => 'Untitled');
    return l.length > 60 ? '${l.substring(0, 60)}…' : l;
  }
}

extension type HistoryRow(Rec r) implements Object {
  String get id => r['id'] as String;
  String? get patientId => r['patient_id'] as String?;
  String get template => r['template'] as String;
  String? get title => r['title'] as String?;
  Map<String, dynamic> get data => jsonDecode(r['data'] as String) as Map<String, dynamic>;
  DateTime get created => _d(r['created']);
  DateTime get updated => _d(r['updated']);
}

extension type LabResult(Rec r) implements Object {
  String get id => r['id'] as String;
  String get patientId => r['patient_id'] as String;
  String get test => r['test'] as String;
  double get value => (r['value'] as num).toDouble();
  DateTime get taken => _d(r['taken']);
}

enum EventKind {
  appointment('Appointment', Icons.event_outlined, Color(0xFF0E7565)),
  clinic('Clinic', Icons.meeting_room_outlined, Color(0xFF2F86B5)),
  shift('Shift / on-call', Icons.nightlight_outlined, Color(0xFF7657B8)),
  meeting('Meeting', Icons.groups_outlined, Color(0xFF2C4C9C)),
  teaching('Teaching', Icons.school_outlined, Color(0xFFB98317)),
  theatre('Theatre', Icons.healing_outlined, Color(0xFFC2343B)),
  personal('Personal', Icons.person_outline, Color(0xFF7B7164));

  const EventKind(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

extension type Event(Rec r) implements Object {
  String get id => r['id'] as String;
  EventKind get kind => EventKind.values.byName(r['kind'] as String);
  String get title => r['title'] as String;
  DateTime get starts => _d(r['starts']);
  DateTime get ends => _d(r['ends']);
  String? get location => r['location'] as String?;
  String? get notes => r['notes'] as String?;
  String? get patientId => r['patient_id'] as String?;
  int? get remindMin => r['remind_min'] as int?;
  int? get alarmId => r['alarm_id'] as int?;
}

extension type Task(Rec r) implements Object {
  String get id => r['id'] as String;
  String get title => r['title'] as String;
  String? get patientId => r['patient_id'] as String?;
  DateTime? get due => r['due'] == null ? null : _d(r['due']);
  bool get urgent => r['urgent'] == 1;
  bool get done => r['done'] != null;
  DateTime? get doneAt => r['done'] == null ? null : _d(r['done']);
  DateTime get created => _d(r['created']);

  /// Whose job it is. Null: nobody has said.
  String? get owner => r['owner'] as String?;

  /// When the owner said they had it.
  DateTime? get ack => r['ack'] == null ? null : _d(r['ack']);

  /// The result this job is waiting for, as a lab test key.
  String? get test => r['test'] as String?;

  /// `sent` or `notdone`. Null: nobody has said either way.
  String? get state => r['state'] as String?;
  DateTime? get stateAt => r['state_at'] == null ? null : _d(r['state_at']);
  String? get reason => r['reason'] as String?;
}

enum HandoverStatus { draft, given, accepted }

extension type Handover(Rec r) implements Object {
  String get id => r['id'] as String;
  String? get giver => r['giver'] as String?;
  String? get receiver => r['receiver'] as String?;
  HandoverStatus get status => HandoverStatus.values.byName(r['status'] as String);
  DateTime? get given => r['given'] == null ? null : _d(r['given']);
  DateTime? get accepted => r['accepted'] == null ? null : _d(r['accepted']);
  DateTime get created => _d(r['created']);
  DateTime get updated => _d(r['updated']);
}

enum Urgency {
  routine('Routine'),
  urgent('Urgent'),
  emergency('Emergency');

  const Urgency(this.label);
  final String label;
}

extension type Consult(Rec r) implements Object {
  String get id => r['id'] as String;
  String? get patientId => r['patient_id'] as String?;
  bool get outgoing => r['direction'] == 'out';
  String? get specialty => r['specialty'] as String?;
  String? get contact => r['contact'] as String?;
  Urgency get urgency => Urgency.values.byName(r['urgency'] as String);
  String? get question => r['question'] as String?;
  String? get background => r['background'] as String?;
  String? get response => r['response'] as String?;
  bool get open => r['status'] == 'open';
  DateTime get created => _d(r['created']);
}

enum CmeKind {
  conference('Conference'),
  course('Course / online'),
  journal('Journal reading'),
  teaching('Teaching given'),
  workshop('Workshop / skills'),
  audit('Audit / QI'),
  other('Other');

  const CmeKind(this.label);
  final String label;
}

extension type Cme(Rec r) implements Object {
  String get id => r['id'] as String;
  String get title => r['title'] as String;
  String? get provider => r['provider'] as String?;
  CmeKind get kind => CmeKind.values.byName(r['kind'] as String);
  double get credits => (r['credits'] as num).toDouble();
  DateTime get date => _d(r['date']);
  String? get notes => r['notes'] as String?;
}

enum LogRole {
  observed('Observed'),
  assisted('Assisted'),
  supervised('Supervised'),
  independent('Independent'),
  taught('Taught');

  const LogRole(this.label);
  final String label;
}

extension type LogEntry(Rec r) implements Object {
  String get id => r['id'] as String;
  String get procedure => r['procedure'] as String;
  LogRole get role => LogRole.values.byName(r['role'] as String);
  DateTime get date => _d(r['date']);
  String? get specialty => r['specialty'] as String?;
  String? get supervisor => r['supervisor'] as String?;
  String? get reference => r['reference'] as String?;
  String? get notes => r['notes'] as String?;
}

// ---- formatting -----------------------------------------------------------

String fmtTime(DateTime d) => DateFormat.Hm().format(d);
String fmtDate(DateTime d) => DateFormat('d MMM y').format(d);
String fmtShortDate(DateTime d) => d.year == DateTime.now().year ? DateFormat('d MMM').format(d) : fmtDate(d);
/// For anything that leaves the app or is kept as text: "today" means nothing
/// on paper, so documents always carry the full date.
String fmtStamp(DateTime d) => '${fmtDate(d)}, ${fmtTime(d)}';

/// For the screen only.
String fmtDayTime(DateTime d) => '${fmtDay(d)}, ${fmtTime(d)}';

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

String fmtDay(DateTime d, {DateTime? now}) {
  final a = dayOf(d), b = dayOf(now ?? DateTime.now());
  final diff = (a.difference(b).inHours / 24).round();
  return switch (diff) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    > 1 && < 7 => DateFormat('EEEE').format(d),
    _ => fmtShortDate(d),
  };
}

/// "Today, 06:30" reads wrong after "Taken". Weekdays and months keep their capital.
String midSentence(String s) => s.replaceFirstMapped(RegExp(r'^(Today|Tomorrow|Yesterday)'), (m) => m[1]!.toLowerCase());

String fmtDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int x) => x.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

String fmtBytes(int b) => switch (b) {
      < 1024 => '$b B',
      < 1024 * 1024 => '${(b / 1024).toStringAsFixed(0)} KB',
      < 1024 * 1024 * 1024 => '${(b / 1024 / 1024).toStringAsFixed(1)} MB',
      _ => '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB',
    };

/// 3.0 → "3", 3.456 → "3.46".
String fmtNum(num v, [int dp = 2]) {
  if (v.isNaN || v.isInfinite) return '–';
  final s = v.toStringAsFixed(dp);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}
