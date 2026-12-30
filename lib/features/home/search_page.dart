import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../media/vault_image.dart';
import '../media/viewer.dart';
import '../notes/note_editor.dart';
import '../patients/patient_page.dart';
import '../research/pubmed.dart';
import '../research/research_page.dart';
import '../tools/sheet_page.dart';
import '../tools/tools.dart';
import '../voice/recording_page.dart';
import '../work/tiles.dart';

typedef Found = ({
  List<Patient> patients, List<Media> media, List<Recording> recordings, List<Note> notes, List<HistoryRow> histories, //
  List<Task> tasks, List<Consult> consults, List<Event> events, List<Rec> sheets, List<Article> articles,
});

/// Every word must appear somewhere in the record. Also matches things that
/// belong to a patient whose name matches.
Found searchAll(Db db, String q, {int limit = 25}) {
  final words = q.trim().split(RegExp(r'\s+')).map((w) => '%${w.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}')}%').toList();
  List<Rec> find(String table, List<String> cols, {bool patient = true, String order = 'updated DESC', String extra = '1'}) {
    final hay = cols.map((c) => "coalesce(x.$c, '')").join(" || ' ' || ");
    final who = patient ? " || ' ' || coalesce((SELECT name FROM patients WHERE id = x.patient_id), '')" : '';
    return db.all(
      "SELECT * FROM $table x WHERE $extra AND ${words.map((_) => "($hay$who) LIKE ? ESCAPE '\\'").join(' AND ')} ORDER BY $order LIMIT $limit",
      words,
    );
  }

  // Categories are stored by code name; let "x-ray" or "scope" find them too.
  final cats = Category.values.where((c) => '${c.label} ${c.short} ${c.name}'.toLowerCase().contains(q.trim().toLowerCase())).map((c) => "'${c.name}'").join(',');
  final media = find('media', ['title', 'note', 'site', 'category'], order: 'taken DESC');
  if (cats.isNotEmpty) {
    final have = {for (final m in media) m['id']};
    media.addAll(db.all('SELECT * FROM media WHERE category IN ($cats) ORDER BY taken DESC LIMIT $limit').where((m) => !have.contains(m['id'])));
  }
  return (
    patients: [for (final r in find('patients', ['name', 'mrn', 'ward', 'bed', 'diagnosis', 'problems', 'meds', 'allergies', 'plan'], patient: false)) Patient(r)],
    media: [for (final r in media) Media(r)],
    recordings: [for (final r in find('recordings', ['title', 'transcript'], extra: "x.state != 'recording'")) Recording(r)],
    notes: [for (final r in find('notes', ['title', 'body'])) Note(r)],
    histories: [for (final r in find('histories', ['title', 'data'])) HistoryRow(r)],
    tasks: [for (final r in find('tasks', ['title'])) Task(r)],
    consults: [for (final r in find('consults', ['specialty', 'contact', 'question', 'background', 'response'])) Consult(r)],
    events: [for (final r in find('events', ['title', 'location', 'notes'], order: 'starts DESC')) Event(r)],
    sheets: find('sheets', ['title', 'body'], patient: false),
    articles: [for (final r in find('articles', ['data', 'note'], patient: false)) Article.fromJson(jsonDecode(r['data'] as String) as Map<String, dynamic>)],
  );
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _c.text.trim();
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: TextField(
            controller: _c,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Patients, notes, pictures, tools',
              suffixIcon: q.isEmpty ? null : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: () => setState(_c.clear)),
            ),
          ),
        ),
      ),
      body: q.length < 2
          ? const EmptyState(icon: Icons.search, title: 'Search everything', body: 'Names, record numbers, note text, transcripts, picture titles, jobs, calculators and saved articles. Nothing leaves this phone.')
          : Live(
              db: context.db,
              tables: Db.tables.toSet(),
              query: (db) => searchAll(db, q),
              builder: (context, f) {
                final tools = allTools.where((t) => t.matches(q)).take(8).toList();
                final none = tools.isEmpty && [f.patients, f.media, f.recordings, f.notes, f.histories, f.tasks, f.consults, f.events, f.sheets, f.articles].every((l) => l.isEmpty);
                List<Widget> group(String title, List<Widget> rows) => rows.isEmpty ? const [] : [SectionTitle(title, top: 18), RowGroup(children: rows)];
                return PageList(children: [
                  ...group('Patients', [
                    for (final p in f.patients)
                      RowItem(title: p.name, subtitle: [p.ageSex, p.place, ?p.diagnosis].where((x) => x.isNotEmpty).join(' · '), leading: PatientBadge(p), onTap: () => push(context, PatientPage(id: p.id))),
                  ]),
                  if (f.media.isNotEmpty) ...[
                    const SectionTitle('Pictures', top: 18),
                    SizedBox(
                      height: 104,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.none,
                        itemCount: f.media.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, i) => Semantics(
                          button: true,
                          label: f.media[i].label,
                          child: InkWell(
                            onTap: () => push(context, ViewerPage(ids: [for (final m in f.media) m.id], index: i)),
                            child: ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 104, child: VaultThumb(f.media[i]))),
                          ),
                        ),
                      ),
                    ),
                  ],
                  ...group('Tools', [for (final t in tools) ToolTile(t)]),
                  ...group('Notes', [for (final n in f.notes) NoteTile(n)]),
                  ...group('Histories', [for (final h in f.histories) HistoryTile(h)]),
                  ...group('Recordings', [for (final r in f.recordings) RecordingTile(r)]),
                  ...group('Jobs', [for (final t in f.tasks) TaskTile(t)]),
                  ...group('Consults', [for (final c in f.consults) ConsultTile(c)]),
                  ...group('Schedule', [for (final e in f.events) EventTile(e, showDay: true)]),
                  ...group('My sheets', [for (final r in f.sheets) RowItem(title: r['title'] as String, onTap: () => push(context, MySheetPage(r['id'] as String)))]),
                  ...group('Saved articles', [for (final a in f.articles) ArticleTile(a)]),
                  if (none) EmptyState(icon: Icons.search_off, title: 'Nothing found for “$q”', body: 'Try part of the name or a single word.'),
                ]);
              },
            ),
    );
  }
}
