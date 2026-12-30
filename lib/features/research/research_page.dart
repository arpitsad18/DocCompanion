import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/session.dart';
import '../../core/share.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../work/cme_page.dart';
import 'pubmed.dart';

Future<void> openUrl(BuildContext context, Uri u) async {
  final ok = await launchUrl(u, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) toast(context, 'No app on this phone can open that link.');
}

/// Where protocols live. `{q}` takes the current search.
const portals = <(String, String, String, String?)>[
  ('NICE', 'UK guidance, all specialties', 'https://www.nice.org.uk/guidance', 'https://www.nice.org.uk/search?q={q}'),
  ('Trip', 'Searches guidelines and evidence together', 'https://www.tripdatabase.com/', 'https://www.tripdatabase.com/Searchresult?criteria={q}'),
  ('Cochrane Library', 'Systematic reviews', 'https://www.cochranelibrary.com/', null),
  ('WHO guidelines', 'Global', 'https://www.who.int/publications/who-guidelines', null),
  ('ICMR treatment workflows', 'India, one-page protocols', 'https://www.icmr.gov.in/standard-treatment-workflows-stws', null),
  ('Resuscitation Council UK', 'Life support, anaphylaxis', 'https://www.resus.org.uk/professional-library', null),
  ('American Heart Association', 'Cardiac, stroke, CPR', 'https://professional.heart.org/en/guidelines-and-statements', null),
  ('European Society of Cardiology', 'Cardiac', 'https://www.escardio.org/Guidelines', null),
  ('KDIGO', 'Kidney', 'https://kdigo.org/guidelines/', null),
  ('GINA', 'Asthma', 'https://ginasthma.org/', null),
  ('GOLD', 'COPD', 'https://goldcopd.org/', null),
  ('ADA Standards of Care', 'Diabetes', 'https://professional.diabetes.org/standards-of-care', null),
  ('IDSA', 'Infection', 'https://www.idsociety.org/practice-guideline/', null),
  ('Surviving Sepsis Campaign', 'Sepsis', 'https://www.sccm.org/survivingsepsiscampaign', null),
  ('DailyMed', 'US drug labels', 'https://dailymed.nlm.nih.gov/dailymed/', 'https://dailymed.nlm.nih.gov/dailymed/search.cfm?query={q}'),
  ('BNF', 'UK drug doses', 'https://bnf.nice.org.uk/', 'https://bnf.nice.org.uk/search/?q={q}'),
  ('Radiopaedia', 'Imaging cases and signs', 'https://radiopaedia.org/', 'https://radiopaedia.org/search?q={q}'),
  ('Life in the Fast Lane', 'ECGs, critical care', 'https://litfl.com/', 'https://litfl.com/?s={q}'),
  ('DermNet', 'Skin', 'https://dermnetnz.org/', null),
];

class ResearchPage extends StatefulWidget {
  const ResearchPage({super.key, this.query, this.client});
  final String? query;
  final PubMed? client;

  @override
  State<ResearchPage> createState() => _ResearchPageState();
}

class _ResearchPageState extends State<ResearchPage> {
  late final _q = TextEditingController(text: widget.query ?? '');
  late final _pm = widget.client ?? PubMed();
  Study _study = Study.any;
  int? _years;
  bool _core = false, _free = false, _newest = false;
  bool _busy = false;
  String? _error;
  int _total = 0, _run = 0;
  List<Article>? _items;

  @override
  void initState() {
    super.initState();
    if (_q.text.trim().isNotEmpty) _search();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search({bool more = false}) async {
    if (_q.text.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final run = ++_run;
    setState(() {
      _busy = true;
      _error = null;
      if (!more) _items = null;
    });
    try {
      final r = await _pm.search(_q.text, study: _study, core: _core, free: _free, years: _years, newest: _newest, start: more ? _items!.length : 0);
      if (!mounted || run != _run) return;
      setState(() {
        _total = r.total;
        _items = [...?(more ? _items : null), ...r.items];
      });
    } on PubMedError catch (e) {
      if (mounted && run == _run) setState(() => _error = e.message);
    } finally {
      if (mounted && run == _run) setState(() => _busy = false);
    }
  }

  void _set(VoidCallback f) {
    setState(f);
    _search();
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Journals and guidelines'),
            bottom: const TabBar(labelPadding: EdgeInsets.symmetric(horizontal: 4), tabs: [Tab(text: 'PubMed'), Tab(text: 'Guidelines'), Tab(text: 'Saved')]),
          ),
          body: TabBarView(children: [_pubmed(context), _portals(context), const _Saved()]),
        ),
      );

  Widget _field(BuildContext context) => TextField(
        controller: _q,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _search(),
        decoration: InputDecoration(
          hintText: 'Condition, drug or question',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(tooltip: 'Search', icon: const Icon(Icons.arrow_forward), onPressed: _search),
        ),
      );

  Widget _pubmed(BuildContext context) => PageList(top: 14, children: [
        _field(context),
        const SizedBox(height: 10),
        Choice<Study>(scroll: true, options: {for (final s in Study.values) s: s.label}, value: _study, onChanged: (v) => _set(() => _study = v)),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(children: [
            for (final (label, on, f) in [
              ('Last 5 years', _years == 5, () => _years = _years == 5 ? null : 5),
              ('Major journals', _core, () => _core = !_core),
              ('Free full text', _free, () => _free = !_free),
              ('Newest first', _newest, () => _newest = !_newest),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(label: Text(label), selected: on, onSelected: (_) => _set(f)),
              ),
          ]),
        ),
        if (_core)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => showDcSheet<void>(context, title: 'Major journals', children: [
                Text('A fixed list of ${majorJournals.length} general and specialty journals. Good papers appear elsewhere too, so turn this off for a full search.', style: context.t.body),
                const SizedBox(height: 14),
                Text(majorJournals.join(', '), style: context.t.small),
              ]),
              child: Text('See the ${majorJournals.length} journals'),
            ),
          ),
        const SizedBox(height: 6),
        if (_items == null && !_busy && _error == null)
          const EmptyState(
            icon: Icons.menu_book_outlined,
            title: 'Search over 41 million papers',
            body: 'Searches go to PubMed at the US National Library of Medicine. Leave out anything that could identify a patient.',
          ),
        if (_busy && _items == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        if (_error != null) EmptyState(icon: Icons.cloud_off_outlined, title: 'Search didn’t work', body: _error!, action: 'Try again', onAction: _search),
        if (_items != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_total == 0 ? 'No results. Try fewer words or fewer filters.' : '$_total results from PubMed', style: context.t.small),
          ),
          if (_items!.isNotEmpty) RowGroup(children: [for (final a in _items!) ArticleTile(a)]),
          if (_items!.length < _total && _items!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Center(child: OutlinedButton(onPressed: _busy ? null : () => _search(more: true), child: Text(_busy ? 'Loading…' : 'Show more'))),
            ),
        ],
      ]);

  Widget _portals(BuildContext context) => PageList(top: 14, children: [
        _field(context),
        const SizedBox(height: 6),
        Text('Opens in your browser. Sites marked with a magnifier go straight to results for what you typed.', style: context.t.small),
        const SizedBox(height: 12),
        ListenableBuilder(
          listenable: _q,
          builder: (context, _) {
            final q = _q.text.trim();
            return RowGroup(children: [
              for (final (name, what, home, search) in portals)
                RowItem(
                  title: name,
                  subtitle: what,
                  trailing: Icon(q.isNotEmpty && search != null ? Icons.search : Icons.open_in_new, size: 19, color: context.dc.ink2),
                  onTap: () => openUrl(context, Uri.parse(q.isNotEmpty && search != null ? search.replaceFirst('{q}', Uri.encodeQueryComponent(q)) : home)),
                ),
            ]);
          },
        ),
      ]);
}

class ArticleTile extends StatelessWidget {
  const ArticleTile(this.a, {super.key});
  final Article a;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => push(context, ArticlePage(a)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.title, style: context.t.bodyStrong),
            const SizedBox(height: 4),
            Text(a.byline, style: context.t.small),
            if (a.badge != null || a.pmc != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 6, children: [
                  if (a.badge != null) Pill(a.badge!, color: a.retracted ? context.dc.danger : context.dc.primary),
                  if (a.pmc != null) const Pill('Free full text'),
                ]),
              ),
          ]),
        ),
      );
}

class ArticlePage extends StatelessWidget {
  const ArticlePage(this.a, {super.key});
  final Article a;

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'articles'},
        query: (db) => db.byId('articles', a.pmid) != null,
        builder: (context, saved) => Scaffold(
          appBar: AppBar(actions: [
            IconButton(
              tooltip: saved ? 'Remove from saved' : 'Save for offline',
              icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
              onPressed: () => saved ? context.db.delete('articles', a.pmid) : context.db.put('articles', {'id': a.pmid, 'data': jsonEncode(a.toJson())}),
            ),
            IconButton(tooltip: 'Copy citation', icon: const Icon(Icons.format_quote), onPressed: () => copyText(context, a.citation, message: 'Citation copied')),
            IconButton(tooltip: 'Share', icon: const Icon(Icons.ios_share), onPressed: () => shareText('${a.citation}\n${a.doiUrl ?? a.pubmedUrl}')),
          ]),
          body: PageList(children: [
            if (a.badge != null) Align(alignment: Alignment.centerLeft, child: Pill(a.badge!, color: a.retracted ? context.dc.danger : context.dc.primary)),
            const SizedBox(height: 10),
            Text(a.title, style: context.t.title),
            const SizedBox(height: 10),
            Text(a.authors.length > 12 ? '${a.authors.take(12).join(', ')} and ${a.authors.length - 12} more' : a.authors.join(', '), style: context.t.small),
            Text([a.journal, [?a.month, a.year].join(' '), 'PMID ${a.pmid}'].join(' · '), style: context.t.small),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (a.pmcUrl != null) FilledButton.icon(icon: const Icon(Icons.article_outlined), label: const Text('Free full text'), onPressed: () => openUrl(context, a.pmcUrl!)),
              if (a.doiUrl != null) OutlinedButton(onPressed: () => openUrl(context, a.doiUrl!), child: const Text('Publisher')),
              OutlinedButton(onPressed: () => openUrl(context, a.pubmedUrl), child: const Text('PubMed')),
              OutlinedButton(
                onPressed: () => editCme(context, title: a.title, kind: CmeKind.journal, notes: a.citation),
                child: const Text('Log as CME'),
              ),
            ]),
            if (a.abstract.isEmpty)
              Padding(padding: const EdgeInsets.only(top: 24), child: Text('PubMed has no abstract for this one.', style: context.t.small))
            else ...[
              const SectionTitle('Abstract'),
              for (final (l, t) in a.abstract) ...[
                if (l.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6, bottom: 2), child: Text(l, style: context.t.smallStrong)),
                SelectableText(t, style: context.t.body.copyWith(height: 1.55)),
                const SizedBox(height: 8),
              ],
            ],
          ]),
        ),
      );
}

class _Saved extends StatelessWidget {
  const _Saved();

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'articles'},
        query: (db) => [for (final r in db.all('SELECT * FROM articles ORDER BY created DESC')) Article.fromJson(jsonDecode(r['data'] as String) as Map<String, dynamic>)],
        builder: (context, l) => PageList(top: 14, children: [
          if (l.isEmpty)
            const EmptyState(icon: Icons.bookmark_border, title: 'Nothing saved', body: 'Saved abstracts are kept on this phone and open without a connection.')
          else
            RowGroup(children: [for (final a in l) ArticleTile(a)]),
        ]),
      );
}
