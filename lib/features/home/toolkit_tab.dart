import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../research/research_page.dart';
import '../tools/calculators.dart';
import '../tools/convert_page.dart';
import '../tools/sheet_page.dart';
import '../tools/sheets.dart';
import '../tools/tools.dart';

class ToolkitTab extends StatefulWidget {
  const ToolkitTab({super.key});
  @override
  State<ToolkitTab> createState() => _ToolkitTabState();
}

class _ToolkitTabState extends State<ToolkitTab> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.session.settings;
    final q = _c.text.trim();
    final hits = q.isEmpty ? const <ToolRef>[] : allTools.where((t) => t.matches(q)).toList();
    Widget door(String title, String sub, IconData icon, Widget page) => Panel(
          onTap: () => push(context, page),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Icon(icon, color: context.dc.primary, size: 27),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.t.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(sub, style: context.t.small, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ]),
        );
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final pinned = [for (final id in s.list('favourites')) ?toolById[id]];
        return PageList(top: 0, bottom: 30, children: [
          Text('Toolkit', style: context.t.display),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            decoration: InputDecoration(
              hintText: 'Calculator, cheat sheet or tool',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: q.isEmpty ? null : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: () => setState(_c.clear)),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          if (q.isNotEmpty) ...[
            if (hits.isNotEmpty) RowGroup(children: [for (final t in hits.take(30)) ToolTile(t)]) else Padding(padding: const EdgeInsets.all(8), child: Text('No tool matches “$q”.', style: context.t.small)),
            const SizedBox(height: 10),
            RowGroup(children: [
              RowItem(
                title: 'Search PubMed for “$q”',
                leading: const Icon(Icons.menu_book_outlined),
                onTap: () => push(context, ResearchPage(query: q)),
              ),
            ]),
          ] else ...[
            GridView.extent(
              // One column once text is too big for two.
              maxCrossAxisExtent: MediaQuery.textScalerOf(context).scale(300) > 420 ? 900 : 300,
              mainAxisExtent: 74 + MediaQuery.textScalerOf(context).scale(42),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                door('Calculators', '${calculators.length} scores and formulas', Icons.calculate_outlined, const CalculatorsPage()),
                door('Cheat sheets', '${sheets.length}, plus your own', Icons.article_outlined, const SheetsPage()),
                door('Journals', 'PubMed and guidelines', Icons.menu_book_outlined, const ResearchPage()),
                door('Converter', 'mg/dL, mmol/L and more', Icons.swap_horiz, const ConvertPage()),
              ],
            ),
            if (pinned.isNotEmpty) ...[
              const SectionTitle('Pinned'),
              RowGroup(children: [for (final t in pinned) ToolTile(t)]),
            ],
            const SectionTitle('Your work'),
            RowGroup(children: [for (final t in allTools) if (t.id.startsWith('page:') && t.id != 'page:convert' && t.id != 'page:research') ToolTile(t)]),
          ],
        ]);
      },
    );
  }
}
