/// What a history asks, and how answers become prose.
library;

enum Kind { complaint, hpc, tri, text, vitals, exam }

class Section {
  const Section(this.id, this.title, this.kind, {this.items = const [], this.fields = const []});
  final String id, title;
  final Kind kind;

  /// Yes/no/not-asked chips.
  final List<String> items;
  final List<Field> fields;
}

class Field {
  const Field(this.key, this.label, {this.lines = 1, this.quick = const [], this.normal});
  final String key, label;
  final int lines;

  /// The label without its hint, for the finished document.
  String get name => label.replaceFirst(RegExp(r' \([^)]*\)$'), '');

  /// Tap-to-fill answers. Several can be combined.
  final List<String> quick;

  /// For examination: what "Normal" writes.
  final String? normal;
}

class Complaint {
  const Complaint(this.name, this.ask, {this.assoc = const [], this.flags = const [], this.risks = const []});
  final String name;

  /// Attribute → common answers (the SOCRATES core, tailored).
  final Map<String, List<String>> ask;
  final List<String> assoc, flags, risks;
}

const _onset = ['sudden', 'gradual', 'on waking', 'after exertion'];
const _course = ['constant', 'intermittent', 'worsening', 'improving'];

const complaints = <Complaint>[
  Complaint('Chest pain', {
    'Site': ['central', 'left-sided', 'right-sided', 'epigastric', 'retrosternal'],
    'Onset': ['sudden', 'gradual', 'at rest', 'on exertion'],
    'Character': ['crushing', 'tight', 'sharp', 'burning', 'tearing', 'dull'],
    'Radiation': ['left arm', 'jaw', 'back', 'both arms', 'none'],
    'Course': _course,
    'Worse with': ['exertion', 'deep breath', 'lying flat', 'movement', 'eating'],
    'Better with': ['rest', 'nitrates', 'sitting forward', 'antacids', 'nothing'],
    'Severity': ['mild', 'moderate', 'severe', '10/10'],
  }, assoc: ['Breathlessness', 'Sweating', 'Nausea or vomiting', 'Palpitations', 'Dizziness', 'Cough', 'Fever'],
      flags: ['Syncope', 'Tearing pain to back', 'Haemoptysis', 'Unilateral leg swelling', 'Focal weakness'],
      risks: ['Smoking', 'Hypertension', 'Diabetes', 'High cholesterol', 'Family history of early heart disease', 'Recent immobility or surgery', 'Previous clot']),
  Complaint('Breathlessness', {
    'Onset': ['sudden', 'over hours', 'over days', 'over weeks or months'],
    'Course': _course,
    'Exercise tolerance': ['unlimited', 'one flight of stairs', '100 m', 'breathless at rest'],
    'Worse with': ['exertion', 'lying flat', 'cold air', 'at night', 'dust or pets'],
    'Better with': ['rest', 'sitting up', 'inhaler', 'nothing'],
  }, assoc: ['Cough', 'Sputum', 'Wheeze', 'Chest pain', 'Fever', 'Ankle swelling', 'Orthopnoea', 'Night-time breathlessness', 'Palpitations'],
      flags: ['Haemoptysis', 'Syncope', 'Unable to complete sentences', 'Weight loss', 'Unilateral leg swelling'],
      risks: ['Smoking', 'Asthma or COPD', 'Heart failure', 'Previous clot', 'Occupational exposure', 'TB contact']),
  Complaint('Abdominal pain', {
    'Site': ['epigastric', 'right upper', 'left upper', 'umbilical', 'right iliac fossa', 'left iliac fossa', 'suprapubic', 'loin', 'generalised'],
    'Onset': _onset,
    'Character': ['colicky', 'constant', 'burning', 'sharp', 'dull'],
    'Radiation': ['back', 'groin', 'shoulder tip', 'moved to right iliac fossa', 'none'],
    'Worse with': ['eating', 'movement', 'coughing', 'passing urine'],
    'Better with': ['lying still', 'leaning forward', 'opening bowels', 'antacids', 'nothing'],
    'Severity': ['mild', 'moderate', 'severe'],
  }, assoc: ['Nausea', 'Vomiting', 'Diarrhoea', 'Constipation', 'Fever', 'Loss of appetite', 'Bloating', 'Dysuria', 'Jaundice'],
      flags: ['Vomiting blood', 'Black stools', 'Rectal bleeding', 'Absolute constipation', 'Collapse', 'Weight loss', 'Missed period'],
      risks: ['Previous abdominal surgery', 'Gallstones', 'Alcohol excess', 'NSAID use', 'Peptic ulcer', 'Vascular disease']),
  Complaint('Fever', {
    'Onset': ['today', '2–3 days', 'about a week', 'over 2 weeks'],
    'Pattern': ['continuous', 'intermittent', 'evening rise', 'every other day'],
    'Highest recorded': ['not measured', '38–39 °C', '39–40 °C', 'above 40 °C'],
  }, assoc: ['Rigors', 'Night sweats', 'Cough', 'Sore throat', 'Headache', 'Body aches', 'Rash', 'Dysuria', 'Diarrhoea', 'Vomiting', 'Joint pain'],
      flags: ['Neck stiffness', 'Light hurts eyes', 'Confusion', 'Non-blanching rash', 'Bleeding', 'Seizure', 'Breathlessness', 'Reduced urine'],
      risks: ['Recent travel', 'Sick contacts', 'Mosquito bites', 'Animal contact', 'Immunosuppression', 'Recent procedure or line', 'Unvaccinated']),
  Complaint('Headache', {
    'Site': ['one-sided', 'both sides', 'frontal', 'occipital', 'around one eye'],
    'Onset': ['thunderclap (peak within a minute)', 'over minutes', 'over hours', 'gradual over weeks'],
    'Character': ['throbbing', 'tight band', 'stabbing', 'dull'],
    'Worse with': ['light', 'sound', 'movement', 'coughing or bending', 'lying flat', 'mornings'],
    'Better with': ['dark room', 'sleep', 'simple painkillers', 'nothing'],
    'Severity': ['mild', 'moderate', 'severe', 'worst ever'],
  }, assoc: ['Nausea', 'Vomiting', 'Photophobia', 'Phonophobia', 'Aura', 'Tearing or red eye', 'Nasal congestion'],
      flags: ['Thunderclap onset', 'Neck stiffness', 'Fever', 'Focal weakness', 'Visual loss', 'Confusion', 'Seizure', 'Jaw pain on chewing', 'Recent head injury'],
      risks: ['Migraine', 'Anticoagulants', 'Cancer', 'Immunosuppression', 'Pregnancy or postpartum', 'Family history of aneurysm']),
  Complaint('Cough', {
    'Duration': ['under 3 weeks', '3–8 weeks', 'over 8 weeks'],
    'Type': ['dry', 'productive', 'barking', 'worse at night'],
    'Sputum': ['none', 'clear', 'yellow or green', 'rusty', 'blood-streaked'],
  }, assoc: ['Fever', 'Breathlessness', 'Wheeze', 'Chest pain', 'Runny nose', 'Sore throat', 'Heartburn'],
      flags: ['Haemoptysis', 'Weight loss', 'Night sweats', 'Hoarse voice'],
      risks: ['Smoking', 'TB contact', 'Asthma', 'ACE inhibitor', 'Occupational exposure']),
  Complaint('Collapse or faint', {
    'Before': ['no warning', 'light-headed', 'palpitations', 'on standing', 'after pain or fright', 'on exertion', 'aura'],
    'During': ['pale', 'flushed', 'limp', 'stiff then jerking', 'brief twitching', 'blue'],
    'Duration': ['seconds', '1–2 minutes', 'over 5 minutes', 'not witnessed'],
    'After': ['quick recovery', 'confused', 'drowsy', 'sore muscles'],
  }, assoc: ['Nausea', 'Sweating', 'Visual dimming', 'Incontinence', 'Tongue biting', 'Injury'],
      flags: ['Chest pain', 'Breathlessness', 'During exertion', 'While lying flat', 'New focal weakness', 'Headache before'],
      risks: ['Heart disease', 'Epilepsy', 'Family history of sudden death', 'New medication', 'Diabetes on insulin']),
  Complaint('Weakness or stroke symptoms', {
    'Last seen well': [],
    'Side': ['right', 'left', 'both'],
    'Affects': ['face', 'arm', 'leg', 'speech', 'vision', 'balance'],
    'Course': ['sudden, now fixed', 'resolved', 'stuttering', 'gradual'],
  }, assoc: ['Headache', 'Vomiting', 'Vertigo', 'Double vision', 'Numbness', 'Difficulty swallowing'],
      flags: ['Reduced consciousness', 'Seizure at onset', 'Neck pain', 'Bladder or bowel change', 'Recent head injury'],
      risks: ['Atrial fibrillation', 'Hypertension', 'Diabetes', 'Previous stroke or TIA', 'Smoking', 'Anticoagulants', 'Recent surgery']),
  Complaint('Vomiting or diarrhoea', {
    'Duration': ['hours', '1–3 days', 'about a week', 'over 2 weeks'],
    'Vomiting': ['none', '1–3 a day', 'over 5 a day', 'after food', 'projectile'],
    'Stool': ['normal', 'loose', 'watery', 'bloody', 'mucus'],
    'Fluids': ['keeping fluids down', 'small sips only', 'nothing stays down'],
  }, assoc: ['Abdominal cramps', 'Fever', 'Loss of appetite', 'Tenesmus'],
      flags: ['Blood in vomit', 'Bilious vomiting', 'Bloody stool', 'Reduced urine', 'Drowsiness', 'Severe abdominal pain'],
      risks: ['Sick contacts', 'Recent travel', 'Unsafe water or street food', 'Recent antibiotics', 'Immunosuppression']),
  Complaint('Urinary symptoms', {
    'Main problem': ['burning', 'frequency', 'urgency', 'cannot pass urine', 'poor stream', 'blood in urine'],
    'Onset': _onset,
    'Pain': ['suprapubic', 'loin', 'loin to groin', 'none'],
  }, assoc: ['Fever', 'Rigors', 'Nausea', 'Nocturia', 'Discharge', 'Incontinence'],
      flags: ['Visible blood without pain', 'Loin pain with fever', 'Unable to pass urine', 'Leg weakness or saddle numbness'],
      risks: ['Pregnancy', 'Diabetes', 'Kidney stones', 'Catheter', 'Enlarged prostate']),
  Complaint('Back pain', {
    'Site': ['lumbar', 'thoracic', 'cervical', 'sacral', 'loin'],
    'Onset': ['sudden', 'gradual', 'after lifting', 'after a fall'],
    'Radiation': ['buttock', 'below the knee', 'both legs', 'none'],
    'Worse with': ['movement', 'rest', 'night', 'coughing', 'sitting'],
    'Better with': ['rest', 'movement', 'painkillers'],
  }, assoc: ['Leg numbness', 'Leg tingling', 'Morning stiffness over 30 min', 'Fever'],
      flags: ['Saddle numbness', 'Bladder or bowel change', 'Bilateral leg weakness', 'Weight loss', 'Night pain', 'Trauma'],
      risks: ['Cancer', 'Steroid use', 'Osteoporosis', 'IV drug use', 'TB', 'Age over 50 with new pain']),
  Complaint('Joint pain', {
    'Joints': ['one joint', '2–4 joints', 'many joints', 'small joints of hands', 'knee', 'hip', 'big toe'],
    'Onset': _onset,
    'Pattern': ['symmetrical', 'asymmetrical', 'moving from joint to joint'],
    'Stiffness': ['none', 'under 30 min', 'over 1 hour'],
  }, assoc: ['Swelling', 'Redness', 'Rash', 'Eye redness', 'Mouth ulcers', 'Fatigue', 'Diarrhoea'],
      flags: ['Fever', 'Unable to bear weight', 'Hot swollen single joint', 'Weight loss'],
      risks: ['Gout', 'Psoriasis', 'Recent infection', 'Family history of arthritis', 'Injury', 'Prosthetic joint']),
  Complaint('Vaginal bleeding', {
    'Timing': ['heavy periods', 'between periods', 'after intercourse', 'after menopause', 'in pregnancy'],
    'Amount': ['spotting', 'like a period', 'soaking a pad an hour', 'clots'],
    'Pain': ['none', 'cramping', 'one-sided', 'severe'],
  }, assoc: ['Dizziness', 'Discharge', 'Fever', 'Passing tissue'],
      flags: ['Collapse', 'Shoulder tip pain', 'Positive pregnancy test', 'Reduced fetal movements'],
      risks: ['Previous ectopic', 'IUD', 'Anticoagulants', 'Abnormal smear', 'Fibroids']),
  Complaint('Unwell child', {
    'Duration': ['hours', '1–2 days', '3–5 days', 'over 5 days'],
    'Feeding': ['normal', 'about half', 'refusing'],
    'Wet nappies or urine': ['normal', 'reduced', 'none for 12 h'],
    'Activity': ['playing', 'quieter', 'drowsy', 'irritable'],
  }, assoc: ['Fever', 'Cough', 'Runny nose', 'Vomiting', 'Diarrhoea', 'Rash', 'Ear pulling'],
      flags: ['Fast or laboured breathing', 'Blue lips', 'Non-blanching rash', 'Seizure', 'Hard to wake', 'Bulging fontanelle', 'Bilious vomiting'],
      risks: ['Born early', 'Not fully vaccinated', 'Sick contacts', 'Known heart or lung disease']),
];

const _systems = Section('exam', 'Examination', Kind.exam, items: [
  'Pallor', 'Jaundice', 'Cyanosis', 'Clubbing', 'Lymphadenopathy', 'Oedema', 'Dehydration', //
], fields: [
  Field('general', 'General', lines: 2, normal: 'Comfortable at rest, alert and oriented. Well perfused.'),
  Field('cvs', 'Cardiovascular', lines: 2, normal: 'Pulse regular. JVP not raised. S1 and S2 heard, no murmurs. No peripheral oedema.'),
  Field('resp', 'Respiratory', lines: 2, normal: 'Trachea central. Chest expansion equal. Resonant. Vesicular breath sounds throughout, no added sounds.'),
  Field('abdo', 'Abdomen', lines: 2, normal: 'Soft, non-tender. No organomegaly or masses. Bowel sounds present.'),
  Field('neuro', 'Neurological', lines: 2, normal: 'GCS 15. Cranial nerves intact. Tone, power, reflexes, sensation and coordination normal. Plantars downgoing.'),
  Field('msk', 'Musculoskeletal and skin', lines: 2, normal: 'No joint swelling or deformity. Full range of movement. No rash.'),
]);

const sections = <String, Section>{
  'pc': Section('pc', 'Complaint', Kind.complaint, fields: [Field('duration', 'For how long'), Field('own', 'In the patient’s words', lines: 2)]),
  'hpc': Section('hpc', 'Present illness', Kind.hpc),
  'pmh': Section('pmh', 'Past history', Kind.tri, items: [
    'Diabetes', 'Hypertension', 'Heart disease', 'Stroke or TIA', 'Asthma', 'COPD', 'Tuberculosis', 'Epilepsy', 'Kidney disease', //
    'Liver disease', 'Thyroid disease', 'Cancer', 'Clots', 'Bleeding disorder', 'Mental illness',
  ], fields: [
    Field('pmh', 'Details', lines: 2),
    Field('psh', 'Operations and anaesthetics', lines: 2, quick: ['None', 'No problems with anaesthesia']),
    Field('transfusion', 'Blood transfusions', quick: ['Never', 'Yes, no reaction']),
  ]),
  'dh': Section('dh', 'Drugs and allergies', Kind.text, fields: [
    Field('allergies', 'Allergies and reaction', lines: 2, quick: ['No known drug allergies', 'Penicillin', 'Sulfa', 'NSAIDs']),
    Field('meds', 'Regular medicines (name, dose, frequency)', lines: 4, quick: ['None']),
    Field('otc', 'Over the counter, herbal, recreational', quick: ['None']),
  ]),
  'fh': Section('fh', 'Family history', Kind.tri, items: [
    'Heart disease under 60', 'Sudden death', 'Diabetes', 'Hypertension', 'Stroke', 'Cancer', 'Clots', 'Epilepsy', 'Mental illness', //
  ], fields: [Field('fh', 'Details', lines: 2)]),
  'sh': Section('sh', 'Social history', Kind.text, fields: [
    Field('smoking', 'Smoking', quick: ['Never', 'Ex-smoker', 'Current', 'Chews tobacco']),
    Field('alcohol', 'Alcohol', quick: ['None', 'Occasional', 'Daily']),
    Field('drugs', 'Recreational drugs', quick: ['None']),
    Field('job', 'Occupation'),
    Field('home', 'Home and support', quick: ['Lives alone', 'With family', 'Care home', 'Stairs at home']),
    Field('function', 'Function', quick: ['Independent', 'Needs help with washing', 'Uses a stick', 'Bedbound']),
    Field('travel', 'Travel and contacts', quick: ['No recent travel']),
    Field('other', 'Anything else', lines: 2),
  ]),
  'ros': Section('ros', 'Systems review', Kind.tri, items: [
    'Weight loss', 'Loss of appetite', 'Fatigue', 'Night sweats', 'Chest pain', 'Palpitations', 'Breathlessness', 'Cough', 'Haemoptysis', //
    'Nausea or vomiting', 'Heartburn', 'Difficulty swallowing', 'Change in bowel habit', 'Rectal bleeding', 'Dysuria', 'Haematuria', 'Nocturia',
    'Headache', 'Visual change', 'Dizziness', 'Weakness', 'Numbness', 'Joint pain', 'Rash', 'Low mood', 'Poor sleep',
  ]),
  'obs': Section('obs', 'Obstetric and gynae', Kind.text, fields: [
    Field('lmp', 'Last menstrual period'),
    Field('cycle', 'Cycle', quick: ['Regular', 'Irregular', 'Post-menopausal']),
    Field('gpal', 'Gravida / para / abortions / living', quick: ['G0 P0']),
    Field('pregnancies', 'Previous pregnancies and deliveries', lines: 3),
    Field('current', 'This pregnancy: gestation, scans, bookings', lines: 3),
    Field('movements', 'Fetal movements', quick: ['Normal', 'Reduced', 'Not yet felt']),
    Field('contraception', 'Contraception', quick: ['None', 'Combined pill', 'IUD', 'Implant', 'Condoms', 'Sterilised']),
    Field('smear', 'Cervical screening', quick: ['Up to date, normal', 'Never']),
  ]),
  'paeds': Section('paeds', 'Birth and development', Kind.text, fields: [
    Field('informant', 'History from', quick: ['Mother', 'Father', 'Grandparent']),
    Field('birth', 'Birth', lines: 2, quick: ['Term', 'Preterm', 'Vaginal', 'Caesarean', 'Cried at birth', 'Neonatal unit']),
    Field('weight', 'Birth weight'),
    Field('feeding', 'Feeding', quick: ['Breast', 'Formula', 'Mixed', 'Weaned']),
    Field('milestones', 'Milestones', quick: ['Appropriate for age', 'Delayed speech', 'Delayed motor']),
    Field('vaccines', 'Immunisation', quick: ['Up to date', 'Incomplete', 'Card not seen']),
    Field('school', 'Nursery or school'),
    Field('household', 'Household and safeguarding', lines: 2),
  ]),
  'psych': Section('psych', 'Mental state', Kind.tri, items: [
    'Low mood', 'Loss of interest', 'Poor sleep', 'Poor appetite', 'Anxiety', 'Panic attacks', 'Elevated mood', 'Hearing voices', 'Paranoid ideas', //
    'Thoughts of self-harm', 'Suicidal plans', 'Thoughts of harming others', 'Alcohol misuse', 'Drug misuse',
  ], fields: [
    Field('appearance', 'Appearance and behaviour', lines: 2),
    Field('speech', 'Speech', quick: ['Normal rate and volume', 'Pressured', 'Slow', 'Mute']),
    Field('mood', 'Mood and affect', quick: ['Euthymic', 'Low', 'Elated', 'Flat', 'Labile']),
    Field('thought', 'Thought form and content', lines: 2),
    Field('cognition', 'Cognition', quick: ['Oriented in time, place and person']),
    Field('insight', 'Insight', quick: ['Full', 'Partial', 'None']),
    Field('risk', 'Risk and protective factors', lines: 3),
  ]),
  'trauma': Section('trauma', 'Mechanism and primary survey', Kind.text, fields: [
    Field('mechanism', 'Mechanism, time and place', lines: 3),
    Field('ample', 'Last meal, tetanus, events', lines: 2),
    Field('airway', 'Airway and C-spine', quick: ['Patent', 'Collar in place']),
    Field('breathing', 'Breathing', quick: ['Equal air entry', 'Reduced on right', 'Reduced on left']),
    Field('circulation', 'Circulation', quick: ['Warm peripheries', 'No external bleeding', 'Pelvis stable']),
    Field('disability', 'Disability', quick: ['GCS 15', 'Pupils equal and reactive']),
    Field('exposure', 'Exposure and secondary survey', lines: 3),
    Field('fast', 'FAST', quick: ['Negative', 'Positive', 'Not done']),
  ]),
  'vitals': Section('vitals', 'Observations', Kind.vitals, fields: [
    Field('hr', 'Pulse /min'),
    Field('bp', 'BP mmHg'),
    Field('rr', 'Resp rate /min'),
    Field('spo2', 'SpO₂ %'),
    Field('o2', 'On oxygen'),
    Field('temp', 'Temp °C'),
    Field('gcs', 'GCS'),
    Field('glucose', 'Glucose'),
    Field('weight', 'Weight kg'),
    Field('height', 'Height cm'),
    Field('pain', 'Pain /10'),
  ]),
  'exam': _systems,
  'plan': Section('plan', 'Impression and plan', Kind.text, fields: [
    Field('summary', 'Summary in one line', lines: 2),
    Field('impression', 'Impression', lines: 2),
    Field('ddx', 'Differentials', lines: 3),
    Field('ix', 'Investigations', lines: 3),
    Field('plan', 'Management plan', lines: 4),
    Field('told', 'Explained to patient or family', lines: 2),
  ]),
};

class Template {
  const Template(this.id, this.name, this.about, this.sections);
  final String id, name, about;
  final List<String> sections;
}

const templates = [
  Template('medical', 'Medical', 'Full adult clerking', ['pc', 'hpc', 'pmh', 'dh', 'fh', 'sh', 'ros', 'vitals', 'exam', 'plan']),
  Template('surgical', 'Surgical', 'With operative history up front', ['pc', 'hpc', 'pmh', 'dh', 'sh', 'vitals', 'exam', 'plan']),
  Template('focused', 'Focused', 'Clinic or emergency, one problem', ['pc', 'hpc', 'dh', 'vitals', 'exam', 'plan']),
  Template('paeds', 'Paediatric', 'Birth, development, vaccines', ['pc', 'hpc', 'paeds', 'pmh', 'dh', 'fh', 'vitals', 'exam', 'plan']),
  Template('obs', 'Obs and gynae', 'Menstrual and pregnancy history', ['pc', 'hpc', 'obs', 'pmh', 'dh', 'fh', 'sh', 'vitals', 'exam', 'plan']),
  Template('psych', 'Psychiatric', 'Mental state and risk', ['pc', 'hpc', 'psych', 'pmh', 'dh', 'fh', 'sh', 'vitals', 'plan']),
  Template('trauma', 'Trauma', 'Mechanism and ABCDE', ['trauma', 'vitals', 'pmh', 'dh', 'exam', 'plan']),
];

Template templateById(String id) => templates.firstWhere((t) => t.id == id, orElse: () => templates.first);
Complaint? complaintByName(String n) => complaints.where((c) => c.name == n).firstOrNull;

/// Answers. Serialised as JSON; unknown keys survive a round trip.
class Answers {
  Answers([Map<String, dynamic>? j]) {
    (j?['text'] as Map?)?.forEach((k, v) => text[k as String] = v as String);
    (j?['tri'] as Map?)?.forEach((k, v) => tri[k as String] = (v as Map).cast<String, int>());
    complaintNames.addAll(((j?['complaints'] as List?) ?? const []).cast<String>());
  }

  /// `section.field` → free text.
  final Map<String, String> text = {};

  /// `section` or `hpc.<complaint>.<assoc|flags|risks>` → item → 1 present, -1 denied.
  final Map<String, Map<String, int>> tri = {};
  final List<String> complaintNames = [];

  Map<String, dynamic> toJson() => {'text': text, 'tri': tri, 'complaints': complaintNames};

  String get(String k) => text[k]?.trim() ?? '';
  int state(String group, String item) => tri[group]?[item] ?? 0;

  /// not asked → present → denied → not asked
  void cycle(String group, String item) {
    final m = tri[group] ??= {};
    switch (m[item] ?? 0) {
      case 0:
        m[item] = 1;
      case 1:
        m[item] = -1;
      default:
        m.remove(item);
    }
  }

  void denyRest(String group, List<String> items) {
    final m = tri[group] ??= {};
    for (final i in items) {
      m[i] ??= -1;
    }
  }

  List<String> having(String group, int v) => [for (final e in (tri[group] ?? const {}).entries) if (e.value == v) e.key];

  bool touched(String sectionId) =>
      text.entries.any((e) => e.key.startsWith('$sectionId.') && e.value.trim().isNotEmpty) ||
      tri.entries.any((e) => (e.key == sectionId || e.key.startsWith('$sectionId.')) && e.value.isNotEmpty) ||
      (sectionId == 'pc' && complaintNames.isNotEmpty);
}

typedef DocSection = ({String title, List<String> lines});

String _list(List<String> x) {
  final l = [for (final s in x) lowerFirst(s)];
  return l.length < 2 ? l.join() : '${l.sublist(0, l.length - 1).join(', ')} and ${l.last}';
}

/// "Chest pain" → "chest pain", but "COPD", "TB contact" and "HIV" stay put.
String lowerFirst(String s) =>
    s.length > 1 && s[1] == s[1].toLowerCase() && s[1] != ' ' ? s[0].toLowerCase() + s.substring(1) : s;

String _orList(List<String> x) {
  final l = [for (final s in x) lowerFirst(s)];
  return l.length < 2 ? l.join() : '${l.sublist(0, l.length - 1).join(', ')} or ${l.last}';
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String _stop(String s) => s.isEmpty || RegExp(r'[.!?:]$').hasMatch(s) ? s : '$s.';

/// Turns answers into the document that gets exported. Only what was asked is
/// written: an untouched chip never becomes a negative.
List<DocSection> compose(Template t, Answers a) {
  final out = <DocSection>[];
  void add(String title, List<String> lines) {
    final l = lines.where((s) => s.trim().isNotEmpty).toList();
    if (l.isNotEmpty) out.add((title: title, lines: l));
  }

  for (final id in t.sections) {
    final s = sections[id]!;
    switch (s.kind) {
      case Kind.complaint:
        final names = _list(a.complaintNames);
        final d = a.get('pc.duration');
        add('Presenting complaint', [
          if (names.isNotEmpty) _stop('${_cap(names)}${d.isEmpty ? '' : ' for $d'}') else if (d.isNotEmpty) _stop('Duration: $d'),
          if (a.get('pc.own').isNotEmpty) '“${a.get('pc.own')}”',
        ]);
      case Kind.hpc:
        final lines = <String>[];
        for (final n in a.complaintNames) {
          final c = complaintByName(n);
          if (c == null) continue;
          final bits = [
            for (final k in c.ask.keys)
              if (a.get('hpc.$n.$k').isNotEmpty) '${lowerFirst(k)}: ${a.get('hpc.$n.$k')}'
          ];
          if (bits.isNotEmpty) lines.add('$n. ${_stop(_cap(bits.join('; ')))}');
          final yes = a.having('hpc.$n.assoc', 1), no = a.having('hpc.$n.assoc', -1);
          final red = a.having('hpc.$n.flags', 1), noRed = a.having('hpc.$n.flags', -1);
          if (yes.isNotEmpty) lines.add('Associated with ${_list(yes)}.');
          if (red.isNotEmpty) lines.add('RED FLAGS PRESENT: ${_list(red)}.');
          if (no.isNotEmpty || noRed.isNotEmpty) lines.add('No ${_orList([...no, ...noRed])}.');
          final r = a.having('hpc.$n.risks', 1), nr = a.having('hpc.$n.risks', -1);
          if (r.isNotEmpty) lines.add('Risk factors: ${_list(r)}.');
          if (nr.isNotEmpty) lines.add('Not present: ${_list(nr)}.');
        }
        lines.add(_stop(a.get('hpc.story')));
        add('History of presenting complaint', lines);
      case Kind.tri || Kind.exam:
        final yes = a.having(id, 1), no = a.having(id, -1);
        add(s.title, [
          if (yes.isNotEmpty) '${s.kind == Kind.exam ? 'Present' : 'Yes'}: ${_list(yes)}.',
          if (no.isNotEmpty) 'No ${_orList(no)}.',
          for (final f in s.fields)
            if (a.get('$id.${f.key}').isNotEmpty) '${f.name}: ${_stop(a.get('$id.${f.key}'))}',
        ]);
      case Kind.vitals:
        final v = [
          for (final f in s.fields)
            if (a.get('$id.${f.key}').isNotEmpty) '${f.label} ${a.get('$id.${f.key}')}'
        ];
        add(s.title, [v.join('   ')]);
      case Kind.text:
        add(s.title, [
          for (final f in s.fields)
            if (a.get('$id.${f.key}').isNotEmpty) '${f.name}: ${_stop(a.get('$id.${f.key}'))}',
        ]);
    }
  }
  return out;
}

String composeText(List<DocSection> d, {String? header}) => [
      if (header != null && header.isNotEmpty) '$header\n',
      for (final s in d) '${s.title.toUpperCase()}\n${s.lines.join('\n')}\n',
    ].join('\n').trim();
