import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

class Article {
  Article({
    required this.pmid,
    required this.title,
    this.journal = '',
    this.year = '',
    this.month,
    this.volume,
    this.issue,
    this.pages,
    this.authors = const [],
    this.abstract = const [],
    this.doi,
    this.pmc,
    this.types = const [],
  });

  final String pmid, title, journal, year;
  final String? month, volume, issue, pages, doi, pmc;
  final List<String> authors, types;

  /// (label, text); label is empty for unstructured abstracts.
  final List<(String, String)> abstract;

  Uri get pubmedUrl => Uri.parse('https://pubmed.ncbi.nlm.nih.gov/$pmid/');
  Uri? get doiUrl => doi == null ? null : Uri.parse('https://doi.org/${doi!.split('/').map(Uri.encodeComponent).join('/')}');
  Uri? get pmcUrl => pmc == null ? null : Uri.parse('https://pmc.ncbi.nlm.nih.gov/articles/$pmc/');

  String get byline => [
        if (authors.isNotEmpty) authors.length > 2 ? '${authors.first} et al.' : authors.join(', '),
        journal,
        year,
      ].where((s) => s.isNotEmpty).join(' · ');

  /// Vancouver style: first six authors, then et al.
  String get citation {
    final a = authors.length > 6 ? '${authors.take(6).join(', ')}, et al' : authors.join(', ');
    final t = title.endsWith('.') || title.endsWith('?') ? title : '$title.';
    final vol = '${volume ?? ''}${issue == null ? '' : '($issue)'}${pages == null ? '' : ':$pages'}';
    return [
      if (a.isNotEmpty) '$a.',
      t,
      '$journal.',
      '${[year, ?month].join(' ')}${vol.isEmpty ? '.' : ';$vol.'}',
      if (doi != null) 'doi:$doi.',
      'PMID: $pmid.',
    ].join(' ');
  }

  /// Worth a badge in results, strongest evidence first.
  String? get badge {
    for (final (t, l) in const [
      ('Practice Guideline', 'Guideline'), ('Guideline', 'Guideline'), ('Retracted Publication', 'Retracted'), ('Meta-Analysis', 'Meta-analysis'), //
      ('Systematic Review', 'Systematic review'), ('Randomized Controlled Trial', 'RCT'), ('Review', 'Review'), ('Case Reports', 'Case report'), ('Preprint', 'Preprint'),
    ]) {
      if (types.contains(t)) return l;
    }
    return null;
  }

  bool get retracted => types.contains('Retracted Publication');

  Map<String, Object?> toJson() => {
        'pmid': pmid, 'title': title, 'journal': journal, 'year': year, 'month': month, 'volume': volume, 'issue': issue, 'pages': pages, //
        'authors': authors, 'types': types, 'doi': doi, 'pmc': pmc, 'abstract': [for (final (l, t) in abstract) [l, t]],
      };

  factory Article.fromJson(Map<String, dynamic> j) => Article(
        pmid: j['pmid'] as String,
        title: j['title'] as String,
        journal: j['journal'] as String,
        year: j['year'] as String,
        month: j['month'] as String?,
        volume: j['volume'] as String?,
        issue: j['issue'] as String?,
        pages: j['pages'] as String?,
        doi: j['doi'] as String?,
        pmc: j['pmc'] as String?,
        authors: (j['authors'] as List).cast<String>(),
        types: (j['types'] as List).cast<String>(),
        abstract: [for (final a in j['abstract'] as List) ((a as List)[0] as String, a[1] as String)],
      );
}

enum Study {
  any('Anything', ''),
  guideline('Guidelines', '(guideline[pt] OR practice guideline[pt] OR consensus statement[pt])'),
  review('Systematic reviews', '(systematic[sb] OR meta-analysis[pt])'),
  rct('Trials', 'randomized controlled trial[pt]'),
  narrative('Reviews', 'review[pt]'),
  cases('Case reports', 'case reports[pt]');

  const Study(this.label, this.term);
  final String label, term;
}

/// What "Major journals" covers, by MEDLINE abbreviation. A fixed list, because
/// PubMed's own core clinical journals subset no longer returns anything.
const majorJournals = [
  'N Engl J Med', 'Lancet', 'JAMA', 'BMJ', 'Ann Intern Med', 'JAMA Intern Med', 'Nat Med', 'PLoS Med',
  'Cochrane Database Syst Rev', 'CMAJ', 'Mayo Clin Proc', 'Circulation', 'J Am Coll Cardiol', 'Eur Heart J', 'JAMA Cardiol',
  'Intensive Care Med', 'Crit Care Med', 'Am J Respir Crit Care Med', 'Lancet Respir Med', 'Chest', 'Thorax', 'Gut',
  'Gastroenterology', 'Hepatology', 'Kidney Int', 'J Am Soc Nephrol', 'Am J Kidney Dis', 'Diabetes Care',
  'Lancet Diabetes Endocrinol', 'Clin Infect Dis', 'Lancet Infect Dis', 'Blood', 'J Clin Oncol', 'Lancet Oncol', 'Ann Rheum Dis',
  'Lancet Neurol', 'Neurology', 'Stroke', 'JAMA Neurol', 'JAMA Psychiatry', 'Lancet Psychiatry', 'Ann Surg', 'Br J Surg',
  'JAMA Surg', 'Anesthesiology', 'Br J Anaesth', 'Ann Emerg Med', 'Pediatrics', 'JAMA Pediatr', 'Arch Dis Child', 'Obstet Gynecol',
  'Am J Obstet Gynecol', 'BJOG', 'Radiology', 'Ophthalmology', 'J Bone Joint Surg Am', 'JAMA Dermatol', 'Eur Urol',
];

class PubMedError implements Exception {
  PubMedError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// NCBI E-utilities. Needs no key at this rate, and the only thing sent is the
/// search itself.
class PubMed {
  PubMed([http.Client? client]) : _http = client ?? http.Client();
  final http.Client _http;
  static const _host = 'eutils.ncbi.nlm.nih.gov';

  static String term(String q, {Study study = Study.any, bool core = false, bool free = false}) => [
        '(${q.trim()})',
        if (study.term.isNotEmpty) study.term,
        if (core) '(${majorJournals.map((j) => '"$j"[ta]').join(' OR ')})',
        if (free) 'free full text[sb]',
      ].join(' AND ');

  Future<({int total, List<Article> items})> search(String q,
      {Study study = Study.any, bool core = false, bool free = false, int? years, bool newest = false, int start = 0, int size = 20}) async {
    final r = await _get('esearch', {
      'term': term(q, study: study, core: core, free: free),
      'retmode': 'json',
      'retstart': '$start',
      'retmax': '$size',
      'sort': newest ? 'pub_date' : 'relevance',
      if (years != null) ...{'datetype': 'pdat', 'reldate': '${years * 365}'},
    });
    final Map<String, dynamic> res;
    try {
      res = (jsonDecode(r) as Map<String, dynamic>)['esearchresult'] as Map<String, dynamic>;
    } catch (_) {
      throw PubMedError('PubMed sent back something unexpected. Try again in a minute.');
    }
    if (res['ERROR'] != null) throw PubMedError('PubMed couldn’t run that search. Try simpler words.');
    final ids = ((res['idlist'] as List?) ?? const []).cast<String>();
    return (total: int.tryParse('${res['count']}') ?? 0, items: await fetch(ids));
  }

  Future<List<Article>> fetch(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final xml = await _get('efetch', {'id': ids.join(','), 'retmode': 'xml'});
    final List<Article> all;
    try {
      all = parse(xml);
    } catch (_) {
      throw PubMedError('PubMed sent back something unexpected. Try again in a minute.');
    }
    final by = {for (final a in all) a.pmid: a};
    return [for (final id in ids) ?by[id]];
  }

  Future<String> _get(String util, Map<String, String> q) async {
    final uri = Uri.https(_host, '/entrez/eutils/$util.fcgi', {'db': 'pubmed', 'tool': 'doccompanion', ...q});
    for (var attempt = 0;; attempt++) {
      try {
        final r = await _http.get(uri).timeout(const Duration(seconds: 20));
        if (r.statusCode == 200) return utf8.decode(r.bodyBytes);
        if ((r.statusCode == 429 || r.statusCode >= 500) && attempt < 2) {
          await Future<void>.delayed(Duration(milliseconds: 700 * (attempt + 1)));
          continue;
        }
        throw PubMedError(r.statusCode == 429 ? 'PubMed is busy. Try again in a few seconds.' : 'PubMed returned an error (${r.statusCode}). Try again later.');
      } on SocketException {
        throw PubMedError('No connection. Saved articles still work offline.');
      } on TimeoutException {
        throw PubMedError('PubMed took too long to answer. Check your connection and try again.');
      } on http.ClientException {
        throw PubMedError('Couldn’t reach PubMed. Hospital Wi-Fi sometimes blocks it, so try mobile data.');
      }
    }
  }

  static List<Article> parse(String xml) {
    final doc = XmlDocument.parse(xml);
    String? text(XmlElement? e) {
      final t = e?.innerText.replaceAll(RegExp(r'\s+'), ' ').trim();
      return t == null || t.isEmpty ? null : t;
    }

    return [
      for (final a in doc.findAllElements('PubmedArticle'))
        () {
          final cit = a.getElement('MedlineCitation')!, art = cit.getElement('Article')!;
          final issue = art.getElement('Journal')?.getElement('JournalIssue'), date = issue?.getElement('PubDate');
          // References carry ArticleIds too, so look only at the article's own list.
          final ids = {
            for (final i in a.getElement('PubmedData')?.getElement('ArticleIdList')?.findElements('ArticleId') ?? const <XmlElement>[])
              i.getAttribute('IdType'): i.innerText.trim()
          };
          return Article(
            pmid: cit.getElement('PMID')!.innerText,
            title: text(art.getElement('ArticleTitle')) ?? text(art.getElement('VernacularTitle')) ?? 'Untitled',
            journal: text(cit.getElement('MedlineJournalInfo')?.getElement('MedlineTA')) ?? text(art.getElement('Journal')?.getElement('Title')) ?? '',
            year: text(date?.getElement('Year')) ?? RegExp(r'\d{4}').firstMatch(text(date?.getElement('MedlineDate')) ?? '')?[0] ?? '',
            month: text(date?.getElement('Month')),
            volume: text(issue?.getElement('Volume')),
            issue: text(issue?.getElement('Issue')),
            pages: text(art.getElement('Pagination')?.getElement('MedlinePgn')),
            doi: ids['doi'],
            pmc: ids['pmc'],
            types: [for (final t in art.getElement('PublicationTypeList')?.findElements('PublicationType') ?? const <XmlElement>[]) t.innerText],
            authors: [
              for (final p in art.getElement('AuthorList')?.findElements('Author') ?? const <XmlElement>[])
                ?(text(p.getElement('LastName')) == null
                    ? text(p.getElement('CollectiveName'))
                    : [p.getElement('LastName')!.innerText, ?text(p.getElement('Initials'))].join(' ')),
            ],
            abstract: [
              for (final t in art.getElement('Abstract')?.findElements('AbstractText') ?? const <XmlElement>[])
                if (text(t) case final body?) (_sentence(t.getAttribute('Label') ?? ''), body)
            ],
          );
        }()
    ];
  }

  static String _sentence(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();
}
