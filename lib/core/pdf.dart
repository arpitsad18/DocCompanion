import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/models.dart';
import 'session.dart';

pw.Font? _regular, _bold;

/// The embedded face lacks some signs used in clinical text. Spell them out
/// rather than let "SpO₂" print as "SpO□".
String pdfSafe(String s) {
  const swap = {
    'µ': 'μ', 'α': 'alpha', 'β': 'beta', 'γ': 'gamma', 'δ': 'delta', '′': "'", '→': '->', '←': '<-', '↑': 'up ', '↓': 'down ', '✓': 'Yes', '✔': 'Yes', '☐': '[ ]', '☑': '[x]', //
    '₀': '0', '₁': '1', '₂': '2', '₃': '3', '₄': '4', '₅': '5', '₆': '6', '₇': '7', '₈': '8', '₉': '9',
    '×10⁹': 'x10^9', '×10¹²': 'x10^12', '⁹': '^9', '⁺': '+', '⁻': '-', '⁴': '^4', '\t': '    ',
  };
  for (final e in swap.entries) {
    s = s.replaceAll(e.key, e.value);
  }
  return s;
}

class PdfDoc {
  PdfDoc({required this.title, this.subtitle, this.landscape = false});
  final String title;
  final String? subtitle;
  final bool landscape;
  final body = <pw.Widget>[];

  static const _ink = PdfColor.fromInt(0xFF13211E), _soft = PdfColor.fromInt(0xFF52625E), _line = PdfColor.fromInt(0xFFC9D3D0);
  static const _green = PdfColor.fromInt(0xFF0E5146), _tint = PdfColor.fromInt(0xFFEAF2EF);

  final _used = <int>{};
  String _t(String s) {
    s = pdfSafe(s);
    _used.addAll(s.runes);
    return s;
  }

  pw.TextStyle get _p => const pw.TextStyle(fontSize: 10.5, lineSpacing: 2.5, color: _ink);
  pw.TextStyle get _b => pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: _ink);

  void heading(String s) => body.add(pw.Padding(
        padding: const pw.EdgeInsets.only(top: 13, bottom: 4),
        child: pw.Text(_t(s), style: pw.TextStyle(fontSize: 12.5, fontWeight: pw.FontWeight.bold, color: _green)),
      ));

  /// "Label: value" lines get a bold label.
  void line(String s) {
    s = _t(s);
    final m = RegExp(r'^([A-Z][A-Za-z ,/&()-]{1,42}): ').firstMatch(s);
    body.add(pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3),
      child: m == null
          ? pw.Text(s, style: s.startsWith('RED FLAGS') ? _b : _p)
          : pw.RichText(
              text: pw.TextSpan(children: [
              pw.TextSpan(text: '${m[1]}: ', style: _b),
              pw.TextSpan(text: s.substring(m.end), style: _p),
            ])),
    ));
  }

  void paragraph(String s) {
    for (final l in s.split('\n')) {
      l.trim().isEmpty ? body.add(pw.SizedBox(height: 5)) : line(l);
    }
  }

  void patientBox(Patient p, {bool deidentified = false}) {
    final bits = [
      deidentified ? p.initials : p.name,
      if (p.ageSex.isNotEmpty) p.ageSex,
      if (!deidentified && p.mrn != null) 'Record ${p.mrn}',
      if (!deidentified && p.dob != null) 'Born ${fmtDate(DateTime.parse(p.dob!))}',
      if (p.place.isNotEmpty) p.place,
    ];
    body.add(pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(9),
      decoration: const pw.BoxDecoration(color: _tint, borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(_t(bits.join('   ')), style: _b),
        if (p.allergies != null) pw.Text(_t('Allergies: ${p.allergies}'), style: _p),
      ]),
    ));
  }

  void table(List<String> head, List<List<String>> rows, {Map<int, pw.TableColumnWidth>? widths, bool checkFirst = false}) {
    pw.Widget cell(String s, {bool h = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          child: pw.Text(_t(s), style: pw.TextStyle(fontSize: 9, fontWeight: h ? pw.FontWeight.bold : null, color: h ? _soft : _ink, lineSpacing: 1.6)),
        );
    body.add(pw.Table(
      columnWidths: widths,
      border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: .5), bottom: pw.BorderSide(color: _line, width: .5)),
      children: [
        pw.TableRow(repeat: true, decoration: const pw.BoxDecoration(color: _tint), children: [for (final h in head) cell(h, h: true)]),
        for (final r in rows) pw.TableRow(children: [for (final c in r) cell(c)]),
      ],
    ));
  }

  void images(List<({Uint8List bytes, String caption})> items) {
    body.add(pw.Wrap(spacing: 10, runSpacing: 10, children: [
      for (final i in items)
        pw.SizedBox(
          width: 235,
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Container(height: 175, width: 235, color: PdfColors.black, child: pw.Image(pw.MemoryImage(i.bytes), fit: pw.BoxFit.contain)),
            pw.SizedBox(height: 3),
            pw.Text(_t(i.caption), style: const pw.TextStyle(fontSize: 8.5, color: _soft)),
          ]),
        ),
    ]));
  }

  Future<Uint8List> build(Settings by) async {
    final face = await rootBundle.load('assets/fonts/Pdf-Regular.ttf');
    _regular ??= pw.Font.ttf(face);
    _bold ??= pw.Font.ttf(await rootBundle.load('assets/fonts/Pdf-Bold.ttf'));
    final who = [by.name, by.grade, if (by.registration.isNotEmpty) 'Reg. ${by.registration}', by.hospital].where((s) => s.isNotEmpty).join(', ');
    final glyphs = TtfParser(face).charToGlyphIndexMap;
    final unprintable = _used.any((r) => r > 126 && !glyphs.containsKey(r));
    // No author, producer or patient name in the file's metadata.
    final doc = pw.Document(theme: pw.ThemeData.withFont(base: _regular, bold: _bold));
    doc.addPage(pw.MultiPage(
      pageFormat: landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(42, 38, 42, 34),
      maxPages: 200,
      header: (c) => c.pageNumber > 1
          ? pw.SizedBox()
          : pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 10),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text(_t(title), style: pw.TextStyle(fontSize: 19, fontWeight: pw.FontWeight.bold, color: _ink)),
                pw.Text(_t([?subtitle, if (who.isNotEmpty) who].join('   ')), style: const pw.TextStyle(fontSize: 9.5, color: _soft)),
              ]),
            ),
      footer: (c) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Confidential clinical information', style: const pw.TextStyle(fontSize: 8, color: _soft)),
        pw.Text('Page ${c.pageNumber} of ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: _soft)),
      ]),
      build: (_) => [
        if (unprintable)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 8),
            child: pw.Text('Some text is in a script this PDF can’t print and shows as boxes. Share it as text to keep it whole.', style: _b),
          ),
        ...body,
      ],
    ));
    return doc.save();
  }
}

typedef FixedCol = pw.FixedColumnWidth;
typedef FlexCol = pw.FlexColumnWidth;
