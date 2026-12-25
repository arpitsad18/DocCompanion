import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../core/pdf.dart';
import '../../core/session.dart';
import '../../core/share.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import 'history_model.dart';

class HistoryPreview extends StatefulWidget {
  const HistoryPreview({super.key, required this.template, required this.answers, this.patientId, this.historyId});
  final Template template;
  final Answers answers;
  final String? patientId, historyId;

  @override
  State<HistoryPreview> createState() => _HistoryPreviewState();
}

class _HistoryPreviewState extends State<HistoryPreview> {
  bool _anon = false;

  @override
  Widget build(BuildContext context) {
    final doc = compose(widget.template, widget.answers);
    final row = context.db.byId('patients', widget.patientId);
    final p = row == null ? null : Patient(row);
    final header = p == null ? '' : (_anon ? '${p.initials}, ${p.ageSex}' : [p.name, p.ageSex, p.mrn].whereType<String>().where((s) => s.isNotEmpty).join(', '));
    final text = composeText(doc, header: header);

    Future<void> pdf(bool print) async {
      final settings = context.session.settings;
      final d = PdfDoc(title: '${widget.template.name} history', subtitle: fmtDayTime(DateTime.now()));
      if (p != null) d.patientBox(p, deidentified: _anon);
      for (final s in doc) {
        d.heading(s.title);
        s.lines.forEach(d.paragraph);
      }
      final bytes = await d.build(settings);
      print ? await Printing.layoutPdf(onLayout: (_) => bytes, name: 'History') : await shareBytes(bytes, 'history.pdf', 'application/pdf');
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Preview')),
      body: doc.isEmpty
          ? const Center(child: EmptyState(icon: Icons.assignment_outlined, title: 'Nothing recorded yet', body: 'Answers appear here as you fill in the history.'))
          : Column(children: [
              Expanded(
                child: PageList(top: 8, children: [
                  if (p != null) ...[
                    Panel(
                      padding: EdgeInsets.zero,
                      child: SwitchListTile(
                        title: Text('Leave out name and record number', style: context.t.bodyStrong),
                        subtitle: Text('Free text isn’t checked, so read it through', style: context.t.small),
                        value: _anon,
                        onChanged: (v) => setState(() => _anon = v),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(header, style: context.t.title),
                  ],
                  for (final s in doc) ...[
                    SectionTitle(s.title, top: 18),
                    for (final l in s.lines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Text(l, style: l.startsWith('RED FLAGS') ? context.t.bodyStrong.copyWith(color: context.dc.danger) : context.t.body),
                      ),
                  ],
                ]),
              ),
              Material(
                color: context.dc.surface,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Expanded(
                        child: FilledButton.icon(icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('Export PDF'), onPressed: () => pdf(false)),
                      ),
                      const SizedBox(width: 8),
                      IconButton(tooltip: 'Copy text', icon: const Icon(Icons.copy), onPressed: () => copyText(context, text)),
                      IconButton(tooltip: 'Share text', icon: const Icon(Icons.ios_share), onPressed: () => shareText(text)),
                      IconButton(tooltip: 'Print', icon: const Icon(Icons.print_outlined), onPressed: () => pdf(true)),
                    ]),
                  ),
                ),
              ),
            ]),
    );
  }
}
