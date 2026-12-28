import '../../data/lab_names.dart';
import '../../data/labs.dart';
import '../../data/models.dart';
import 'claims.dart';
import 'draft.dart';
import 'ward_model.dart';

/// Ways a handover and the chart can disagree. These describe the text, never
/// the patient's care: nothing here says what to do.
enum Issue {
  omission('Not mentioned'),
  contradiction('Doesn’t match'),
  outdated('Out of date'),
  unsupported('Not in the chart'),
  identity('Another patient?');

  const Issue(this.label);
  final String label;
}

class Finding {
  Finding(this.issue, this.key, this.title, {this.evidence = const [], this.refs = const [], this.critical = false, this.line, this.add});
  final Issue issue;

  /// Stable while the same thing is wrong, so "not relevant" sticks to it.
  final String key;
  final String title;

  /// What the chart says, in the chart's words.
  final List<String> evidence;
  final List<String> refs;
  final bool critical;

  /// The line it is about.
  final String? line;

  /// Accepting puts this line in (or in place of the one it replaces).
  final Line? add;
}

/// Compares a handover with the chart it is about. Works from the words, so a
/// typed or edited line is checked as closely as a drafted one, as far as its
/// wording is understood. [read] collects the lines that were, so that the rest
/// can be shown as not checked instead of passing for correct.
List<Finding> check(List<Line> lines, WardPatient w, {required DateTime now, required Duration limit, bool si = false, List<Patient> others = const [], Set<String> people = const {}, Set<String>? read}) {
  final out = <Finding>[], p = w.p;
  final fresh = {for (final l in draftLines(w, now: now, limit: limit, si: si)) l.id: l};
  final text = lines.map((l) => l.text).join('\n'), low = text.toLowerCase();
  final has = {for (final l in lines) l.id};
  final me = 'patients:${p.id}';

  // ---- who ----
  final own = {...p.name.toLowerCase().split(RegExp(r'\s+')), for (final x in people) ...x.toLowerCase().split(RegExp(r'\s+'))};
  for (final o in others) {
    if (o.id == p.id) continue;
    final parts = o.name.toLowerCase().split(RegExp(r'\s+'));
    final last = parts.last;
    // \b doesn't know accented letters, so "Contrivé" needs its own idea of where a word ends.
    bool says(String s) => RegExp('(?<![\\p{L}\\d])${RegExp.escape(s)}(?![\\p{L}\\d])', unicode: true).hasMatch(low);
    final named = says(o.name.toLowerCase()) || (parts.length > 1 && last.length > 2 && !own.contains(last) && says(last));
    final number = o.mrn != null && o.mrn != p.mrn && low.contains(o.mrn!.toLowerCase());
    final bed = o.bed != null && o.bed != p.bed && o.ward == p.ward && RegExp('\\bbed\\s?${RegExp.escape(o.bed!.toLowerCase())}\\b').hasMatch(low);
    if (named || number || bed) {
      out.add(Finding(Issue.identity, 'identity:${o.id}', 'This mentions ${named ? o.name : number ? 'record number ${o.mrn}' : 'bed ${o.bed}'}, a different patient',
          evidence: ['This handover is for ${[p.name, ?p.mrn, p.place].where((s) => s.isNotEmpty).join(', ')}'], refs: [me], critical: true, line: _where(lines, named ? last : number ? o.mrn! : 'bed')));
    }
  }
  final age = int.tryParse(RegExp(r'^\d+').firstMatch(p.age ?? '')?[0] ?? '');
  if (age != null && (p.age!.endsWith('y') || RegExp(r'^\d+$').hasMatch(p.age!))) {
    final m = RegExp(r'\b(\d{1,3})\s?-?(?:(?:y/?o|yrs?|years?(?:[\s-]old)?|y)\b|(?:man|woman|male|female|lady|gentleman)\b)').firstMatch(low) ?? RegExp(r'(?:^|\ban? |, )(\d{2,3})(?:M|F|W)\b', multiLine: true).firstMatch(text) ??
        RegExp('${RegExp.escape(p.name)}\\s*\\((\\d{1,3})\\)', caseSensitive: false).firstMatch(text);
    if (m != null && int.parse(m[1]!) != age && int.parse(m[1]!) > 1) {
      out.add(Finding(Issue.identity, 'age', 'Age ${m[1]} here, ${p.age} in the chart', evidence: ['${p.name}, ${p.age}'], refs: [me], critical: true, line: _where(lines, m[0]!.trim())));
    }
  }

  // ---- how sick ----
  // Every mention counts: a typed "stable" under a drafted "Unstable" is the slip to catch.
  final said = <(Line, String)>[
    for (final l in lines)
      if (((l.section == Sect.illness ? RegExp(r'(?<!\b(?:not|no longer|was|previously)\s+)\b(unstable|watcher|stable)\b') : null)?.firstMatch(l.text.toLowerCase().trim()) ??
              RegExp(r'\b(?:severity|status|currently|remains|patient is|is now)\s*:?\s*(unstable|watcher|stable)\b').firstMatch(l.text.toLowerCase()))?[1]
          case final x?)
        (l, x)
  ];
  final evidence = ['Chart: ${p.severity.label}${_dated(p.reviewed('severity'), now)}'];
  read?.addAll(said.map((x) => x.$1.id));
  if (said.isEmpty) {
    out.add(Finding(Issue.omission, 'severity', 'Illness severity isn’t given', evidence: evidence, refs: [me], critical: p.severity != Severity.stable, add: fresh['field:severity']));
  } else if (said.where((x) => x.$2 != p.severity.name).firstOrNull case (final l, final x)) {
    out.add(Finding(Issue.contradiction, 'severity', '“${_cap(x)}” here, “${p.severity.label}” in the chart', evidence: evidence, refs: [me], critical: true, line: l.id, add: fresh['field:severity']));
  }

  // ---- allergies ----
  final none = RegExp(r'\b(?:nkda|nkma|(?:no|nil|denies|denies any) (?:known )?(?:drug )?allerg\w*|allerg\w*\s*:?\s*(?:none|nil|no known)\w*|not allergic to any\w*)', caseSensitive: false);
  final chartNone = p.allergies != null && RegExp(r'^\s*(?:nkda|nkma|none|nil|no )', caseSensitive: false).hasMatch(p.allergies!);
  final about = lines.where((l) => RegExp(r'\b(?:allerg|nkda|nkma)', caseSensitive: false).hasMatch(l.text)).toList();
  read?.addAll(about.map((l) => l.id));
  if (about.isEmpty) {
    out.add(p.allergies == null
        ? Finding(Issue.omission, 'allergies', 'Allergies aren’t mentioned, and none are recorded either way', refs: [me], add: fresh['field:allergies'])
        : Finding(Issue.omission, 'allergies', 'Allergies aren’t mentioned', evidence: ['Chart: ${p.allergies}'], refs: [me], critical: !chartNone, add: fresh['field:allergies']));
  }
  for (final l in about) {
    // "Penicillin given, allergic to latex" says nothing about penicillin; "can't have penicillin, allergic" does.
    final avoid = RegExp(r'\b(?:can.?t have|cannot have|reacts? to|avoid|not to have|never give)\b', caseSensitive: false).hasMatch(l.text);
    final said = RegExp(avoid ? r'[^\n.;]*(?:allerg|nkda|nkma)[^\n.]*' : r'[^\n.;,]*(?:allerg|nkda|nkma)[^\n.]*', caseSensitive: false).allMatches(l.text).map((m) => m[0]).join(' ');
    final saysNone = none.hasMatch(l.text), saysUnknown = RegExp(r'not recorded|not known|unknown|not asked', caseSensitive: false).hasMatch(said);
    if (p.allergies == null) {
      if (saysUnknown) continue;
      out.add(Finding(Issue.unsupported, 'allergies', 'The chart has nothing about allergies', evidence: ['Here: ${l.text}'], refs: [me], critical: true, line: l.id));
      break;
    }
    final chart = _agents(p.allergies!), here = _agents(said);
    if (chartNone ? !saysNone : saysNone || saysUnknown || chart.any((x) => !here.any((y) => x == y || within1(x, y)))) {
      out.add(Finding(Issue.contradiction, 'allergies', 'Allergies here don’t match the chart', evidence: ['Chart: ${p.allergies}', 'Here: ${l.text}'], refs: [me], critical: true, line: l.id, add: fresh['field:allergies']));
      break;
    }
  }

  // ---- diagnosis and plan ----
  if (p.diagnosis != null && !has.contains('field:diagnosis') && _cover(p.diagnosis!, low) < .5 && !_shortened(p.diagnosis!, text)) {
    out.add(Finding(Issue.omission, 'diagnosis', 'The main diagnosis isn’t mentioned', evidence: ['Chart: ${p.diagnosis}'], refs: [me], critical: true, add: fresh['field:diagnosis']));
  }
  final planLine = lines.where((l) => l.id == 'field:plan').firstOrNull ?? lines.where((l) => l.section == Sect.plan).firstOrNull;
  if (planLine == null) {
    if (p.plan != null && _cover(p.plan!, low) < .5) {
      out.add(Finding(Issue.omission, 'plan', 'The current plan isn’t mentioned', evidence: ['Chart: ${p.plan!.split('\n').first}'], refs: [me], critical: p.severity != Severity.stable, add: fresh['field:plan']));
    }
  } else {
    final f = freshness(p.plan, p.reviewed('plan'), now, limit);
    if (p.plan == null && !RegExp(r'not recorded').hasMatch(planLine.text)) {
      out.add(Finding(Issue.unsupported, 'plan', 'The chart has no plan written down', evidence: ['Here: ${planLine.text}'], refs: [me], line: planLine.id));
    } else if (f == Fresh.stale || f == Fresh.undated) {
      out.add(Finding(Issue.outdated, 'plan-age', f == Fresh.stale ? 'The plan was last reviewed ${ago(p.reviewed('plan')!, now)} ago' : 'Nobody knows when this plan was last reviewed',
          evidence: ['Chart: ${p.plan!.split('\n').first}${_dated(p.reviewed('plan'), now)}'], refs: [me], line: planLine.id));
    }
  }

  // ---- results ----
  final claims = [for (final l in lines) for (final c in labClaims(l.text)) (l, c)];
  for (final (l, c) in claims) {
    final all = [for (final r in w.results) if (r.test == c.test.key) r];
    final show = c.quote;
    if (all.isEmpty) {
      out.add(Finding(Issue.unsupported, 'lab:${c.test.key}:${c.value}', 'No ${midSentence(c.test.name)} result in the chart', evidence: ['Here: $show'], line: l.id, critical: true));
      continue;
    }
    final lab = w.labs.firstWhere((x) => x.test.key == c.test.key);
    final latestText = 'Latest: ${labText(lab, si, now)}';
    final hit = all.where((r) => agrees(c, r.value)).firstOrNull;
    if (!c.current) {
      if (hit == null) {
        out.add(Finding(Issue.contradiction, 'lab:${c.test.key}:${c.value}', 'No ${midSentence(c.test.name)} result of ${fmtNum(c.value, 4)} in the chart', evidence: ['Here: $show', latestText], refs: ['labs:${lab.last.id}'], line: l.id, critical: true, add: _swap(l, fresh)));
      }
      continue;
    }
    if (agrees(c, lab.last.value)) continue;
    if (wrongUnit(c, lab.last.value)) {
      out.add(Finding(Issue.contradiction, 'lab:${c.test.key}:${c.value}', '${lab.test.name} has the wrong unit', evidence: ['Here: $show', latestText], refs: ['labs:${lab.last.id}'], line: l.id, critical: true, add: _swap(l, fresh)));
    } else if (hit != null) {
      out.add(Finding(Issue.outdated, 'lab:${c.test.key}:${c.value}', 'There is a newer ${midSentence(lab.test.name)}',
          evidence: ['Here: $show, taken ${clock(hit.taken, now)}', latestText], refs: ['labs:${lab.last.id}', 'labs:${hit.id}'], line: l.id, critical: true, add: _swap(l, fresh)));
    } else {
      out.add(Finding(Issue.contradiction, 'lab:${c.test.key}:${c.value}', '${lab.test.name} doesn’t match any result', evidence: ['Here: $show', latestText], refs: ['labs:${lab.last.id}'], line: l.id, critical: true, add: _swap(l, fresh)));
    }
  }
  // "33 is the newest bicarbonate (26 last time)": reading the 26 isn't reading the line.
  int numbers(String s) => RegExp(r'(?<![\w.:/^])\d+(?:\.\d+)?(?![\w:/^]|\.\d)').allMatches(s).length;
  read?.addAll([for (final l in lines) if (claims.where((x) => x.$1 == l).length case final n when n > 0 && (!l.own && !l.edited || n >= numbers(l.text))) l.id]);
  final quoted = {for (final (_, c) in claims) c.test.key};
  for (final lab in w.labs) {
    if (quoted.contains(lab.test.key) || has.contains('lab:${lab.test.key}')) continue;
    // Named, but not in words that could be read: that line is shown as not checked, not as missing.
    if (lines.any((l) => namesTest(l.text, lab.test.key))) continue;
    final recent = now.difference(lab.last.taken) <= limit;
    if (lab.flag.critical || (lab.flag.abnormal && recent)) {
      out.add(Finding(Issue.omission, 'lab:${lab.test.key}', '${lab.test.name} ${lab.flag.critical ? 'is far outside the usual range and ' : ''}isn’t mentioned',
          evidence: [labText(lab, si, now)], refs: ['labs:${lab.last.id}'], critical: lab.flag.critical, add: fresh['lab:${lab.test.key}']));
    }
  }

  // ---- jobs ----
  // Something already questioned as another patient's isn't also a missing job.
  final spoken = {for (final f in out) if (f.issue == Issue.identity) ?f.line};
  final all = [...w.jobs];
  for (final t in all) {
    final about = _jobLines(t, lines);
    spoken.addAll(about.map((l) => l.id));
    // "Peak flow chart ticked off" names the job, but what it says about it was guessed. That isn't checking it.
    bool plain(Line l) => !l.own || _status(l, stated: true) != null || _onlyTitle(l, t);
    read?.addAll(about.where(plain).map((l) => l.id));
    // Of several lines on one job, the one that says it's done is the one to check.
    final l = about.where((l) => _status(l) == JobState.done).firstOrNull ?? about.firstOrNull;
    final s = jobState(t, now), ref = ['tasks:${t.id}'], chart = 'Chart: ${jobText(t, now)}';
    if (s == JobState.done) {
      if (l != null && _status(l) == JobState.todo) {
        out.add(Finding(Issue.outdated, 'job:${t.id}', '“${t.title}” is done, but still listed as to do', evidence: [chart], refs: ref, line: l.id, add: fresh['task:${t.id}']));
      }
      continue;
    }
    if (l == null) {
      out.add(Finding(Issue.omission, 'job:${t.id}', '“${t.title}” isn’t mentioned', evidence: [chart], refs: ref, critical: t.urgent || s != JobState.todo || t.test != null, add: fresh['task:${t.id}']));
      continue;
    }
    if (_status(l) == JobState.done) {
      out.add(Finding(Issue.contradiction, 'job:${t.id}', '“${t.title}” is called done here, but the chart doesn’t say so', evidence: [chart], refs: ref, critical: true, line: l.id, add: fresh['task:${t.id}']));
    } else if (w.answer(t) case final r?) {
      out.add(Finding(Issue.outdated, 'answer:${t.id}', 'A result has come in for “${t.title}”', evidence: ['${labByKey[r.test]!.name} ${showLab(labByKey[r.test]!, r.value, si)}, taken ${clock(r.taken, now)}', chart], refs: [...ref, 'labs:${r.id}'], line: l.id));
    } else if (s == JobState.unknown && plain(l) && !about.any((l) => RegExp(r'no word|not known|unknown|unsure|not sure|don.t know|can.?t (?:tell|say)|nobody|either way|\?').hasMatch(l.text.toLowerCase()))) {
      out.add(Finding(Issue.outdated, 'word:${t.id}', '“${t.title}” is past its time and nobody has said whether it was done', evidence: [chart], refs: ref, critical: t.urgent, line: l.id, add: fresh['task:${t.id}']));
    }
  }
  for (final l in lines.where((l) => l.own && !spoken.contains(l.id))) {
    if (l.section == Sect.done && _status(l, stated: true) == JobState.done && labClaims(l.text).isEmpty) {
      read?.add(l.id);
      out.add(Finding(Issue.unsupported, 'done:${l.id}', 'Nothing in the chart shows this was done', evidence: ['Here: ${l.text}'], line: l.id));
    } else if (l.section == Sect.todo && l.text.trim().isNotEmpty) {
      out.add(Finding(Issue.unsupported, 'todo:${l.id}', 'This isn’t on the job list', evidence: ['Here: ${l.text}'], line: l.id));
    }
  }

  // ---- consults ----
  for (final c in w.consults) {
    final name = (c.specialty ?? '').toLowerCase(), stem = name.length > 6 ? name.substring(0, name.length - 3) : name;
    final l = lines.where((l) => l.refs.contains('consults:${c.id}') || (stem.isNotEmpty && l.text.toLowerCase().contains(stem))).firstOrNull;
    final chart = 'Chart: ${consultLine(c, now)}', ref = ['consults:${c.id}'];
    if (l != null) read?.add(l.id);
    if (l == null) {
      if (c.open) {
        out.add(Finding(Issue.omission, 'consult:${c.id}', '${c.specialty ?? 'A consult'} hasn’t answered, and isn’t mentioned', evidence: [chart], refs: ref, critical: true, add: fresh['consult:${c.id}']));
      } else {
        out.add(Finding(Issue.omission, 'consult:${c.id}', '${c.specialty ?? 'A consult'} answered today, and isn’t mentioned', evidence: [chart], refs: ref, add: fresh['consult:${c.id}']));
      }
      continue;
    }
    final t = l.text.toLowerCase();
    final waiting = RegExp(r'\b(?:await\w*|pending|no answer|not answered|waiting|chase|yet to|to see|to review)\b').hasMatch(t);
    final answered = !waiting && RegExp(r'\b(?:advised|answered|reviewed|seen|recommend\w*|happy|replied|suggest\w*)\b').hasMatch(t);
    if (c.open && answered) {
      out.add(Finding(Issue.contradiction, 'consult:${c.id}', 'The chart has no answer from ${c.specialty ?? 'them'} yet', evidence: ['Here: ${l.text}', chart], refs: ref, critical: true, line: l.id, add: fresh['consult:${c.id}']));
    } else if (!c.open && waiting) {
      out.add(Finding(Issue.outdated, 'consult:${c.id}', '${c.specialty ?? 'The consult'} has answered', evidence: ['Here: ${l.text}', chart], refs: ref, critical: true, line: l.id, add: fresh['consult:${c.id}']));
    }
  }

  // ---- lines the chart has moved under ----
  final flagged = {for (final f in out) ?f.line};
  for (final l in lines) {
    final f = fresh[l.id];
    if (l.own || f == null || f.auto == l.auto || flagged.contains(l.id)) continue;
    out.add(Finding(Issue.outdated, 'moved:${l.id}:${f.auto.hashCode}', 'The chart changed after this was written', evidence: ['Chart now: ${f.text}'], refs: f.refs, line: l.id, add: f));
  }
  read?.addAll(flagged);
  return out..sort((a, b) => a.critical == b.critical ? a.issue.index - b.issue.index : (a.critical ? -1 : 1));
}

String _dated(DateTime? t, DateTime now) => t == null ? ', date not known' : ', ${clock(t, now)}';
String _cap(String s) => s[0].toUpperCase() + s.substring(1);

String? _where(List<Line> lines, String s) => lines.where((l) => l.text.toLowerCase().contains(s.toLowerCase())).firstOrNull?.id;

/// The chart's own line, when the wrong one was drafted from it and then edited.
Line? _swap(Line l, Map<String, Line> fresh) => l.id.startsWith('lab:') ? fresh[l.id] : null;

/// Typed or edited lines whose wording the checker couldn't match to anything
/// in the chart. They may be right or wrong. Nobody has looked.
List<Line> notChecked(List<Line> lines, Set<String> read) => [for (final l in lines) if ((l.own || l.edited || l.id == 'field:watch') && !read.contains(l.id) && l.text.trim().isNotEmpty) l];

/// Drug names in an allergy entry, without the reaction in brackets.
Set<String> _agents(String s) => {
      for (final w in s.toLowerCase().replaceAll(RegExp(r'\([^)]*\)'), ' ').split(RegExp(r'[^a-zà-ÿ]+')))
        if (w.length > 3 && !const {'allergies', 'allergy', 'allergic', 'known', 'rash', 'none', 'reaction', 'with', 'swelling', 'anaphylaxis', 'drug', 'recorded', 'causes', 'severe', 'mild'}.contains(w)) w
    };

/// The share of [chart]'s telling words that appear in [low].
double _cover(String chart, String low) {
  final w = jobWords(chart).where((x) => x.length > 2).toSet();
  if (w.isEmpty) return 1;
  final t = jobWords(low);
  return w.where((x) => t.contains(x) || (x.length > 5 && t.any((y) => within1(x, y)))).length / w.length;
}

const _vague = {'failure', 'disease', 'syndrome', 'infection', 'injury', 'disorder', 'obstruction', 'withdrawal', 'exacerbation', 'function', 'pressure', 'state', 'attack', 'reaction', 'fracture', 'cancer', 'tract'};

/// "AKI" for acute kidney injury, "cellulitis" for cellulitis of the left leg.
bool _shortened(String chart, String text) {
  final low = text.toLowerCase();
  if (RegExp(r'[a-z]{9,}').allMatches(chart.toLowerCase()).any((m) => low.contains(m[0]!))) return true;
  final head = RegExp(r'[a-z]{5,}$').firstMatch(chart.toLowerCase().trim())?[0]; // "stroke" for acute ischaemic stroke
  if (head != null && !_vague.contains(head) && RegExp('\\b$head\\b').hasMatch(low)) return true;
  final w = [for (final x in chart.toLowerCase().replaceAll('ketoacid', 'keto acid').split(RegExp(r'[^a-z]+'))) if (x.isNotEmpty) x[0]].join();
  return RegExp(r'\b(?:[a-z]{3,5}|[A-Z]{2,5})\b').allMatches(text).any((m) => w.contains(m[0]!.toLowerCase()));
}

/// The lines that talk about a job, the likeliest first.
List<Line> _jobLines(Task t, List<Line> lines) {
  final want = jobWords(t.title), found = <(double, int, Line)>[];
  for (final (i, l) in lines.indexed) {
    if (l.refs.contains('tasks:${t.id}')) {
      found.add((2, i, l));
      continue;
    }
    // A drafted line about something else isn't about this job just because words overlap.
    if (l.section == Sect.illness || l.refs.isNotEmpty && !l.edited) continue;
    var best = 0.0;
    for (final part in l.text.split(RegExp(r'[;.\n]'))) {
      final have = jobWords(part);
      final s = t.test != null && testIn(part)?.key == t.test && RegExp(r'\b(?:repeat|recheck|check|chase|re-?bleed|send|sent|await\w*|pending|due|done|taken)\b', caseSensitive: false).hasMatch(part)
          ? 1.0
          : want.isEmpty
              ? 0.0
              : want.where((x) => have.any((y) => x == y || (x.length > 5 && within1(x, y)))).length / want.length;
      if (s > best) best = s;
    }
    if (best > .59) found.add((best, i, l));
  }
  found.sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2 - b.$2);
  return [for (final (_, _, l) in found) l];
}

/// Nothing in the line but the job, when it's due and the usual small words.
bool _onlyTitle(Line l, Task t) {
  final title = jobWords(t.title);
  final rest = jobWords(l.text.replaceAll(RegExp(r'\b(?:at |by |due )?\d{1,2}[:.]\d{2}\b'), ' '));
  const usual = {'urgent', 'todo', 'do', 'need', 'someone', 'still', 'chase', 'tonight', 'today', 'tomorrow', 'now', 'before', 'after', 'could', 'you', 'can', 'must', 'remember', 'outstanding', 'left', 'repeat', 'check', 'later', 'overnight', 'morning', 'evening'};
  return rest.every((w) => title.contains(w) || usual.contains(w) || RegExp(r'^\d+$').hasMatch(w));
}

/// What a line claims about a job. With [stated], only what its words say, not what its place suggests.
JobState? _status(Line l, {bool stated = false}) {
  final t = l.text.toLowerCase();
  if (RegExp(r'^\W{0,3}\[x\]|[✓✔☑]').hasMatch(t)) return JobState.done;
  if (RegExp(r'^\W{0,3}\[ ?\]|☐').hasMatch(t)) return JobState.todo;
  if (RegExp(r'\b(?:not|never|hasn.t|wasn.t|isn.t)\b[^.;]{0,24}\b(?:done|sent|taken|completed|given)\b').hasMatch(t)) return JobState.notDone;
  if (RegExp(r'\b(?:no word|not known|unsure|not sure|don.t know|can.?t (?:tell|say))\b').hasMatch(t)) return JobState.unknown;
  if (RegExp(r'\b(?:to be|needs?|please|if|when|once|until|needs to be|get)\b[^.;]{0,24}\b(?:done|sent|taken|completed|given)\b').hasMatch(t)) return JobState.todo;
  if (RegExp(r'\b(?:result not back|await\w*|pending|sent)\b').hasMatch(t)) return JobState.sent;
  if (RegExp(r'\b(?:done|completed|finished|given|taken|sorted)\b').hasMatch(t)) return JobState.done;
  if (stated) return null;
  return l.section == Sect.done ? JobState.done : l.section == Sect.awaiting ? JobState.sent : JobState.todo;
}
