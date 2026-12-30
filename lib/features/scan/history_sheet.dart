import 'layout.dart';
import 'ocr.dart';

/// Where each part of a printed history belongs in the app's own history form.
/// The first matching heading wins, so longer ones come first.
enum Part {
  story('hpc.story', 'Story', r'(?:history\s*of\s*(?:the\s*)?present(?:ing)?\s*(?:complaint|illness)|present(?:ing)?\s*history|h\.?\s?p\.?\s?[ci]\.?|h/o\s*presenting\s*illness|history|story)'),
  complaint('pc.own', 'Presenting complaint', r'(?:present(?:ing|ed)?\s*(?:complaints?|with)|chief\s*complaints?|reason\s*for\s*admission|p\.?\s?c\.?|c/o|complaints?)'),
  pmh('pmh.pmh', 'Past medical history', r'(?:past\s*(?:medical|surgical|medical\s*(?:and|&)\s*surgical)?\s*history|medical\s*history|previous\s*(?:medical\s*)?history|background|p\.?\s?m\.?\s?h\.?|past\s*history|past\s*(?:medical\s*)?hx)'),
  allergies('dh.allergies', 'Allergies', r'(?:(?:known\s*|drug\s*)?allerg(?:ies|y|ic\s*to)(?:\s*history)?|adverse\s*reactions)'),
  meds('dh.meds', 'Medicines', r'(?:drug\s*history|(?:current\s*|regular\s*)?(?:medications?|medicines|meds|drugs)|treatment\s*history|d\.?\s?h\.?|d\.?hx\.?)'),
  social('sh.other', 'Social history', r'(?:(?:personal\s*(?:and|&)\s*)?social\s*(?:history|circumstances)|(?:personal|social)\s*(?:history|hx)|social|s\.?\s?h\.?)'),
  family('fh.fh', 'Family history', r'(?:family\s*(?:history|hx)|family|f\.?\s?h\.?)'),
  obs('exam.general', 'Observations', r'(?:observations?|vitals?(?:\s*signs)?|vital\s*signs|obs|on\s*examination|examination|o/e)');

  const Part(this.key, this.label, this._heading);

  /// `section.field` in the history form.
  final String key, label;
  final String _heading;
}

class PartRow {
  PartRow(this.part, this.text, this.box, {this.pen = false, this.faint = false, this.blank = false});
  final Part part;

  /// Empty when nothing safe was read. The photo shows what is there.
  final String text;
  final Box box;
  final bool pen, faint;

  /// The heading is printed with nothing under it. Not the same as "none".
  final bool blank;
  bool get ready => !pen && !faint && !blank && text.isNotEmpty;
}

class HistorySheet {
  HistorySheet(this.head, this.parts, this.loose);
  final SheetHead head;
  final List<PartRow> parts;

  /// Lines under no heading the reader knows, so nothing goes missing quietly.
  final List<String> loose;
}

HistorySheet readHistorySheet(PageText page) {
  final l = Layout(page), head = readHead(l);
  final open = <(Part, Word, List<Word>)>[], loose = <String>[];
  var known = true;
  double? margin; // where the first heading starts
  double? column; // where headings start, on a sheet that prints them beside their text
  for (final line in l.lines) {
    if (_heading(line, l.height) case (final p, final n)?) {
      margin ??= line.words.first.x0;
      if (n < line.words.length) column ??= line.words.first.x0;
      known = true;
      open.add((p, line.words.first, line.words.sublist(n)));
    } else if (open.isNotEmpty && _unknownHeading(line, column, margin, l.height)) {
      // What follows belongs to a part the app has no place for. It must not run on into the one above.
      known = false;
      loose.add(line.text);
    } else if (open.isNotEmpty && known) {
      open.last.$3.addAll(line.words);
    } else {
      loose.add(line.text);
    }
  }
  final rows = <PartRow>[];
  for (final (p, first, words) in open) {
    // The same heading twice: join, so neither half is lost.
    final box = Box.around([first, ...words].map((w) => w.box));
    if (words.isEmpty) {
      rows.add(PartRow(p, '', box, blank: true));
      continue;
    }
    final pen = handwritten(words);
    final faint = words.any((w) => w.run.confidence < _sure || !w.run.agrees);
    rows.add(PartRow(p, pen || faint ? '' : tidy(words.map((w) => w.text)), box, pen: pen, faint: faint));
  }
  return HistorySheet(head, rows, loose);
}

/// Words of prose survive a doubtful letter better than numbers do, but a drug
/// name doesn't, so one doubtful word still holds the whole part back.
const _sure = .8;

String tidy(Iterable<String> words) => words.join(' ').replaceAll(RegExp(r'\bSp02\b'), 'SpO2').replaceAllMapped(RegExp(r'\s+([,.;:)])'), (m) => m[1]!).trim();

bool _unknownHeading(Line line, double? column, double? margin, double h) {
  final w = line.words;
  // "OCCUPATION: Bus driver", starting where the other headings do.
  if (margin != null && (w.first.x0 - margin).abs() < h * .8 && RegExp(r'^[A-Za-z][A-Za-z/&-]*(?: [A-Za-z/&-]+){0,3} ?:').hasMatch(line.text)) return true;
  final short = w.length <= 5 && !RegExp(r'[.,;]$').hasMatch(line.text);
  if (short && RegExp(r'(?:\bhistory|\bhx|:)$', caseSensitive: false).hasMatch(line.text)) return true;
  if (short && RegExp(r'^(?:impression|assessment|(?:provisional |working |differential )?diagnosis|investigations?|management|plan|systems? review|review of systems|procedures?|immuni[sz]ations?)$', caseSensitive: false).hasMatch(line.text)) return true;
  if (column == null || (w.first.x0 - column).abs() > h * .8) return false;
  for (var n = 1; n < w.length && n <= 4; n++) {
    if (w[n].x0 - w[n - 1].x1 > h * 1.2) return true;
  }
  return false;
}

(Part, int)? _heading(Line line, double h) {
  final w = line.words;
  for (var n = w.length < 6 ? w.length : 6; n >= 1; n--) {
    final s = [for (var i = 0; i < n; i++) w[i].text].join(' ');
    final colon = s.endsWith(':');
    // A heading is alone on its line, ends in a colon, or has a gap after it.
    if (!(colon || n == w.length || w[n].x0 - w[n - 1].x1 > h * .75)) continue;
    final bare = s.replaceAll(RegExp(r'[\s:.–-]+$'), '').replaceFirst(RegExp(r'^0(?=[A-Za-z])'), 'O');
    for (final p in Part.values) {
      if (RegExp('^${p._heading}\$', caseSensitive: false).hasMatch(bare)) return (p, n);
    }
  }
  return null;
}
