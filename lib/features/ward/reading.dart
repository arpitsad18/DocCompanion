import '../../data/lab_names.dart';
import 'draft.dart';
import 'ward_model.dart';

/// How much of one line has been compared with the chart.
///
/// Each rule takes the words it has checked. A line passes only when a rule knew
/// what it was about and no telling word is left over, so wording nobody planned
/// for is shown as not checked. It never passes for right.
class Reading {
  Reading(this.line)
      : words = [
          for (final m in _word.allMatches(line.text)) Word(m[0]!, m.start, m.end)
        ];
  final Line line;
  final List<Word> words;

  /// A rule recognised what the line is about.
  bool known = false;

  /// Understood, but it says something the chart can't settle.
  bool unsettled = false;

  static final _word = RegExp(r'\d+(?:[.:]\d+)*|\p{L}+(?:[’' "'" r']\p{L}+)*\+?|\?', unicode: true);

  void take(bool Function(Word) test) {
    for (final w in words) {
      if (!w.used && test(w)) w.used = true;
    }
  }

  void takeAll(Set<String> s) => take((w) => s.contains(w.low));

  /// Takes what [re] covers. Returns whether it was there.
  bool takeMatch(RegExp re) {
    var hit = false;
    for (final m in re.allMatches(line.text)) {
      hit = true;
      takeSpan(m.start, m.end);
    }
    return hit;
  }

  void takeSpan(int from, int to) => take((w) => w.start >= from && w.end <= to);

  /// Takes each word of [s] once, in order.
  void takeWords(String s) {
    var i = 0;
    for (final m in _word.allMatches(s)) {
      final k = words.indexWhere((w) => !w.used && w.low == m[0]!.toLowerCase(), i);
      if (k >= 0) words[k].used = true;
      if (k >= 0) i = k;
    }
  }

  /// The line with the words already taken blanked out, everything else in place.
  String get rest {
    final c = line.text.split('');
    for (final w in words) {
      if (w.used) c.fillRange(w.start, w.end, ' ');
    }
    return c.join();
  }

  /// Words that say something and that nothing has checked.
  List<String> get left => [for (final w in words) if (!w.used && !_small.contains(w.low)) w.text];

  bool get checked => known && !unsettled && left.isEmpty;
}

class Word {
  Word(this.text, this.start, this.end) : low = text.toLowerCase().replaceAll('’', "'");
  final String text, low;
  final int start, end;
  bool used = false;
}

/// Words that can't change what a line claims. "Not", "if", "or", "stop" and "?"
/// are left out on purpose: leaving one unread must show.
const _small = {
  'a', 'an', 'the', 'and', 'of', 'for', 'to', 'in', 'on', 'at', 'by', 'with', 'from', 'as', 'is', 'are', 'was', 'be', 'been', 'being', 'has', 'have', 'had', 'he', 'she', 'his', 'her', 'him', 'they', 'them', 'their', 'it', 'its', 'we', 'our', 'us', 'i', 'me', 'my', 'you', 'your', //
  'this', 'that', 'there', 'just', 'so', 'please', 'pls', 'thanks', 'kindly', 'also', 'now', 'today', 'tonight', 'currently', 'nb', 'note', 'pt', 'patient', "we're", "i've", "we've", "it's", "he's", "she's", "they're", 'mr', 'mrs', 'ms',
};

/// The same word, allowing one slip of the fingers in a long one.
bool near(String a, String b) => a == b || a.length > 5 && b.length > 5 && within1(a, b) || a.length > 4 && _swapped(a, b);

bool _swapped(String a, String b) {
  if (a.length != b.length) return false;
  var i = 0;
  while (i < a.length && a[i] == b[i]) {
    i++;
  }
  return i + 1 < a.length && a[i] == b[i + 1] && a[i + 1] == b[i] && a.substring(i + 2) == b.substring(i + 2);
}

String _stem(String w) => w.length > 5 ? w.replaceAll(RegExp(r'(ing|ed|es|s)$'), '') : w;

/// Same word, ignoring its ending: "chasing" for "chase", "cultures" for "culture".
bool alike(String a, String b) => near(a, b) || near(_stem(a), _stem(b)) || _stem(a).length > 3 && ('${_stem(a)}e' == b || '${_stem(b)}e' == a);

List<String> wordsOf(String s) => [for (final m in Reading._word.allMatches(s)) m[0]!.toLowerCase().replaceAll('’', "'")];

/// What a line says about a job, from its words alone. Null when it doesn't say.
///
/// Give it the line without the words of the job's own title: "Chase CT report"
/// isn't chasing, and "Complete the form" isn't complete.
JobState? statusIn(String text) {
  var t = text.toLowerCase().replaceAll('’', "'");
  if (_ticked.hasMatch(t)) return JobState.done;
  if (_box.hasMatch(t)) return JobState.todo;
  t = t.replaceAll(_fine, ' ');
  final asked = _request.hasMatch(t);
  if (_doubt.hasMatch(asked ? t.replaceAll('?', ' ') : t)) return JobState.unknown;
  if (_undone.hasMatch(t)) return JobState.notDone;
  if (asked || _yet.hasMatch(t)) return JobState.todo;
  if (_sent.hasMatch(t) || _waiting.hasMatch(t)) return JobState.sent;
  if (_done.hasMatch(t)) return JobState.done;
  if (_still.hasMatch(t)) return JobState.todo;
  return null;
}

/// Says outright that it has gone, rather than that something is awaited.
bool saysSent(String text) => _sent.hasMatch(text.toLowerCase().replaceAll('’', "'"));

/// Takes the words that made [s] the answer.
void takeStatus(Reading r, JobState? s) {
  final also = switch (s) {
    JobState.unknown => [_doubt, _done, _filler],
    JobState.notDone => [_undone, _still, _late, _filler],
    JobState.todo => [_request, _yet, _still, _filler, _box],
    JobState.sent => [_sent, _waiting, _filler],
    JobState.done => [_ticked, _done, _fine, _filler],
    null => [_filler],
  };
  // Spelt with a curly apostrophe or a straight one, the places are the same.
  final t = r.line.text.toLowerCase().replaceAll('’', "'");
  for (final re in also) {
    for (final m in re.allMatches(t)) {
      if ((s == JobState.unknown || s == JobState.notDone) && re != _late) {
        // These reach across the job's name: take the ends, not what lies between.
        final a = m[0]!, first = RegExp(r"^[\w']+(?: (?:sure|known|know|idea|one|word|to|out|yet|heard|confirmed|certain))?").firstMatch(a), last = RegExp(r"[\w'?]+$").firstMatch(a);
        if (first != null) r.takeSpan(m.start, m.start + first.end);
        if (last != null) r.takeSpan(m.start + last.start, m.end);
      } else {
        r.takeSpan(m.start, m.end);
      }
    }
  }
}

const _acts = r'(?:done|sent|taken|completed?|finished|given|happen(?:ed)?|managed?|started|chased|seen)';
final _ticked = RegExp(r'^\W{0,3}\[x\]|[✓✔☑]');
final _box = RegExp(r'^\W{0,3}\[ ?\]|☐');
final _request = RegExp(r"^\W*(?:can|could|would|will) (?:you|someone|somebody|we)\b|\bmake sure\b|\bremember(?: to)?\b|\b(?:someone|somebody|you) (?:needs?|has|have) to\b|\bneeds? to\b|\bhappens\b");
final _doubt = RegExp("\\b(?:no word|not known|unknown|unsure|unclear|uncertain|not sure|not certain|no idea|not confirmed|unconfirmed|(?:don't|do not|didn't) know|can'?t (?:tell|say|confirm)|cannot (?:tell|say|confirm)|"
    "couldn't (?:tell|say|find out|confirm)|nobody (?:knows|could tell|could say|has told|has said)|haven't heard|not heard|either way|what happened|(?:if|whether)\\b[^.;]{0,60}\\b$_acts)\\b|\\?");
final _undone = RegExp("\\b(?:not|never|no one|nobody|hasn't|haven't|wasn't|isn't|didn't|won't be)\\b[^.;,]{0,60}\\b$_acts\\b|\\b(?:didn't|did not|haven't|have not|hasn't|couldn't|could not|unable to|never got|never managed|didn't get to)\\b|\\bnot yet\\b|\\b(?:missed|ran out of time)\\b|\\bnot done\\b");
final _yet = RegExp("\\b(?:to be|needs?|please|when|once|until|get|should be|must be|will be|still to|yet to)\\b[^.;,]{0,60}\\b$_acts\\b");
final _still = RegExp(r"\b(?:to ?do|outstanding|still (?:to do|needs?(?: doing)?)|needs? doing|needed|needs?|due|job|left)\b");
final _sent = RegExp(r"\b(?:sent|in the lab|(?:gone|off|went) to the lab|at the lab|requested)\b");
final _waiting = RegExp(r"\b(?:await\w*|pending|waiting(?: on| for)?|(?:nothing|not|isn't) back(?: yet)?|(?:no|look out for the|chase the) results?(?: yet| back| so far)*|results? (?:is )?(?:not back|pending|awaited|to follow|to come)|in progress|cooking)\b");
final _done = RegExp(r"\b(?:all )?(?:done|completed?|finished|given|taken|sorted|dealt with|(?:taken|took) care of|ticked off|happened)\b");
final _late = RegExp(r'\b(?:ran out of time|not yet|missed)\b');
final _fine = RegExp(r"\bno (?:need to worry|worries|problems?|issues?)(?: about| with)?\b");
final _filler = RegExp(r"\b(?:still|yet|already|earlier|got|get|did|was due|for the (?:night|day) team|night team|day team|look out for)\b");

/// Times of day written in a line, as minutes past midnight, with where they stand.
/// "At 6" could be morning or evening, so it gives both.
List<({Set<int> minutes, int start, int end})> timesIn(String text) {
  final out = <({Set<int> minutes, int start, int end})>[], seen = <(int, int)>[];
  void add(RegExpMatch m, Set<int> v) {
    if (seen.any((s) => m.start < s.$2 && m.end > s.$1)) return;
    seen.add((m.start, m.end));
    out.add((minutes: v, start: m.start, end: m.end));
  }

  for (final m in RegExp(r'\b(1[0-2]|0?\d)(?:[:.]([0-5]\d))? ?([ap])\.?m\b', caseSensitive: false).allMatches(text)) {
    add(m, {(int.parse(m[1]!) % 12 + (m[3]!.toLowerCase() == 'p' ? 12 : 0)) * 60 + int.parse(m[2] ?? '0')});
  }
  for (final m in RegExp(r'\b([01]?\d|2[0-3]):([0-5]\d)\b').allMatches(text)) {
    add(m, {int.parse(m[1]!) * 60 + int.parse(m[2]!)});
  }
  for (final m in RegExp(r'(?<=\b(?:at|by|for|due|before|from|until|around|about) |@ ?)([01]\d|2[0-3])([0-5]\d)(?![\d.]|\s?(?:ml|mg|mmol|units?)\b)', caseSensitive: false).allMatches(text)) {
    add(m, {int.parse(m[1]!) * 60 + int.parse(m[2]!)});
  }
  for (final m in RegExp(r'(?<=\b(?:at|by|before) )(1[0-2]|[1-9])(?=$|[,.;)]|\s(?!\d|ml|mg|mmol|units?|/))', caseSensitive: false).allMatches(text)) {
    final h = int.parse(m[1]!) % 12;
    add(m, {h * 60, (h + 12) * 60});
  }
  return out;
}
