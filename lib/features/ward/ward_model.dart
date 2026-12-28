import '../../data/db.dart';
import '../../data/lab_names.dart';
import '../../data/labs.dart';
import '../../data/models.dart';

/// What is known about a job. "No word" and "not done" are different things:
/// the first means nobody has said, the second that somebody has.
enum JobState {
  todo('To do'),
  unknown('No word'),
  sent('Awaiting result'),
  notDone('Not done'),
  done('Done');

  const JobState(this.label);
  final String label;
  bool get open => this != done;
}

JobState jobState(Task t, DateTime now) {
  if (t.done) return JobState.done;
  if (t.state == 'notdone') return JobState.notDone;
  if (t.state == 'sent') return JobState.sent;
  return t.due != null && t.due!.isBefore(now) ? JobState.unknown : JobState.todo;
}

/// How much to trust something written earlier.
enum Fresh {
  none('Not recorded'),
  undated('Date not known'),
  stale('Out of date'),
  current('');

  const Fresh(this.label);
  final String label;
}

Fresh freshness(Object? value, DateTime? at, DateTime now, Duration limit) {
  if (value == null) return Fresh.none;
  if (at == null) return Fresh.undated;
  return now.difference(at) > limit ? Fresh.stale : Fresh.current;
}

/// The latest result of one test, with the one before it.
class LabNow {
  LabNow(this.test, this.last, this.previous, this.flag);
  final LabTest test;
  final LabResult last;
  final LabResult? previous;
  final Flag flag;

  /// -1, 0 or 1. Changes smaller than the test is reported to are no change.
  int get trend {
    if (previous == null) return 0;
    final a = previous!.value.toStringAsFixed(test.dp), b = last.value.toStringAsFixed(test.dp);
    return a == b ? 0 : last.value > previous!.value ? 1 : -1;
  }
}

/// One patient's day.
class WardPatient {
  WardPatient(this.p, this.jobs, this.consults, this.labs, this.results, this.watch);
  final Patient p;

  /// Every open job, and those finished since the start of the window.
  final List<Task> jobs;

  /// Open, or answered since the start of the window.
  final List<Consult> consults;

  /// Latest per test, most pressing first.
  final List<LabNow> labs;

  /// Every result, newest first.
  final List<LabResult> results;
  final String? watch;

  List<Task> get open => [for (final t in jobs) if (!t.done) t];
  List<Task> get done => [for (final t in jobs) if (t.done) t];

  /// A result that arrived after a job started waiting for it. Only ever
  /// offered: whether it answers the question is for a person to say.
  LabResult? answer(Task t) {
    if (t.done || t.test == null) return null;
    final since = t.state == 'sent' ? t.stateAt ?? t.created : t.created;
    return results.where((r) => r.test == t.test && r.taken.isAfter(since)).firstOrNull;
  }

  /// What someone glancing at the list should see: critical results, tests a
  /// job is waiting on, then anything out of range.
  List<LabNow> strip([int max = 5]) {
    final waited = {for (final t in open) ?t.test};
    return labs.where((l) => l.flag.abnormal || waited.contains(l.test.key)).take(max).toList();
  }

  bool get unacknowledged => open.any((t) => t.owner != null && t.ack == null);
}

/// The day a job belongs to runs from the last midnight, or six hours back if
/// that is longer: a night shift at 01:00 still sees its evening.
DateTime dayStart(DateTime now) {
  final a = dayOf(now), b = now.subtract(const Duration(hours: 6));
  return a.isBefore(b) ? a : b;
}

List<WardPatient> loadWard(Db db, DateTime now, {bool si = false, String? only}) {
  final from = dayStart(now);
  final who = only == null ? "SELECT id FROM patients WHERE status = 'inpatient'" : 'SELECT ?';
  final args = [?only];
  Map<String, List<T>> by<T>(String sql, List<Object?> a, T Function(Rec) f) {
    final m = <String, List<T>>{};
    for (final r in db.all(sql, a)) {
      (m[r['patient_id'] as String] ??= []).add(f(r));
    }
    return m;
  }

  final jobs = by('SELECT * FROM tasks WHERE patient_id IN ($who) AND (done IS NULL OR done >= ?) ORDER BY done IS NOT NULL, urgent DESC, due IS NULL, due, created', [...args, from], Task.new);
  final consults = by("SELECT * FROM consults WHERE patient_id IN ($who) AND (status = 'open' OR updated >= ?) ORDER BY status = 'done', created", [...args, from], Consult.new);
  final labs = by('SELECT * FROM labs WHERE patient_id IN ($who) ORDER BY taken DESC, created DESC', args, LabResult.new);
  return [
    for (final r in db.all('SELECT * FROM patients WHERE id IN ($who)', args))
      () {
        final p = Patient(r), mine = jobs[p.id] ?? const <Task>[], results = labs[p.id] ?? const <LabResult>[];
        return WardPatient(p, mine, consults[p.id] ?? const [], latest(results, p.sex, waited: {for (final t in mine) if (!t.done) ?t.test}, si: si), results, db.kv('handover.${p.id}'));
      }()
  ];
}

/// Latest result per test from [results], newest first in.
List<LabNow> latest(List<LabResult> results, String? sex, {Set<String> waited = const {}, bool si = false}) {
  final by = <String, List<LabResult>>{};
  for (final r in results) {
    (by[r.test] ??= []).add(r);
  }
  int rank(LabNow l) => l.flag.critical ? 0 : waited.contains(l.test.key) ? 1 : l.flag.abnormal ? 2 : 3;
  final order = {for (final (i, t) in labTests.indexed) t.key: i};
  return [
    for (final e in by.entries)
      if (labByKey[e.key] case final t?) LabNow(t, e.value.first, e.value.elementAtOrNull(1), t.flag(e.value.first.value, sex, si: si))
  ]..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : order[a.test.key]! - order[b.test.key]!);
}

/// "8 min", "3 h", "2 d": how old, at a glance.
String ago(DateTime t, DateTime now) {
  final d = now.difference(t);
  if (d.isNegative) return 'later';
  if (d.inMinutes < 1) return 'now';
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  if (d.inHours < 48) return '${d.inHours} h';
  return '${d.inDays} d';
}

/// The one test a job's wording names, if it names exactly one. "Repeat K+" is
/// potassium; "Chase bloods" isn't any test in particular.
LabTest? testIn(String title) {
  final w = title.split(RegExp(r'[\s,/]+')).map((s) => s.replaceAll(RegExp(r'[.:;!?]+$'), '')).where((s) => s.isNotEmpty).toList();
  final found = <LabTest>{};
  for (var i = 0; i < w.length; i++) {
    for (var n = 3; n >= 1; n--) {
      if (i + n > w.length) continue;
      final s = w.sublist(i, i + n).join(' ');
      if (labWord(s) case final t?) {
        found.add(t);
        i += n - 1;
        break;
      }
    }
  }
  return found.length == 1 ? found.first : null;
}

/// A test name inside a sentence. Two-letter symbols are only taken as written
/// on a lab form: "K" is potassium, "k" and "ca" could be anything.
LabTest? labWord(String s) {
  final t = labByName[foldName(s)];
  if (t == null) return null;
  final short = RegExp(r'^[A-Za-z]{1,2}$').hasMatch(s) || s.toLowerCase() == 'alb' || s.toLowerCase() == 'hct';
  return short && s == s.toLowerCase() && s != 'hb' ? null : t;
}

/// Same job, said twice. Used to stop a carried-forward job being added again.
bool sameJob(String a, String b) => foldName(a.replaceAll(RegExp(r'[^\w\s+]'), ' ')) == foldName(b.replaceAll(RegExp(r'[^\w\s+]'), ' '));
