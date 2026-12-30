import 'package:material_ui/material_ui.dart';

import '../../core/forms.dart';
import '../../core/session.dart';
import '../../core/share.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../lock/onboarding.dart' show Tube;
import 'sheets.dart';
import 'tools.dart';

class SheetPage extends StatefulWidget {
  const SheetPage(this.sheet, {super.key});
  final Sheet sheet;
  @override
  State<SheetPage> createState() => _SheetPageState();
}

class _SheetPageState extends State<SheetPage> {
  late final _id = 'sheet:${widget.sheet.id}';

  @override
  void initState() {
    super.initState();
    final s = context.session.settings;
    WidgetsBinding.instance.addPostFrameCallback((_) => s.touchRecent(_id));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.sheet, set = context.session.settings;
    final related = [for (final t in s.tools) ?toolById[t]];
    return Scaffold(
      appBar: AppBar(title: Text(s.title), actions: [
        ListenableBuilder(
          listenable: set,
          builder: (context, _) => IconButton(
            tooltip: set.isFavourite(_id) ? 'Unpin' : 'Pin to Today',
            icon: Icon(set.isFavourite(_id) ? Icons.push_pin : Icons.push_pin_outlined),
            onPressed: () => set.toggleFavourite(_id),
          ),
        ),
      ]),
      body: PageList(children: [
        Text('Not yet checked by a clinician. Confirm doses against your local protocol.', style: context.t.small.copyWith(color: context.dc.warn)),
        const SizedBox(height: 12),
        SheetBody(s.body),
        if (related.isNotEmpty) ...[
          const SectionTitle('Use with this'),
          RowGroup(children: [for (final t in related) ToolTile(t)]),
        ],
        const SizedBox(height: 22),
        Text('Based on: ${s.source}.', style: context.t.small),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
            icon: const Icon(Icons.copy_all_outlined, size: 20),
            label: const Text('Make my own version'),
            onPressed: () {
              final id = context.db.put('sheets', {'title': '${s.title} (mine)', 'body': s.body.trim()});
              Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => MySheetPage(id)));
            },
          ),
        ),
      ]),
    );
  }
}

/// A sheet the user wrote.
class MySheetPage extends StatelessWidget {
  const MySheetPage(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'sheets'},
        query: (db) => db.byId('sheets', id),
        builder: (context, r) {
          if (r == null) return Scaffold(appBar: AppBar(), body: const EmptyState(icon: Icons.delete_outline, title: 'Deleted', body: 'This sheet is gone.'));
          final title = r['title'] as String, body = (r['body'] as String?) ?? '';
          return Scaffold(
            appBar: AppBar(title: Text(title), actions: [
              IconButton(tooltip: 'Share', icon: const Icon(Icons.ios_share), onPressed: () => shareText('$title\n\n$body')),
              IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => editSheet(context, r: r)),
            ]),
            body: PageList(children: [
              if (body.isEmpty) EmptyState(icon: Icons.edit_note, title: 'Empty sheet', body: 'Add your points, steps or a table.', action: 'Edit', onAction: () => editSheet(context, r: r)) else SheetBody(body),
            ]),
          );
        },
      );
}

Future<String?> editSheet(BuildContext context, {Map<String, Object?>? r}) => editRecord(
      context,
      table: 'sheets',
      title: r == null ? 'New sheet' : 'Edit sheet',
      deleteNoun: 'sheet',
      initial: r ?? const {},
      fields: const [
        F.text('title', 'Title', required: true, hint: 'Night-shift numbers, Mr Rao’s clinic rules…'),
        F.text('body', 'Content', lines: 12, hint: '# Heading\n- A point\n1. A step\n! A warning\nDrug | Dose'),
      ],
    );

class SheetsPage extends StatefulWidget {
  const SheetsPage({super.key});
  @override
  State<SheetsPage> createState() => _SheetsPageState();
}

class _SheetsPageState extends State<SheetsPage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    bool hit(Sheet s) => _q.trim().toLowerCase().split(RegExp(r'\s+')).every('${s.title} ${s.group} ${s.keywords}'.toLowerCase().contains);
    return Scaffold(
      appBar: AppBar(title: const Text('Cheat sheets')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('My own'),
        onPressed: () async {
          final id = await editSheet(context);
          if (id != null && context.mounted) push(context, MySheetPage(id));
        },
      ),
      body: Live(
        db: context.db,
        tables: const {'sheets'},
        query: (db) => db.all('SELECT * FROM sheets ORDER BY title COLLATE NOCASE'),
        builder: (context, mine) {
          final own = mine.where((r) => '${r['title']} ${r['body']}'.toLowerCase().contains(_q.trim().toLowerCase())).toList();
          return PageList(bottom: 100, children: [
            TextField(
              decoration: const InputDecoration(hintText: 'Condition or topic', prefixIcon: Icon(Icons.search)),
              onChanged: (v) => setState(() => _q = v),
            ),
            if (own.isNotEmpty) ...[
              const SectionTitle('Mine', top: 18),
              RowGroup(children: [for (final r in own) RowItem(title: r['title'] as String, onTap: () => push(context, MySheetPage(r['id'] as String)))]),
            ],
            for (final g in sheetGroups)
              if (sheets.any((s) => s.group == g && hit(s))) ...[
                SectionTitle(g, top: 18),
                RowGroup(children: [
                  for (final s in sheets)
                    if (s.group == g && hit(s))
                      RowItem(title: s.title, trailing: Icon(Icons.chevron_right, color: context.dc.ink2, size: 20), onTap: () => push(context, SheetPage(s))),
                ]),
              ],
            if (own.isEmpty && !sheets.any(hit)) const EmptyState(icon: Icons.search_off, title: 'No sheet matches', body: 'Try another word, or write your own.'),
          ]);
        },
      ),
    );
  }
}

/// Renders the light markup described in sheets.dart.
class SheetBody extends StatelessWidget {
  const SheetBody(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.t, dc = context.dc;
    final lines = text.split('\n').map((l) => l.trimRight()).toList();
    final out = <Widget>[];
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i].trimLeft();
      if (l.isEmpty) continue;
      if (l == '@tubes') {
        out.add(const _DrawOrder());
      } else if (l.startsWith('#')) {
        out.add(Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 6),
          child: Semantics(header: true, child: Text(l.replaceFirst(RegExp(r'^#+\s*'), '').replaceAll('  ', ' '), style: t.heading)),
        ));
      } else if (l.contains('|')) {
        final rows = <List<String>>[];
        while (i < lines.length && lines[i].contains('|')) {
          rows.add([for (final c in lines[i].split('|')) c.trim()]);
          i++;
        }
        i--;
        out.add(Padding(padding: const EdgeInsets.only(top: 10, bottom: 6), child: _Grid(rows)));
      } else if (l.startsWith('!')) {
        out.add(Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: dc.danger.withValues(alpha: context.isDark ? .16 : .07), borderRadius: BorderRadius.circular(10)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.warning_amber_rounded, size: 20, color: dc.danger),
            const SizedBox(width: 10),
            Expanded(child: Text(l.substring(1).trim(), style: t.body)),
          ]),
        ));
      } else {
        final step = RegExp(r'^(\d+)\.\s+(.*)').firstMatch(l);
        final point = l.startsWith('- ');
        out.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: step == null && !point
              ? Text(l, style: t.body)
              : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    width: 26,
                    child: step == null
                        ? Padding(
                            padding: const EdgeInsets.only(top: 9, left: 4),
                            child: Align(alignment: Alignment.topLeft, child: Container(width: 6, height: 6, decoration: BoxDecoration(color: dc.primary, shape: BoxShape.circle))),
                          )
                        : Padding(padding: const EdgeInsets.only(top: 2), child: Text('${step[1]}', style: t.mono(15, weight: 700, color: dc.primary))),
                  ),
                  Expanded(child: Text(step?[2] ?? l.substring(2), style: t.body)),
                ]),
        ));
      }
    }
    return SelectionArea(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out));
  }
}

class _Grid extends StatelessWidget {
  const _Grid(this.rows);
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    final t = context.t, dc = context.dc;
    final n = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    // Share the width by what each column has to say, within limits.
    double weight(int c) => rows.map((r) => c < r.length ? r[c].length : 0).reduce((a, b) => a > b ? a : b).clamp(7, 34).toDouble();
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: dc.surface, border: Border.all(color: dc.line), borderRadius: BorderRadius.circular(12)),
      child: Table(
        columnWidths: {for (var c = 0; c < n; c++) c: FlexColumnWidth(weight(c))},
        border: TableBorder(horizontalInside: BorderSide(color: dc.line)),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          for (final (i, r) in rows.indexed)
            TableRow(
              decoration: i == 0 ? BoxDecoration(color: dc.sunken) : null,
              children: [
                for (var c = 0; c < n; c++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    child: Text(c < r.length ? r[c] : '', style: i == 0 || c == 0 ? t.smallStrong : t.small.copyWith(color: dc.ink)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DrawOrder extends StatelessWidget {
  const _DrawOrder();

  static const _tubes = [
    (Color(0xFF3B3F42), 'Blood cultures', 'Aerobic first with a winged set', 'Sterile, so always first'),
    (Color(0xFF5DAFDB), 'Light blue', 'Citrate', 'PT, APTT, INR, D-dimer'),
    (Color(0xFFC2343B), 'Red', 'Plain or clot activator', 'Serum tests, some drug levels'),
    (Color(0xFFDDA631), 'Gold', 'Gel separator', 'U&E, LFT, CRP, lipids, thyroid, troponin'),
    (Color(0xFF3B8553), 'Green', 'Heparin', 'Plasma chemistry, ammonia (on ice)'),
    (Color(0xFF8D6BC9), 'Purple or pink', 'EDTA', 'FBC, HbA1c, ESR. Pink: group and crossmatch'),
    (Color(0xFF8D989E), 'Grey', 'Fluoride oxalate', 'Glucose, lactate, alcohol'),
  ];

  @override
  Widget build(BuildContext context) => RowGroup(children: [
        for (final (i, (color, name, add, use)) in _tubes.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              SizedBox(width: 24, child: Text('${i + 1}', style: context.t.mono(16, weight: 700, color: context.dc.ink2))),
              Tube(color: color, fill: .55, height: 52),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: context.t.bodyStrong),
                  Text(add, style: context.t.small),
                  Text(use, style: context.t.small.copyWith(color: context.dc.ink)),
                ]),
              ),
            ]),
          ),
      ]);
}
