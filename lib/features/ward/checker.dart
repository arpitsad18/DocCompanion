import '../../data/lab_names.dart';
import '../../data/labs.dart';
import '../../data/models.dart';
import 'claims.dart';
import 'draft.dart';
import 'reading.dart';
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
/// wording is understood. [read] collects the lines whose every telling word was
/// compared, so that the rest can be shown as not checked instead of passing for
/// correct. [left] says which words of a line weren't.
List<Finding> check(List<Line> lines, WardPatient w, {required DateTime now, required Duration limit, bool si = false, List<Patient> others = const [], Set<String> people = const {}, Set<String>? read, Map<String, List<String>>? left}) {
  final out = <Finding>[], p = w.p;
  final fresh = {for (final l in draftLines(w, now: now, limit: limit, si: si)) l.id: l};
  final text = lines.map((l) => l.text).join('\n'), low = text.toLowerCase();
  final has = {for (final l in lines) l.id};
  final me = 'patients:${p.id}';

  final readings = {for (final l in lines) l.id: Reading(l)};
  for (final r in readings.values) {
    // Words the chart wrote and nobody changed are the chart's.
    if (!r.line.own) r.takeWords(r.line.auto);
  }
  // Typed or edited: what a person wrote, as against what the chart produced.
  final written = [for (final l in lines) if (l.own || l.edited) l];

  // ---- who ----
  final mine = wordsOf([p.name, p.diagnosis, p.plan, p.allergies, for (final t in w.jobs) t.title].nonNulls.join(' ')).toSet();
  final own = {...p.name.toLowerCase().split(RegExp(r'\s+')), for (final x in people) ...x.toLowerCase().split(RegExp(r'\s+')), ...mine};
  for (final o in others) {
    if (o.id == p.id) continue;
    final parts = o.name.toLowerCase().split(RegExp(r'\s+'));
    final last = parts.last;
    // \b doesn't know accented letters, so "Contrivé" needs its own idea of where a word ends.
    bool says(String low, String s) => RegExp('(?<![\\p{L}\\d])${RegExp.escape(s)}(?![\\p{L}\\d])', unicode: true).hasMatch(low);
    for (final l in lines) {
      final low = l.text.toLowerCase();
      if (!low.contains(last) && !(o.mrn != null && low.contains(o.mrn!.toLowerCase())) && !low.contains('bed')) continue;
      // A small "stone" among capitals is a word, not Mr Stone. It is left unread, so the line still isn't passed.
      final word = l.text != low && !says(l.text, o.name.split(RegExp(r'\s+')).last) && !RegExp('\\b(?:mrs?|ms|miss|dr) ${RegExp.escape(last)}').hasMatch(low) && !says(l.text, last.toUpperCase());
      final named = says(low, o.name.toLowerCase()) || (parts.length > 1 && last.length > 2 && !own.contains(last) && !word && says(low, last));
      final number = o.mrn != null && o.mrn != p.mrn && says(low, o.mrn!.toLowerCase());
      final bed = o.bed != null && o.bed != p.bed && o.ward == p.ward && RegExp('\\bbed\\s?${RegExp.escape(o.bed!.toLowerCase())}\\b').hasMatch(low);
      if (!named && !number && !bed) continue;
      out.add(Finding(Issue.identity, 'identity:${o.id}', 'This mentions ${named ? o.name : number ? 'record number ${o.mrn}' : 'bed ${o.bed}'}, a different patient',
          evidence: ['This handover is for ${[p.name, ?p.mrn, p.place].where((s) => s.isNotEmpty).join(', ')}'], refs: [me], critical: true, line: l.id));
      break;
    }
  }
  for (final l in written) {
    final r = readings[l.id]!;
    // The patient's own name, number and bed.
    r.takeAll({for (final x in wordsOf(p.name)) if (x.length > 1) x});
    if (p.mrn != null) r.takeMatch(RegExp('(?<![\\p{L}\\d])${RegExp.escape(p.mrn!)}(?![\\p{L}\\d])', caseSensitive: false, unicode: true));
    if (p.bed != null) r.takeMatch(RegExp('\\bbed\\s?${RegExp.escape(p.bed!)}(?![\\w])', caseSensitive: false));
  }
  out.addAll(_person(written, readings, w, me));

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
  for (final (l, x) in said) {
    readings[l.id]!
      ..known = true
      ..takeWords(x)
      ..takeAll(const {'severity', 'status', 'remains', 'clinically'});
  }
  // "Comfortable", "needs watching": the same three levels in other words.
  for (final l in written) {
    if (l.section != Sect.illness || said.any((x) => x.$1 == l)) continue;
    if (_level(readings[l.id]!) case final x?) said.add((l, x));
  }
  if (said.isEmpty) {
    out.add(Finding(Issue.omission, 'severity', 'Illness severity isn’t given', evidence: evidence, refs: [me], critical: p.severity != Severity.stable, add: fresh['field:severity']));
  } else if (said.where((x) => x.$2 != p.severity.name).firstOrNull case (final l, final x)) {
    out.add(Finding(Issue.contradiction, 'severity', l.text.toLowerCase().contains(x) ? '“${_cap(x)}” here, “${p.severity.label}” in the chart' : 'This reads as “${_cap(x)}”. The chart says “${p.severity.label}”', evidence: evidence, refs: [me], critical: true, line: l.id, add: fresh['field:severity']));
  }

  // ---- allergies ----
  final chartNone = p.allergies != null && RegExp(r'^\s*(?:nkda|nka|nkma|none|nil|no )', caseSensitive: false).hasMatch(p.allergies!);
  final about = lines.where((l) => _allergy.hasMatch(l.text)).toList();
  final chart = p.allergies == null ? const <String>{} : _agents(p.allergies!);
  // "Had a reaction to amoxicillin": about an allergy, if the drug is the one in the chart.
  for (final l in written) {
    if (chartNone || about.contains(l) || !RegExp(r'\b(?:sensitiv\w+|reaction|reacts?|intoleran\w+|anaphyla\w+)\b', caseSensitive: false).hasMatch(l.text)) continue;
    if (chart.isNotEmpty && chart.every((x) => wordsOf(l.text).any((y) => near(x, y)))) about.add(l);
  }
  if (about.isEmpty) {
    out.add(p.allergies == null
        ? Finding(Issue.omission, 'allergies', 'Allergies aren’t mentioned, and none are recorded either way', refs: [me], add: fresh['field:allergies'])
        : Finding(Issue.omission, 'allergies', 'Allergies aren’t mentioned', evidence: ['Chart: ${p.allergies}'], refs: [me], critical: !chartNone, add: fresh['field:allergies']));
  }
  for (final l in about) {
    final r = readings[l.id]!..known = true;
    final words = wordsOf(l.text).toSet(), saysUnknown = RegExp(r'\b(?:not recorded|not known|unknown|not asked)\b', caseSensitive: false).hasMatch(l.text);
    final named = {for (final c in chart) if (words.any((y) => near(c, y))) c};
    final saysNone = named.isEmpty && !saysUnknown && _noAllergy.hasMatch(l.text.replaceAll('’', "'"));
    if (saysUnknown) {
      if (p.allergies == null) r.takeAll(wordsOf('allergies allergy not recorded known unknown').toSet());
    } else if (saysNone) {
      r.takeAll(const {'nkda', 'nka', 'nkma', 'no', 'nil', 'none', 'not', 'known', 'drug', 'denies', 'any', 'anything', 'recorded', 'documented', 'status', 'history', 'of', 'know'});
    } else {
      r.take((x) => named.any((c) => near(c, x.low)) || p.allergies != null && _agents(p.allergies!, all: true).contains(x.low));
      r.takeAll(const {'reaction', 'sensitive', 'known', 'status', 'documented', 'recorded', 'before', 'avoid', 'reacts', "can't", 'cannot', 'drug'});
      // "No penicillin, allergic": the no belongs to the drug.
      if (named.isNotEmpty) r.takeMatch(RegExp('\\bno (?=${named.map(RegExp.escape).join('|')})', caseSensitive: false));
    }
    r.take((x) => x.low.startsWith('allerg'));
    if (p.allergies == null) {
      if (saysUnknown) continue;
      out.add(Finding(Issue.unsupported, 'allergies', 'The chart has nothing about allergies', evidence: ['Here: ${l.text}'], refs: [me], critical: true, line: l.id));
      break;
    }
    // Something is said that names neither a drug the chart has nor a clear "none".
    if (chartNone && !saysNone && !saysUnknown && !RegExp(r'\p{L}{4,}', unicode: true).hasMatch(r.left.join(' '))) continue;
    final denied = named.isNotEmpty && RegExp(r"\b(?:not|no longer|never|isn't|denies being) allergic\b", caseSensitive: false).hasMatch(l.text.replaceAll('’', "'"));
    if (denied || (chartNone ? !saysNone : named.length < chart.length)) {
      out.add(Finding(Issue.contradiction, 'allergies', 'Allergies here don’t match the chart', evidence: ['Chart: ${p.allergies}', 'Here: ${l.text}'], refs: [me], critical: true, line: l.id, add: fresh['field:allergies']));
      break;
    }
  }

  // ---- diagnosis and plan ----
  if (p.diagnosis != null && !has.contains('field:diagnosis') && _cover(p.diagnosis!, low) < .5 && !_shortened(p.diagnosis!, text) && !_plainName(p.diagnosis!).hasMatch(text)) {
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
      out.add(Finding(Issue.outdated, 'plan-age', f == Fresh.stale ? 'The plan was last reviewed ${ago(p.reviewed('plan')!, now)} ago' : 'No record of when this plan was last reviewed',
          evidence: ['Chart: ${p.plan!.split('\n').first}${_dated(p.reviewed('plan'), now)}'], refs: [me], line: planLine.id));
    }
  }

  for (final l in written) {
    if (l.section == Sect.plan) out.addAll(_planned(readings[l.id]!, p.plan, me));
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
  for (final l in written) {
    final here = [for (final (x, c) in claims) if (x == l) c];
    if (here.isNotEmpty) out.addAll(_said(readings[l.id]!, here, w, now, si: si, latest: (x) => 'Latest: ${labText(x, si, now)}', swap: _swap(l, fresh)));
  }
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
  final titles = {for (final t in w.jobs) t.id: _jobLines(t, lines)};
  for (final t in w.jobs) {
    for (final l in titles[t.id]!) {
      if (l.own || l.edited) _takeTitle(readings[l.id]!, t);
    }
  }
  for (final t in w.jobs) {
    final about = titles[t.id]!, s = jobState(t, now), ref = ['tasks:${t.id}'], chart = 'Chart: ${jobText(t, now)}', add = fresh['task:${t.id}'];
    spoken.addAll(about.map((l) => l.id));
    final states = <Line, JobState?>{};
    for (final l in about) {
      final r = readings[l.id]!..known = true, st = states[l] = l.own || l.edited ? statusIn(r.rest) : s;
      if (!l.own && !l.edited) continue;
      takeStatus(r, st);
      if (t.urgent) r.takeAll(const {'urgent', 'urgently', 'priority'});
      out.addAll(_when(r, t, s, st, now, chart, ref, add));
      out.addAll(_whose(r, t, people, chart, ref, add));
    }
    if (about.isEmpty) {
      if (s != JobState.done) {
        out.add(Finding(Issue.omission, 'job:${t.id}', '“${t.title}” isn’t mentioned', evidence: [chart], refs: ref, critical: t.urgent || s != JobState.todo || t.test != null, add: add));
      }
      continue;
    }
    // Each line is held to what it says. One that says nothing but the title takes its meaning from where it stands.
    Line? done, gone, stale;
    for (final MapEntry(key: l, value: st) in states.entries) {
      if (!l.own && !l.edited) continue;
      final r = readings[l.id]!, bare = st == null && r.left.isEmpty;
      final means = st ?? (!bare ? null : l.section == Sect.done ? JobState.done : l.section == Sect.awaiting ? null : JobState.todo);
      switch ((means, s)) {
        case (JobState.done, JobState.done):
        case (JobState.sent, JobState.sent):
        case (JobState.notDone, JobState.notDone || JobState.todo):
        case (JobState.unknown, JobState.unknown || JobState.todo):
        case (JobState.todo, JobState.todo || JobState.notDone || JobState.unknown):
        case (null, JobState.sent) when bare:
          break;
        case (JobState.done, _):
          done ??= l;
        case (JobState.sent, _) when saysSent(r.line.text) && s != JobState.done:
          gone ??= l;
        case (JobState.todo || JobState.notDone || JobState.unknown, JobState.done):
          stale ??= l;
        default:
          // It may well be right. The chart just doesn't say so.
          r.unsettled = true;
      }
    }
    if (done != null) {
      out.add(Finding(Issue.contradiction, 'job:${t.id}', '“${t.title}” is called done here, but the chart doesn’t say so', evidence: [chart], refs: ref, critical: true, line: done.id, add: add));
    } else if (gone != null) {
      out.add(Finding(Issue.contradiction, 'job:${t.id}', '“${t.title}” is called sent here, but the chart doesn’t say so', evidence: [chart], refs: ref, critical: t.urgent, line: gone.id, add: add));
    } else if (stale != null) {
      out.add(Finding(Issue.outdated, 'job:${t.id}', '“${t.title}” is done, but still listed as to do', evidence: [chart], refs: ref, line: stale.id, add: add));
    } else if (s != JobState.done && w.answer(t) != null) {
      final r = w.answer(t)!;
      out.add(Finding(Issue.outdated, 'answer:${t.id}', 'A result has come in for “${t.title}”', evidence: ['${labByKey[r.test]!.name} ${showLab(labByKey[r.test]!, r.value, si)}, taken ${clock(r.taken, now)}', chart], refs: [...ref, 'labs:${r.id}'], line: about.first.id));
    } else if (s == JobState.unknown && !about.any((l) => !l.own && !l.edited || states[l] == JobState.unknown || states[l] == JobState.notDone || states[l] == null && readings[l.id]!.left.isNotEmpty)) {
      out.add(Finding(Issue.outdated, 'word:${t.id}', '“${t.title}” is past its time and nobody has said whether it was done', evidence: [chart], refs: ref, critical: t.urgent, line: about.first.id, add: add));
    }
  }
  // Only lines that share nothing with any job are called unknown. A near miss is shown as not checked.
  final jobbed = {for (final t in w.jobs) ...jobWords(t.title)};
  for (final l in lines.where((l) => l.own && !spoken.contains(l.id) && l.text.trim().isNotEmpty)) {
    if (jobWords(l.text).any((x) => jobbed.any((y) => alike(x, y)))) continue;
    if (w.consults.any((c) => _names(l, c))) continue;
    if (l.section == Sect.done && statusIn(l.text) == JobState.done && labClaims(l.text).isEmpty) {
      out.add(Finding(Issue.unsupported, 'done:${l.id}', 'Nothing in the chart shows this was done', evidence: ['Here: ${l.text}'], line: l.id));
    } else if (l.section == Sect.todo) {
      out.add(Finding(Issue.unsupported, 'todo:${l.id}', 'This isn’t on the job list', evidence: ['Here: ${l.text}'], line: l.id));
    }
  }

  // ---- consults ----
  for (final c in w.consults) {
    final about = [for (final l in lines) if (l.refs.contains('consults:${c.id}') || _names(l, c)) l];
    final chart = 'Chart: ${consultLine(c, now)}', ref = ['consults:${c.id}'], add = fresh['consult:${c.id}'];
    if (about.isEmpty) {
      out.add(Finding(Issue.omission, 'consult:${c.id}', '${c.specialty ?? 'A consult'} ${c.open ? 'hasn’t answered' : 'answered today'}, and isn’t mentioned', evidence: [chart], refs: ref, critical: c.open, add: add));
      continue;
    }
    for (final l in about) {
      final r = readings[l.id]!, typed = l.own || l.edited;
      if (typed) r.takeAll(wordsOf(c.specialty ?? '').toSet());
      final t = (typed ? r.rest : l.text).toLowerCase().replaceAll('’', "'");
      final waiting = _toCome.hasMatch(t), answered = !waiting && _answered.hasMatch(t), asked = _asked.hasMatch(t);
      if (typed) {
        r.known |= waiting || answered || asked;
        for (final re in [_toCome, _asked, if (answered) _answered]) {
          for (final m in re.allMatches(l.text.toLowerCase().replaceAll('’', "'"))) {
            r.takeSpan(m.start, m.end);
          }
        }
      }
      if (c.open && answered) {
        out.add(Finding(Issue.contradiction, 'consult:${c.id}', 'The chart has no answer from ${c.specialty ?? 'them'} yet', evidence: ['Here: ${l.text}', chart], refs: ref, critical: true, line: l.id, add: add));
        break;
      } else if (!c.open && waiting) {
        out.add(Finding(Issue.outdated, 'consult:${c.id}', '${c.specialty ?? 'The consult'} has answered', evidence: ['Here: ${l.text}', chart], refs: ref, critical: true, line: l.id, add: add));
        break;
      }
    }
  }

  // ---- lines the chart has moved under ----
  final flagged = {for (final f in out) ?f.line};
  for (final l in lines) {
    final f = fresh[l.id];
    if (l.own || f == null || f.auto == l.auto || flagged.contains(l.id)) continue;
    out.add(Finding(Issue.outdated, 'moved:${l.id}:${f.auto.hashCode}', 'The chart changed after this was written', evidence: ['Chart now: ${f.text}'], refs: f.refs, line: l.id, add: f));
  }
  for (final MapEntry(key: id, value: r) in readings.entries) {
    // Edited lines about a field with no rule of its own: only the chart's words are left.
    if (r.line.edited && r.line.refs.isNotEmpty) r.known = true;
    if (flagged.contains(id) || r.checked) {
      read?.add(id);
    } else if (r.known && r.left.isNotEmpty) {
      left?[id] = r.left;
    }
  }
  return out..sort((a, b) => a.critical == b.critical ? a.issue.index - b.issue.index : (a.critical ? -1 : 1));
}

String _dated(DateTime? t, DateTime now) => t == null ? ', date not known' : ', ${clock(t, now)}';
String _cap(String s) => s[0].toUpperCase() + s.substring(1);

/// The chart's own line, when the wrong one was drafted from it and then edited.
Line? _swap(Line l, Map<String, Line> fresh) => l.id.startsWith('lab:') ? fresh[l.id] : null;

/// Kept on a line that was confirmed without being checked, so that whoever takes
/// over sees it too.
const notCheckedMark = 'Not checked';

/// Typed or edited lines whose wording the checker couldn't match to anything
/// in the chart. They may be right or wrong. Nobody has looked.
List<Line> notChecked(List<Line> lines, Set<String> read) => [for (final l in lines) if ((l.own || l.edited || l.id == 'field:watch') && !read.contains(l.id) && l.text.trim().isNotEmpty) l];

/// Drug names in an allergy entry, without the reaction in brackets.
Set<String> _agents(String s, {bool all = false}) => {
      for (final w in s.toLowerCase().replaceAll(all ? RegExp(r'[()]') : RegExp(r'\([^)]*\)'), ' ').split(RegExp(r'[^a-zà-ÿ]+')))
        if (w.length > 3 && !const {'allergies', 'allergy', 'allergic', 'known', 'rash', 'none', 'reaction', 'with', 'swelling', 'anaphylaxis', 'drug', 'recorded', 'causes', 'severe', 'mild'}.contains(w)) w
    };

/// The share of [chart]'s telling words that appear in [low].
double _cover(String chart, String low) {
  final w = jobWords(chart).where((x) => x.length > 2).toSet();
  if (w.isEmpty) return 1;
  final t = jobWords(low);
  return w.where((x) => t.any((y) => near(x, y))).length / w.length;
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
              : want.where((x) => have.any((y) => near(x, y))).length / want.length;
      if (s > best) best = s;
    }
    if (best > .59) found.add((best, i, l));
  }
  found.sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2 - b.$2);
  return [for (final (_, _, l) in found) l];
}

final _allergy = RegExp(r'\b(?:allerg\w*|nkda|nka|nkma)\b', caseSensitive: false);
final _noAllergy = RegExp(r"\b(?:nkda|nka|nkma)\b|\b(?:no|nil|none|not|denies|without)\b[^.;]{0,24}\ballerg\w*|\ballerg\w*[^.;]{0,16}\b(?:none|nil|no|no known)\b", caseSensitive: false);

/// Nothing back yet, or on its way.
final _toCome = RegExp(r"\b(?:await\w*|pending|no answer|no reply|not answered|not (?:yet )?(?:seen|reviewed|replied)|nothing (?:yet|back)|waiting(?: to hear)?(?: from| for| on)?|chas(?:e|ing)|yet to|to (?:see|review|come|reply|answer)|will (?:come|review|see|call|ring|let)(?: us)?(?: know)?|let us know|outstanding|hoping|still)\b");
final _answered = RegExp(r"\b(?:advised|answered|reviewed|seen|recommend\w*|happy|replied|suggest\w*)\b");
final _asked = RegExp(r"\b(?:asked|referred|referral|spoke|spoken|aware|consult(?:ed)?|review|opinion|advice)\b");

bool _names(Line l, Consult c) {
  final name = wordsOf(c.specialty ?? '');
  if (name.isEmpty) return false;
  final here = wordsOf(l.text);
  // "Cardiologists" for cardiology, but not "general" for general surgery.
  return name.every((n) => here.any((h) => near(h, n) || n.length > 6 && h.startsWith(n.substring(0, n.length - 3))));
}

/// Age, sex, diagnosis and side, as typed, against the chart.
Iterable<Finding> _person(List<Line> written, Map<String, Reading> readings, WardPatient w, String me) sync* {
  final p = w.p, chartAge = p.age ?? '';
  final age = RegExp(r'^\d+ ?y?$').hasMatch(chartAge.trim()) ? int.parse(RegExp(r'^\d+').firstMatch(chartAge)![0]!) : null;
  final sex = switch (p.sex?.toLowerCase()) { final s? when s.startsWith('f') => 'female', final s? when s.startsWith('m') => 'male', _ => null };
  final surname = RegExp.escape(p.name.split(RegExp(r'\s+')).last);
  var aged = false, sexed = false, sided = false;
  for (final l in written) {
    final r = readings[l.id]!, t = l.text, intro = l.section == Sect.summary || l.section == Sect.illness;
    // ---- diagnosis ----
    final dx = p.diagnosis == null ? const <String>[] : [for (final x in wordsOf(p.diagnosis!)) if (!_sides.contains(x)) x];
    if (p.diagnosis != null) r.takeMatch(_plainName(p.diagnosis!));
    final hit = {for (final x in dx) if (x.length > 2 && r.words.any((y) => alike(x, y.low))) x}, telling = dx.where((x) => x.length > 2).length;
    final short = r.words.where((x) => _initials(p.diagnosis ?? '', x.text)).toList();
    final named = p.diagnosis != null && _plainName(p.diagnosis!).hasMatch(t) || telling > 0 && hit.length / telling >= .5 || short.isNotEmpty;
    if (named) {
      r.take((x) => dx.any((d) => alike(d, x.low)) || short.contains(x));
      if (intro) r.known = true;
      final side = _sideOf(p.diagnosis!), here = _sideOf(t);
      if (side != null && here != null && side != here && !sided) {
        sided = true;
        yield Finding(Issue.contradiction, 'side', '${_cap(here)} here, $side in the chart', evidence: ['Chart: ${p.diagnosis}', 'Here: $t'], refs: [me], critical: true, line: l.id);
      } else if (side != null && here == side) {
        r.take((x) => _sideOf(x.text) == side);
      }
    }
    // ---- age ----
    final m = [
      // "20 years ago" and "for 3 years" aren't anyone's age.
      RegExp(r"(?<!\b(?:for|past|last|over|in|within|every)\s)\b(\d{1,3})(?:\s|-)?(?:y/?o|yrs?|years?|y)\b(?:(?:\s|-)?(?:old|o)\b)?(?!\s(?:ago|history|hx|of|since|post|supply|course)|\s?pack)", caseSensitive: false).firstMatch(t),
      RegExp(r'\b(\d{1,3})\s?-?(?:man|woman|male|female|lady|gentleman)\b', caseSensitive: false).firstMatch(t),
      RegExp(r'\b(?:man|woman|male|female|lady|gentleman)(?: of|,| aged)? (\d{2,3})\b(?!\s?(?:%|/|mg|ml|mmol))', caseSensitive: false).firstMatch(t),
      RegExp(r'\baged? (\d{1,3})\b', caseSensitive: false).firstMatch(t),
      RegExp(r'(?:^|\ban? |, |: )(\d{2,3}) ?(?:M|F|W)\b').firstMatch(t),
      RegExp('$surname[\\s,(:]{1,3}(\\d{2,3})(?![\\d.:/%]|\\s?(?:mg|ml|mmol|units?)\\b)', caseSensitive: false).firstMatch(t),
      if (intro) RegExp(r'\b(?:is|pt|patient) (\d{2,3})(?=,|$)', caseSensitive: false).firstMatch(t),
    ].nonNulls.firstOrNull;
    if (m != null && age != null) {
      final n = int.parse(m[1]!);
      if (n == age) {
        if (intro) r.known = true;
        r.takeSpan(m.start, m.end);
        r.takeAll(const {'aged', 'age', 'old', 'yrs', 'years', 'year', 'yr', 'yo'});
      } else if (n > 1 && !aged) {
        aged = true;
        yield Finding(Issue.identity, 'age', 'Age $n here, ${p.age} in the chart', evidence: ['${p.name}, ${p.age}'], refs: [me], critical: true, line: l.id);
      }
    }
    // ---- sex ----
    // Only where the line is introducing somebody: "his wife is a small woman" isn't.
    if (intro && sex != null && (m != null || named)) {
      final s = RegExp(r'\b(?:(woman|female|lady)|(man|male|gentleman))\b', caseSensitive: false).firstMatch(t) ?? RegExp(r'\b\d{1,3} ?(?:y|yo|yrs?)? ?(?:([FW])|(M))\b').firstMatch(t);
      if (s != null) {
        if ((s[1] != null ? 'female' : 'male') == sex) {
          r.take((x) => x.text == s[1] || x.text == s[2]);
        } else if (!sexed) {
          sexed = true;
          yield Finding(Issue.identity, 'sex', '${s[1] != null ? 'Female' : 'Male'} here, $sex in the chart', evidence: ['${p.name}, ${p.age ?? ''} $sex'.trim()], refs: [me], line: l.id);
        }
      }
    }
    if (r.known && intro) {
      r.takeAll(const {'admitted', 'admission', 'treated', 'treatment', 'diagnosis', 'dx', 'presented', 'presenting', 'came', 'here', 'main', 'problem', 'known', 'lovely', 'pleasant'});
    }
  }
}

const _sides = {'left', 'right', 'l', 'r', 'lt', 'rt', 'sided'};

/// The one side a text names. Null for none or both. "Left for tonight" isn't one.
String? _sideOf(String s) {
  final left = RegExp(r'\b(?:left(?! (?:for|to|over|with|at|by|in|on|early|today|tonight)\b)|LT?|l\.?h\.?s)\b').hasMatch(s) || RegExp(r'\bLeft(?! (?:for|to|over|with|at|by|in|on)\b)').hasMatch(s);
  final right = RegExp(r'\b(?:[Rr]ight|RT?|r\.?h\.?s)\b(?! now\b| away\b)').hasMatch(s);
  return left == right ? null : left ? 'left' : 'right';
}

/// "High potassium" for hyperkalaemia, "OD" for an overdose.
RegExp _plainName(String chart) {
  final low = chart.toLowerCase(), m = RegExp(r'\b(hyper|hypo)(natr|kal|calc|glyc|magnes|phosph)').firstMatch(low);
  final salt = m == null ? null : const {'natr': 'sodium|na', 'kal': 'potassium|k', 'calc': 'calcium|ca', 'glyc': 'glucose|(?:blood )?sugar', 'magnes': 'magnesium', 'phosph': 'phosphate'}[m[2]];
  return RegExp([if (salt != null) '\\b${m![1] == 'hyper' ? 'high|raised' : 'low'} (?:$salt)\\b'.replaceFirst('high|raised', '(?:high|raised)'), if (low.contains('overdose')) r'\bOD\b', '(?!)'].join('|'), caseSensitive: false);
}

/// "AKI" for acute kidney injury, "LRTI", "NSTEMI": every letter from the front
/// of a word in turn, and nothing skipped but little words.
bool _initials(String chart, String said) {
  if (!RegExp(r'^(?:[A-Z]{2,6}|[a-z]{3,6})$').hasMatch(said)) return false;
  final w = [for (final x in wordsOf(chart.replaceAll(RegExp('ketoacid', caseSensitive: false), 'keto acid'))) if (!_sides.contains(x) && !const {'of', 'the', 'with', 'and', 'in', 'to'}.contains(x)) x];
  if (w.length < 2) return false;
  final whole = [for (final x in w) x.length <= 2 ? x : x[0]].join(), first = w.map((x) => x[0]).join();
  final s = said.toLowerCase();
  // A trailing detail may be dropped: "PE" for pulmonary embolism with strain.
  return s.length > 1 && (whole == s || first == s || s.length > 2 && (whole.startsWith(s) || first.startsWith(s) || whole.endsWith(s)));
}

/// How sick a line says somebody is, where the usual three words aren't used.
/// Takes the words. Null when it says none of the levels, or more than one.
String? _level(Reading r) {
  final t = r.line.text.toLowerCase().replaceAll('’', "'");
  final hits = <String, List<RegExpMatch>>{
    for (final MapEntry(:key, :value) in _levels.entries) if (value.allMatches(t).toList() case final m when m.isNotEmpty) key: m
  };
  if (hits.length != 1) return null;
  for (final m in hits.values.single) {
    r.takeSpan(m.start, m.end);
  }
  // "Not comfortable" and "steady decline" are left with a word over, and so aren't believed.
  r.takeAll(const {'on', 'list', 'very', 'really', 'quite', 'closely', 'needs', 'need', 'keep', 'overall', 'looks', 'looking'});
  if (r.left.isNotEmpty) return null;
  r.known = true;
  return hits.keys.single;
}

final _levels = {
  'stable': RegExp(r"\b(?:comfortable|steady|settled|well|(?:no|without) (?:new )?(?:concerns?|worries)|not (?:worried|concerned|sick|unwell)|low risk)\b"),
  'watcher': RegExp(r"\b(?:watch(?:ing|ed| list| closely)?|(?:close|careful) eye|borderline|amber|(?:might|may|could) (?:deteriorate|get worse|go off|worsen)|look in on (?:her|him|them)|at risk)\b"),
  'unstable': RegExp(r"(?<!\bnot )\b(?:(?:critically|very|really|seriously|properly) (?:ill|sick|unwell)|sickest|deteriorating|getting worse|red)\b"),
};

/// The parts of a typed plan that the chart's plan has, and any it says are off.
Iterable<Finding> _planned(Reading r, String? plan, String me) sync* {
  if (plan == null) return;
  final items = [for (final x in plan.split(RegExp(r'[\n;]'))) if (x.trim().isNotEmpty) x.trim()];
  String? whole;
  for (final item in items) {
    final want = wordsOf(item), key = [for (final x in want) if (x.length > 2 && !const {'keep', 'continue', 'for', 'the'}.contains(x) || RegExp(r'\d').hasMatch(x)) x];
    if (key.isEmpty) continue;
    final got = [for (final x in key) if (r.words.any((y) => alike(x, y.low))) x];
    // Half an instruction could be a different one: "hourly turns" isn't "hourly urine output".
    if (got.length < key.length) continue;
    r.known = true;
    whole = item;
    r.take((x) => want.any((y) => alike(y, x.low)));
  }
  if (whole == null) return;
  if (RegExp(r"\b(?:not for|no longer|stop(?:ped|ping)?|don't|do not|cancel\w*|discontinued|scrap\w*|against|abandoned|came off|ceased)\b").hasMatch(r.rest.toLowerCase().replaceAll('’', "'"))) {
    yield Finding(Issue.contradiction, 'plan-off:$whole', 'This says it’s off. The chart’s plan still has it', evidence: ['Here: ${r.line.text}', 'Chart: $whole'], refs: [me], critical: true, line: r.line.id);
  }
  r.takeAll(const {'plan', 'idea', 'mgmt', 'management', 'per', 'round', 'agreed', 'continue', 'carry', 'overnight', 'going', 'forward', 'then'});
}

const _rises = {'up', 'rising', 'rise', 'rose', 'risen', 'climbing', 'climbed', 'higher', 'increasing', 'increased'};
const _falls = {'down', 'falling', 'fell', 'fallen', 'dropping', 'dropped', 'lower', 'decreasing', 'decreased'};

/// What a line says about a result besides its number: which way it went, whether
/// it was high, when it was.
Iterable<Finding> _said(Reading r, List<LabClaim> here, WardPatient w, DateTime now, {required bool si, required String Function(LabNow) latest, Line? swap}) sync* {
  r.known = true;
  for (final c in here) {
    r.takeWords(c.parts.join(' '));
    // "Hb 91" with no unit could be 9.1 g/dL in the other unit, or a lost decimal point.
    if (c.unit == null && c.test.si != null && !w.results.any((x) => x.test == c.test.key && agrees(LabClaim(c.test, c.value, c.decimals, foldUnit(c.test.unitFor(si)) ?? c.test.unitFor(si), c.current, c.quote), x.value))) r.unsettled = true;
  }
  final tests = {for (final c in here) c.test.key}, lab = w.labs.where((x) => x.test.key == here.first.test.key).firstOrNull;
  if (lab == null) return;
  final fresh = now.difference(lab.last.taken) < const Duration(hours: 24);
  r.takeAll({
    'result', 'level', 'count', 'reported', 'measured', 'reading', 'reads', 'at', 'back', 'came', 'come', 'latest', 'last', 'newest', 'recent', 'most', 'current', 'bloods', //
    if (here.any((c) => !c.current)) ...{'yesterday', 'previously', 'previous', 'prev', 'before', 'earlier', 'then', 'time', 'gone', 'went'},
    if (fresh) ...{'evening', "tonight's", "today's"},
  });
  if (tests.length > 1) return; // whose "rising" is it?
  final said = r.words.where((x) => !x.used && (_rises.contains(x.low) || _falls.contains(x.low))).toList();
  if (said.isEmpty) return;
  // "Follow up" and "up to date" aren't about the number.
  if (RegExp(r'\b(?:follow|pick|set|chase|top|write|look)(?:ed|ing)?.up\b|\bup to date\b|\b(?:set|sit|lie|slow)\w* down\b', caseSensitive: false).hasMatch(r.line.text)) return;
  final was = here.where((c) => !c.current).firstOrNull, is_ = here.where((c) => c.current).firstOrNull;
  final up = said.any((x) => _rises.contains(x.low)), down = said.any((x) => _falls.contains(x.low));
  final went = was != null && is_ != null && was.unit == is_.unit ? is_.value.compareTo(was.value) : lab.trend;
  if (went == 0 || up == down) return;
  if (up == went > 0) {
    r
      ..take(said.contains)
      ..takeAll(const {'going', 'coming', 'trending'});
    return;
  }
  yield Finding(Issue.contradiction, 'trend:${lab.test.key}', '${lab.test.name} went ${went > 0 ? 'up' : 'down'}, not ${up ? 'up' : 'down'}', evidence: ['Here: ${r.line.text}', latest(lab)], refs: ['labs:${lab.last.id}'], critical: true, line: r.line.id, add: swap);
}

/// The words of a job's title, wherever they stand in the line.
void _takeTitle(Reading r, Task t) {
  final title = wordsOf(t.title), test = t.test == null ? null : labByKey[t.test];
  r.take((x) => title.any((y) => alike(y, x.low)));
  if (test != null) {
    // "K+" for potassium.
    for (var i = 0; i < r.words.length; i++) {
      for (var n = 3; n >= 1; n--) {
        if (i + n > r.words.length) continue;
        final a = r.words[i].start, b = r.words[i + n - 1].end;
        if (labWord(r.line.text.substring(a, b)) == test) r.takeSpan(a, b);
      }
    }
  }
}

/// A time given for a job, against the one in the chart.
Iterable<Finding> _when(Reading r, Task t, JobState s, JobState? said, DateTime now, String chart, List<String> ref, Line? add) sync* {
  final at = switch (s) { JobState.done => t.doneAt, JobState.sent || JobState.notDone => t.stateAt, _ => t.due };
  final toDo = (s == JobState.todo || s == JobState.unknown) && (said == null || said == JobState.todo || said == JobState.unknown);
  for (final x in timesIn(r.line.text)) {
    final words = r.words.where((w) => w.start < x.end && w.end > x.start).toList();
    if (words.isEmpty || words.every((w) => w.used)) continue;
    if (at != null && x.minutes.contains(at.hour * 60 + at.minute)) {
      r.takeSpan(x.start, words.last.end);
      r.takeAll(const {'before', 'around', 'due', 'about', 'until'});
    } else if (toDo && t.due != null && x.minutes.length == 1) {
      yield Finding(Issue.contradiction, 'time:${t.id}:${x.minutes.single}', '“${t.title}” has a different time in the chart', evidence: ['Here: ${r.line.text}', chart], refs: ref, critical: t.urgent, line: r.line.id, add: add);
      return;
    }
  }
}

/// Somebody named beside a job who isn't who the chart has.
Iterable<Finding> _whose(Reading r, Task t, Set<String> people, String chart, List<String> ref, Line? add) sync* {
  if (t.owner == null) return;
  final owner = wordsOf(t.owner!).toSet();
  if (r.words.any((x) => owner.contains(x.low))) {
    r.takeAll(owner);
    return;
  }
  for (final p in people) {
    final first = wordsOf(p).firstOrNull;
    if (first == null || !r.words.any((x) => !x.used && x.low == first && x.text != x.low)) continue;
    yield Finding(Issue.contradiction, 'owner:${t.id}:$first', '“${t.title}” is ${t.owner}’s job in the chart, not $p’s', evidence: ['Here: ${r.line.text}', chart], refs: ref, line: r.line.id, add: add);
    return;
  }
}
