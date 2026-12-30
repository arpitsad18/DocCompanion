import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/forms.dart';
import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/lab_names.dart';
import '../../data/labs.dart';
import '../../data/models.dart';
import '../history/history_model.dart';
import '../history/history_page.dart';
import '../media/camera_page.dart';
import '../media/vault_image.dart';
import '../patients/patient_forms.dart';
import '../ward/draft.dart' show showLab;
import 'history_sheet.dart';
import 'identity.dart';
import 'lab_import.dart';
import 'lab_sheet.dart';
import 'layout.dart' show Printed;
import 'ocr.dart';
import 'reader.dart';

enum SheetKind {
  lab('Lab report'),
  history('History sheet');

  const SheetKind(this.label);
  final String label;
}

/// Photograph a printed sheet, or use a photo already in the vault.
Future<void> startScan(BuildContext context, SheetKind? kind, {String? patientId}) async {
  var k = kind;
  final how = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => StatefulBuilder(
      builder: (context, set) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 24 + MediaQuery.paddingOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Scan a printed sheet', style: context.t.title),
          const SizedBox(height: 12),
          Choice<SheetKind>(options: {for (final x in SheetKind.values) x: x.label}, value: k ?? SheetKind.lab, onChanged: (x) => set(() => k = x)),
          const SizedBox(height: 6),
          RowItem(title: 'Take a photo', subtitle: 'Flat, in good light, one page filling the frame', leading: const Icon(Icons.photo_camera_outlined), onTap: () => Navigator.pop(context, true)),
          RowItem(title: 'Use one from the vault', leading: const Icon(Icons.photo_library_outlined), onTap: () => Navigator.pop(context, false)),
          const SizedBox(height: 4),
          Text('Read on this phone, with no connection. It reads print, not handwriting. Nothing is saved until you’ve checked it.', style: context.t.small),
        ]),
      ),
    ),
  );
  if (how == null || !context.mounted) return;
  final id = how
      ? await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => CameraPage(patientId: patientId, category: Category.document, single: true)))
      : await _fromVault(context, patientId);
  if (id == null || !context.mounted) return;
  await push(context, ScanPage(mediaId: id, kind: k ?? SheetKind.lab, patientId: patientId ?? context.db.byId('media', id)?['patient_id'] as String?));
}

Future<String?> _fromVault(BuildContext context, String? patientId) {
  final all = [
    for (final r in context.db.all("SELECT * FROM media WHERE category IN ('document', 'bloods') ORDER BY patient_id IS NOT ?, taken DESC LIMIT 60", [patientId])) Media(r)
  ];
  return showDcSheet<String>(context, title: 'Choose a photo', children: [
    if (all.isEmpty)
      const EmptyState(icon: Icons.photo_library_outlined, title: 'No reports in the vault', body: 'Take a photo of the sheet instead.')
    else
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: .8,
        children: [for (final m in all) InkWell(onTap: () => Navigator.pop(context, m.id), child: VaultThumb(m))],
      ),
  ]);
}

class ScanPage extends StatefulWidget {
  const ScanPage({super.key, required this.mediaId, required this.kind, this.patientId});
  final String mediaId;
  final SheetKind kind;
  final String? patientId;

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  late final PageReader _reader = newReader();
  final _progress = ValueNotifier<double?>(null);
  late SheetKind _kind = widget.kind;
  ReadPage? _page;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final p = await _reader.read(context.session, widget.mediaId, onProgress: (v) => mounted ? _progress.value = v : null);
      if (!mounted) return p.image.dispose();
      setState(() => _page = p);
    } on ReadCancelled {
      return;
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _reader.cancel();
    _progress.dispose();
    _page?.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    if (page != null && page.text.runs.length >= 3) {
      return _kind == SheetKind.lab
          ? LabReview(key: const ValueKey('lab'), page: page, mediaId: widget.mediaId, patientId: widget.patientId, onOther: () => setState(() => _kind = SheetKind.history))
          : HistoryReview(key: const ValueKey('history'), page: page, mediaId: widget.mediaId, patientId: widget.patientId, onOther: () => setState(() => _kind = SheetKind.lab));
    }
    return Scaffold(
      appBar: AppBar(title: Text(_kind.label)),
      body: PageList(children: [
        if (_error != null || page != null)
          EmptyState(
            icon: Icons.document_scanner_outlined,
            title: 'Couldn’t read this photo',
            body: 'The photo is safe in the vault. Try again with the page flat, in good light and filling the frame, or type it in.',
            action: 'Go back',
            onAction: () => Navigator.pop(context),
          )
        else ...[
          const SizedBox(height: 40),
          Icon(Icons.document_scanner_outlined, size: 44, color: context.dc.primary),
          const SizedBox(height: 16),
          Text('Reading on this phone', style: context.t.title, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          ValueListenableBuilder(valueListenable: _progress, builder: (_, v, _) => LinearProgressIndicator(value: v, borderRadius: BorderRadius.circular(4), minHeight: 6)),
          const SizedBox(height: 24),
          Center(child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))),
        ],
      ]),
    );
  }
}

/// The strip of the photo a value came from. Tap to see it in place.
class Crop extends StatelessWidget {
  const Crop(this.im, this.box, {super.key, required this.label, this.maxHeight = 46, this.whole = false});
  final ui.Image im;
  final Box box;
  final String label;
  final double maxHeight;

  /// Fit the width, for blocks of text. A single row scrolls instead.
  final bool whole;

  Rect get _src {
    final b = box.bounds, pad = box.h * .35;
    return Rect.fromLTRB(max(0, b.left - pad), max(0, b.top - pad), min(im.width.toDouble(), b.right + pad), min(im.height.toDouble(), b.bottom + pad));
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        image: true,
        label: 'Photo of $label. Opens larger',
        excludeSemantics: true,
        child: InkWell(
          onTap: () => push(context, _Photo(im, _src), dialog: true),
          child: LayoutBuilder(builder: (context, c) {
            final s = _src;
            // Wide rows scroll sideways rather than shrink to nothing.
            final h = whole ? min(maxHeight, min(c.maxWidth / s.width, .8) * s.height) : max(min(maxHeight, s.height), min(maxHeight, c.maxWidth * s.height / s.width)), w = h * s.width / s.height;
            return ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: CustomPaint(size: Size(w, h), painter: _CropPainter(im, s)),
              ),
            );
          }),
        ),
      );
}

class _CropPainter extends CustomPainter {
  const _CropPainter(this.im, this.src);
  final ui.Image im;
  final Rect src;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(im, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
  @override
  bool shouldRepaint(_CropPainter o) => o.im != im || o.src != src;
}

class _Photo extends StatelessWidget {
  const _Photo(this.im, this.mark);
  final ui.Image im;
  final Rect mark;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text('On the sheet', style: context.t.heading.copyWith(color: Colors.white))),
        body: SafeArea(
          child: InteractiveViewer(
            maxScale: 8,
            child: Center(child: AspectRatio(aspectRatio: im.width / im.height, child: CustomPaint(painter: _PhotoPainter(im, mark), child: const SizedBox.expand()))),
          ),
        ),
      );
}

class _PhotoPainter extends CustomPainter {
  const _PhotoPainter(this.im, this.mark);
  final ui.Image im;
  final Rect mark;
  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / im.width;
    canvas.drawImageRect(im, Offset.zero & Size(im.width.toDouble(), im.height.toDouble()), Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
    canvas.drawRect(
        Rect.fromLTRB(mark.left * k, mark.top * k, mark.right * k, mark.bottom * k),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFFD97706));
  }

  @override
  bool shouldRepaint(_PhotoPainter o) => o.im != im;
}

/// Whose sheet is it? Shared by both kinds. Holds what the sheet says, which
/// can be corrected against the photo, and says whether saving is allowed.
class WhoseModel extends ChangeNotifier {
  WhoseModel(this.db, {Printed<String>? name, Printed<String>? mrn, DateTime? dob, bool dobUnsure = false, this.patientId})
      : name = name?.value,
        mrn = mrn?.value,
        dob = dobUnsure ? null : dob {
    if (patientId == null) {
      final p = whose([for (final r in db.all('SELECT * FROM patients')) Patient(r)], _sheet);
      patientId = p?.id;
      suggested = p != null;
    }
  }

  final Db db;
  String? name, mrn, patientId;
  DateTime? dob;
  bool suggested = false, _vouched = false;

  bool get vouched => _vouched;
  set vouched(bool v) {
    _vouched = v;
    notifyListeners();
  }

  Whose get _sheet => Whose(name: name, mrn: mrn, dob: dob);
  Patient? get patient => db.byId('patients', patientId) == null ? null : Patient(db.byId('patients', patientId)!);
  Compared? get compared => patient == null ? null : compareWith(patient!, _sheet);

  /// The better fit when the sheet doesn't match the patient it was opened for.
  Patient? get better => compared?.verdict == Verdict.differs ? whose([for (final r in db.all('SELECT * FROM patients')) Patient(r)], _sheet) : null;

  /// Why nothing can be saved yet, or null.
  String? get block => switch (compared?.verdict) {
        null => 'Choose whose sheet this is',
        Verdict.differs => 'The sheet doesn’t match ${patient!.name}',
        Verdict.ask when !vouched => 'Confirm whose sheet this is',
        _ => null,
      };

  void choose(String? id) {
    patientId = id;
    suggested = _vouched = false;
    notifyListeners();
  }

  void correct({required String name, required String mrn}) {
    this.name = name.trim().isEmpty ? null : name.trim();
    this.mrn = mrn.trim().isEmpty ? null : mrn.trim();
    _vouched = false;
    notifyListeners();
  }
}

class WhosePanel extends StatelessWidget {
  const WhosePanel(this.m, {super.key, required this.im, this.boxes = const []});
  final WhoseModel m;
  final ui.Image im;
  final List<(String, Box)> boxes;

  Future<void> _fix(BuildContext context) async {
    final n = TextEditingController(text: m.name ?? ''), r = TextEditingController(text: m.mrn ?? '');
    await showDcSheet<void>(context, title: 'What the sheet says', children: [
      for (final (l, b) in boxes) ...[Crop(im, b, label: l), const SizedBox(height: 8)],
      const SizedBox(height: 4),
      TextField(controller: n, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name on the sheet')),
      const SizedBox(height: 10),
      TextField(controller: r, decoration: const InputDecoration(labelText: 'Record number on the sheet')),
      const SizedBox(height: 14),
      Builder(
        builder: (context) => FilledButton(
          onPressed: () {
            m.correct(name: n.text, mrn: r.text);
            Navigator.pop(context);
          },
          child: const Text('Save'),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: m,
        builder: (context, _) {
          final dc = context.dc, c = m.compared, p = m.patient;
          Widget line(String label, String? sheet, Same s, String? chart) => Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(
                    switch (s) { Same.yes => Icons.check_circle, Same.no => Icons.cancel, Same.maybe => Icons.help, _ => Icons.remove_circle_outline },
                    size: 20,
                    color: switch (s) { Same.yes => dc.ok, Same.no => dc.danger, Same.maybe => dc.warn, _ => dc.ink2 },
                    semanticLabel: switch (s) { Same.yes => 'Matches', Same.no => 'Doesn’t match', Same.maybe => 'Might match', _ => 'Can’t compare' },
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '$label: ', style: context.t.small),
                      TextSpan(text: sheet ?? 'not read', style: context.t.bodyStrong),
                      if (s == Same.no || s == Same.maybe) TextSpan(text: '\nChart says $chart', style: context.t.small),
                      if (s == Same.unknown && sheet != null && p != null) TextSpan(text: '\nNot in the chart', style: context.t.small),
                    ])),
                  ),
                ]),
              );
          final better = m.better;
          return Panel(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(m.suggested ? 'Whose sheet? Matched from the chart' : 'Whose sheet?', style: context.t.smallStrong),
              const SizedBox(height: 6),
              PatientField(patientId: m.patientId, onChanged: m.choose),
              line('Name', m.name, c?.name ?? Same.unknown, p?.name),
              line('Record number', m.mrn, c?.mrn ?? Same.unknown, p?.mrn),
              line('Born', m.dob == null ? null : fmtDate(m.dob!), c?.dob ?? Same.unknown, p?.dob == null ? null : fmtDate(DateTime.parse(p!.dob!))),
              Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => _fix(context), child: const Text('Read it wrong? Correct it'))),
              if (p == null)
                OutlinedButton(
                  onPressed: () async {
                    final id = await editPatient(context, name: m.name);
                    if (id != null) m.choose(id);
                  },
                  child: Text(m.name == null ? 'Add a new patient' : 'Add ${m.name} as a new patient', textAlign: TextAlign.center),
                ),
              if (c?.verdict == Verdict.differs)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: dc.danger.withValues(alpha: context.isDark ? .18 : .08), borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('This may be someone else’s sheet', style: context.t.bodyStrong.copyWith(color: dc.danger)),
                    Text('Nothing can be saved to ${p!.name} while these disagree.', style: context.t.body),
                    if (better != null) TextButton(onPressed: () => m.choose(better.id), child: Text('Switch to ${better.name}')),
                  ]),
                ),
              if (c?.verdict == Verdict.ask)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: m.vouched,
                  onChanged: (v) => m.vouched = v!,
                  title: Text('I’ve checked. This sheet is ${p!.name}’s', style: context.t.body),
                ),
            ]),
          );
        },
      );
}

List<(String, Box)> _headBoxes(Iterable<(String, Printed<Object?>?)> l) => [for (final (n, p) in l) if (p != null) (n, p.box)];

class _Row {
  _Row(this.src) : test = src.test {
    // A doubtful number is shown on the photo, not suggested in the box.
    final safe = src.doubts.every((d) => const {Doubt.specimen, Doubt.twice, Doubt.noUnit, Doubt.oddUnit, Doubt.rangeUnit}.contains(d));
    text = TextEditingController(text: src.value == null || !safe ? '' : _plain(src.raw, src.value!));
    unit = src.unit != null && test != null && toStored(test!, src.unit!) != null ? src.unit : null;
    on = src.ready;
  }
  static String _plain(String raw, double v) => RegExp(r'^\d+(\.\d+)?$').hasMatch(raw) ? raw : (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v');
  final LabRow src;
  final LabTest? test;
  late final TextEditingController text;
  String? unit;
  bool on = false, edited = false;

  double? get value {
    final n = double.tryParse(text.text.trim().replaceAll(',', '.'));
    final k = unit == null ? null : toStored(test!, unit!);
    return n == null || k == null || n < 0 ? null : n * k;
  }

  /// Units the app can turn into its own.
  List<String> get units => {test!.unit, ?test!.si, if (src.unit != null && toStored(test!, src.unit!) != null) src.unit!}.toList();
}

class LabReview extends StatefulWidget {
  const LabReview({super.key, required this.page, required this.mediaId, this.patientId, required this.onOther});
  final ReadPage page;
  final String mediaId;
  final String? patientId;
  final VoidCallback onOther;

  @override
  State<LabReview> createState() => _LabReviewState();
}

class _LabReviewState extends State<LabReview> {
  late final LabSheet _sheet = readLabSheet(widget.page.text);
  late final List<_Row> _rows = [for (final r in _sheet.rows) _Row(r)]..sort((a, b) => (a.on ? 1 : 0) - (b.on ? 1 : 0));
  late final WhoseModel _who = WhoseModel(context.db,
      name: _sheet.head.name, mrn: _sheet.head.mrn, dob: _sheet.head.dob?.value.date, dobUnsure: (_sheet.head.dob?.unsure ?? false) || (_sheet.head.dob?.value.ambiguous ?? false), patientId: widget.patientId)
    ..addListener(_again);
  DateTime? _taken;
  String? _askDate;
  final _repeat = <_Row>{};

  @override
  void initState() {
    super.initState();
    final t = _sheet.head.taken, now = DateTime.now();
    if (t == null) {
      _askDate = _sheet.head.reported == null ? 'No collection date was read.' : 'No collection date was read. It was reported ${midSentence(fmtDate(_sheet.head.reported!.value.date))}.';
    } else if (t.unsure) {
      _askDate = 'The collection date is hard to read.';
    } else if (t.value.ambiguous) {
      _askDate = '“${t.raw.trim()}” could be day first or month first.';
    } else if (t.value.date.isAfter(now.add(const Duration(minutes: 5)))) {
      _askDate = 'The date read, ${fmtDate(t.value.date)}, is in the future.';
    } else if (now.difference(t.value.date) > const Duration(days: 366)) {
      _askDate = 'The date read, ${fmtDate(t.value.date)}, is more than a year ago.';
    } else if (!t.value.hasTime) {
      _askDate = 'No time is printed with ${fmtDate(t.value.date)}.';
    } else {
      _taken = t.value.date;
    }
    _again();
  }

  @override
  void dispose() {
    _who.dispose();
    for (final r in _rows) {
      r.text.dispose();
    }
    super.dispose();
  }

  Clash _clash(_Row r) => _taken == null || _who.patientId == null || r.value == null ? Clash.none : clashFor(context.db, _who.patientId!, r.test!, r.value!, _taken!).clash;

  /// Anything already on file starts switched off, whoever or whenever is chosen.
  void _again() {
    for (final r in _rows) {
      if (_clash(r) != Clash.none) {
        if (r.on) _repeat.add(r);
        r.on = false;
      } else if (_repeat.remove(r)) {
        r.on = r.value != null;
      }
    }
    if (mounted) setState(() {});
  }

  String? _odd(_Row r) {
    final v = r.value;
    if (v == null) return null;
    final t = r.test!, hi = max(t.critHigh ?? t.high, t.high), lo = min(t.critLow ?? t.low, t.low);
    return v > hi * 8 || v < lo / 8 ? 'Far outside the usual range. Check the number and the unit' : null;
  }

  Future<void> _date() async {
    final d = await pickMoment(context, _taken ?? _sheet.head.taken?.value.date ?? DateTime.now());
    if (d == null || !mounted) return;
    if (d.isAfter(DateTime.now().add(const Duration(minutes: 5)))) return toast(context, 'That’s in the future');
    setState(() {
      _taken = d;
      _askDate = null;
    });
    _again();
  }

  List<_Row> get _go => _rows.where((r) => r.on && r.value != null).toList();
  String? get _block => _who.block ?? (_taken == null ? 'Set when the sample was taken' : _go.isEmpty ? 'No results chosen' : null);

  void _save() {
    final l = _go, db = context.db;
    final List<String> ids;
    try {
      ids = saveLabs(db, patientId: _who.patientId!, mediaId: widget.mediaId, taken: _taken!, results: [for (final r in l) (test: r.test!, value: r.value!, box: r.src.box, raw: r.src.raw, edited: r.edited)]);
    } catch (e) {
      return toast(context, 'Nothing was saved. $e');
    }
    HapticFeedback.mediumImpact();
    final name = _who.patient!.name;
    Navigator.pop(context);
    toast(context, '${ids.length == 1 ? '1 result' : '${ids.length} results'} saved for $name', action: 'Undo', onAction: () => db.transaction(() {
          for (final id in ids) {
            db.delete('labs', id);
          }
        }));
  }

  @override
  Widget build(BuildContext context) {
    final im = widget.page.image, h = _sheet.head, dc = context.dc, n = _go.length, si = context.session.settings.si;
    final check = _rows.where((r) => !r.src.ready).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Check the results')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: FilledButton(
            onPressed: _block == null ? _save : null,
            child: Text(_block ?? 'Checked against the photo. Save ${n == 1 ? '1 result' : '$n results'}', textAlign: TextAlign.center),
          ),
        ),
      ),
      body: PageList(children: [
        WhosePanel(_who, im: im, boxes: _headBoxes([('name', h.name), ('record number', h.mrn), ('date of birth', h.dob)])),
        const SizedBox(height: 12),
        Panel(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Sample taken', style: context.t.smallStrong),
            if (h.taken ?? h.reported case final p?) Padding(padding: const EdgeInsets.only(top: 6), child: Crop(im, p.box, label: 'the date', maxHeight: 34)),
            if (_askDate != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_askDate!, style: context.t.body.copyWith(color: dc.warn))),
            TextButton.icon(
              style: TextButton.styleFrom(alignment: Alignment.centerLeft),
              onPressed: _date,
              icon: const Icon(Icons.schedule, size: 20),
              label: Text(_taken == null ? 'Set the date and time' : '${fmtDate(_taken!)}, ${fmtTime(_taken!)}'),
            ),
          ]),
        ),
        if (alreadyImported(context.db, widget.mediaId))
          Padding(padding: const EdgeInsets.only(top: 12), child: Text('This photo has been used before. Results already saved are switched off.', style: context.t.body.copyWith(color: dc.warn))),
        SectionTitle(check == 0 ? '${_rows.length} results' : '${_rows.length} results, $check need you'),
        if (_rows.isEmpty)
          EmptyState(icon: Icons.science_outlined, title: 'No results found', body: 'This page may be something else, or the print may be unclear.', action: 'Read it as a history sheet', onAction: widget.onOther),
        for (final r in _rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ResultCard(
              r,
              im: im,
              clash: _clash(r),
              odd: _odd(r),
              si: si,
              onChanged: () => setState(() {}),
            ),
          ),
        if (_sheet.others.isNotEmpty) ...[
          const SectionTitle('On the sheet, not kept here'),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('The app has no trend for these. They stay on the photo.', style: context.t.small),
              for (final o in _sheet.others) Padding(padding: const EdgeInsets.only(top: 8), child: Crop(im, o.box, label: o.name, maxHeight: 34)),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        Text('Print is misread sometimes, most often when the photo is blurred or creased. Only what you switch on is saved, and each result keeps a link to this photo.', style: context.t.small),
        if (_rows.isNotEmpty) TextButton(onPressed: widget.onOther, child: const Text('Not a lab report? Read it as a history')),
      ]),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard(this.r, {required this.im, required this.clash, required this.odd, required this.si, required this.onChanged});
  final _Row r;
  final ui.Image im;
  final Clash clash;
  final String? odd;
  final bool si;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final t = r.test!, dc = context.dc, big = MediaQuery.textScalerOf(context).scale(1) > 1.4;
    final notes = [
      if (!r.edited) for (final d in r.src.doubts) d.text,
      if (clash == Clash.same) 'Already saved for this time',
      if (clash == Clash.different) 'A different value is saved for this time. Switch on to keep both',
      ?odd,
    ];
    void set(VoidCallback f) {
      f();
      onChanged();
    }

    final field = TextField(
      controller: r.text,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: context.t.mono(18, weight: 600),
      decoration: InputDecoration(labelText: 'Value', isDense: true, hintText: r.src.ready ? null : 'From the photo'),
      onChanged: (_) => set(() {
        r
          ..edited = true
          ..on = r.value != null && clash != Clash.same;
      }),
    );
    final unit = DropdownButtonFormField<String>(
      initialValue: r.unit,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Unit', isDense: true),
      items: [for (final u in r.units) DropdownMenuItem(value: u, child: Text(u, overflow: TextOverflow.ellipsis))],
      onChanged: (u) => set(() {
        r
          ..unit = u
          ..edited = true
          ..on = r.value != null && clash != Clash.same;
      }),
    );
    final shown = r.value;
    final converted = shown != null && r.unit != t.unitFor(si) ? 'Shows as ${showLab(t, shown, si)}' : null;
    return Panel(
      padding: const EdgeInsets.fromLTRB(14, 6, 10, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(t.name, style: context.t.heading)),
          Semantics(
            label: 'Save ${t.name}',
            child: Switch(value: r.on, onChanged: r.value == null || clash == Clash.same ? null : (v) => set(() => r.on = v)),
          ),
        ]),
        Crop(im, r.src.box, label: t.name),
        const SizedBox(height: 10),
        if (big) ...[field, const SizedBox(height: 10), unit] else Row(children: [Expanded(child: field), const SizedBox(width: 10), Expanded(child: unit)]),
        if (converted != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(converted, style: context.t.small)),
        for (final n in notes)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.error_outline, size: 18, color: dc.warn),
              const SizedBox(width: 6),
              Expanded(child: Text(n, style: context.t.small.copyWith(color: dc.warn))),
            ]),
          ),
      ]),
    );
  }
}

class HistoryReview extends StatefulWidget {
  const HistoryReview({super.key, required this.page, required this.mediaId, this.patientId, required this.onOther});
  final ReadPage page;
  final String mediaId;
  final String? patientId;
  final VoidCallback onOther;
  @override
  State<HistoryReview> createState() => _HistoryReviewState();
}

class _HistoryReviewState extends State<HistoryReview> {
  late final HistorySheet _sheet = readHistorySheet(widget.page.text);
  late final _c = [for (final p in _sheet.parts) TextEditingController(text: p.ready ? p.text : '')];
  late final WhoseModel _who = WhoseModel(context.db,
      name: _sheet.head.name, mrn: _sheet.head.mrn, dob: _sheet.head.dob?.value.date, dobUnsure: (_sheet.head.dob?.unsure ?? false) || (_sheet.head.dob?.value.ambiguous ?? false), patientId: widget.patientId)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _who.dispose();
    for (final c in _c) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final a = Answers(), taken = _sheet.head.taken;
    for (final (i, p) in _sheet.parts.indexed) {
      final t = _c[i].text.trim();
      if (t.isEmpty) continue;
      a.text[p.part.key] = a.get(p.part.key).isEmpty ? t : '${a.get(p.part.key)}\n$t';
    }
    final dated = taken != null && !taken.unsure && !taken.value.ambiguous && !taken.value.date.isAfter(DateTime.now()) ? ', ${fmtDate(taken.value.date)}' : '';
    final db = context.db;
    final id = db.transaction(() {
      final id = db.put('histories', {
        'patient_id': _who.patientId,
        'template': 'medical',
        'title': 'From a printed sheet$dated',
        'data': jsonEncode(a.toJson()),
        'source': jsonEncode({'media': widget.mediaId}),
      });
      db.put('media', {'id': widget.mediaId, 'patient_id': _who.patientId});
      return id;
    });
    HapticFeedback.mediumImpact();
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => HistoryPage(id: id)));
  }

  @override
  Widget build(BuildContext context) {
    final im = widget.page.image, h = _sheet.head, dc = context.dc;
    final n = _c.where((c) => c.text.trim().isNotEmpty).length;
    final block = _who.block ?? (n == 0 ? 'Nothing to save yet' : null);
    return Scaffold(
      appBar: AppBar(title: const Text('Check the history')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: FilledButton(onPressed: block == null ? _save : null, child: Text(block ?? 'Checked against the photo. Save as a history', textAlign: TextAlign.center)),
        ),
      ),
      body: PageList(children: [
        WhosePanel(_who, im: im, boxes: _headBoxes([('name', h.name), ('record number', h.mrn), ('date of birth', h.dob)])),
        if (alreadyImported(context.db, widget.mediaId))
          Padding(padding: const EdgeInsets.only(top: 12), child: Text('A history was already made from this photo. Saving again makes a second one.', style: context.t.body.copyWith(color: dc.warn))),
        const SizedBox(height: 14),
        if (_sheet.parts.isEmpty)
          EmptyState(icon: Icons.assignment_outlined, title: 'No headings found', body: 'This reads sheets with printed headings such as “Past medical history”.', action: 'Read it as a lab report', onAction: widget.onOther),
        for (final (i, p) in _sheet.parts.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(p.part.label, style: context.t.heading),
                const SizedBox(height: 6),
                Crop(im, p.box, label: p.part.label, maxHeight: 320, whole: true),
                const SizedBox(height: 8),
                if (!p.ready)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                        p.blank
                            ? 'Nothing is printed here. That doesn’t mean “none”.'
                            : p.pen
                                ? 'Looks handwritten, so it wasn’t read. Type it, or leave it blank.'
                                : 'Too unclear to read safely. Type it, or leave it blank.',
                        style: context.t.small.copyWith(color: dc.warn)),
                  ),
                TextField(
                  controller: _c[i],
                  minLines: 1,
                  maxLines: 8,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(labelText: p.ready ? null : 'From the photo', isDense: true),
                  onChanged: (_) => setState(() {}),
                ),
              ]),
            ),
          ),
        if (_sheet.loose.isNotEmpty) ...[
          const SectionTitle('Not under any heading'),
          Panel(child: Text(_sheet.loose.join('\n'), style: context.t.small)),
        ],
        const SizedBox(height: 12),
        Text('Saved as a new history that you can go on editing. The patient’s allergies, medicines and plan in the chart are not changed.', style: context.t.small),
        if (_sheet.parts.isNotEmpty) TextButton(onPressed: widget.onOther, child: const Text('Not a history? Read it as a lab report')),
      ]),
    );
  }
}
