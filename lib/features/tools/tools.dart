import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../research/research_page.dart';
import '../schedule/schedule_page.dart';
import '../work/cme_page.dart';
import '../work/handover_page.dart';
import '../work/logbook_page.dart';
import '../work/tasks_page.dart';
import 'calc_page.dart';
import 'calculators.dart';
import 'convert_page.dart';
import 'sheet_page.dart';
import 'sheets.dart';

/// Anything that can be pinned, searched for or opened by id.
class ToolRef {
  const ToolRef(this.id, this.title, this.subtitle, this.icon, this.open, {this.keywords = ''});
  final String id, title, subtitle, keywords;
  final IconData icon;
  final Widget Function() open;

  bool matches(String q) {
    final hay = '$title $subtitle $keywords'.toLowerCase();
    return q.toLowerCase().split(RegExp(r'\s+')).every(hay.contains);
  }
}

final allTools = <ToolRef>[
  ToolRef('page:convert', 'Unit converter', 'mg/dL, mmol/L, °C, kg and more', Icons.swap_horiz, () => const ConvertPage(), keywords: 'units si'),
  ToolRef('page:research', 'Journals and guidelines', 'Search PubMed and guideline sites', Icons.menu_book_outlined, () => const ResearchPage(), keywords: 'pubmed article protocol paper'),
  ToolRef('page:schedule', 'Schedule', 'Clinics, shifts, meetings', Icons.calendar_month_outlined, () => const SchedulePage(), keywords: 'appointment calendar meeting'),
  ToolRef('page:tasks', 'Jobs', 'To do', Icons.checklist, () => const TasksPage(), keywords: 'tasks todo'),
  ToolRef('page:consults', 'Consults', 'Asked and answered', Icons.forum_outlined, () => const ConsultsPage(), keywords: 'referral sbar'),
  ToolRef('page:handover', 'Handover', 'Draft, check and hand over in I-PASS order', Icons.sync_alt, () => const HandoverPage(), keywords: 'signout ipass ward'),
  ToolRef('page:cme', 'CME', 'Credits and certificates', Icons.school_outlined, () => const CmePage(), keywords: 'cpd conference credits'),
  ToolRef('page:logbook', 'Procedure logbook', 'For your training portfolio', Icons.fact_check_outlined, () => const LogbookPage(), keywords: 'procedures portfolio'),
  for (final c in calculators) ToolRef('calc:${c.id}', c.name, c.about, Icons.calculate_outlined, () => CalcPage(c), keywords: '${c.keywords} ${c.group}'),
  for (final s in sheets) ToolRef('sheet:${s.id}', s.title, s.group, Icons.article_outlined, () => SheetPage(s), keywords: s.keywords),
];

final toolById = {for (final t in allTools) t.id: t};

class ToolTile extends StatelessWidget {
  const ToolTile(this.t, {super.key});
  final ToolRef t;

  @override
  Widget build(BuildContext context) => RowItem(
        title: t.title,
        subtitle: t.subtitle,
        leading: Icon(t.icon),
        trailing: Icon(Icons.chevron_right, color: context.dc.ink2, size: 20),
        onTap: () => push(context, t.open()),
      );
}

class CalculatorsPage extends StatefulWidget {
  const CalculatorsPage({super.key});
  @override
  State<CalculatorsPage> createState() => _CalculatorsPageState();
}

class _CalculatorsPageState extends State<CalculatorsPage> {
  String _q = '';
  String? _group;

  @override
  Widget build(BuildContext context) {
    final refs = allTools.where((t) => t.id.startsWith('calc:')).toList();
    final hits = refs.where((t) => t.matches(_q.trim()) && (_group == null || calcById[t.id.substring(5)]!.group == _group)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Calculators')),
      body: PageList(children: [
        TextField(
          decoration: const InputDecoration(hintText: 'Name, condition or drug', prefixIcon: Icon(Icons.search)),
          onChanged: (v) => setState(() => _q = v),
        ),
        const SizedBox(height: 10),
        Choice<String?>(scroll: true, options: {null: 'All ${refs.length}', for (final g in calcGroups) g: g}, value: _group, onChanged: (v) => setState(() => _group = v)),
        if (hits.isEmpty) const EmptyState(icon: Icons.search_off, title: 'No calculator matches', body: 'Try the condition, such as “bleed” or “stroke”.'),
        for (final g in calcGroups)
          if (hits.any((t) => calcById[t.id.substring(5)]!.group == g)) ...[
            SectionTitle(g, top: 18),
            RowGroup(children: [
              for (final t in hits.where((t) => calcById[t.id.substring(5)]!.group == g))
                RowItem(title: t.title, subtitle: t.subtitle, trailing: Icon(Icons.chevron_right, color: context.dc.ink2, size: 20), onTap: () => push(context, t.open())),
            ]),
          ],
      ]),
    );
  }
}

/// What the user pinned, then what they used last.
List<ToolRef> quickTools(Settings s, {int max = 6}) {
  final ids = {...s.list('favourites'), ...s.list('recents'), 'calc:egfr', 'calc:news2', 'sheet:abg', 'calc:qtc', 'sheet:als', 'page:convert'};
  return ids.map((id) => toolById[id]).nonNulls.take(max).toList();
}
