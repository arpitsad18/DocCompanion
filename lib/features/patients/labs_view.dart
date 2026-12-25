import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/forms.dart';
import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/labs.dart';
import '../../data/models.dart';

Color flagColor(BuildContext context, Flag f) => f.critical ? context.dc.danger : (f.abnormal ? context.dc.warn : context.dc.ink);

/// Tests down, dates across, newest first: the grid every ward round reads.
class LabsView extends StatelessWidget {
  const LabsView({super.key, required this.patient});
  final Patient patient;

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'labs', 'kv'},
        query: (db) => [for (final r in db.all('SELECT * FROM labs WHERE patient_id = ? ORDER BY taken DESC', [patient.id])) LabResult(r)],
        builder: (context, labs) {
          if (labs.isEmpty) {
            return PageList(children: [
              EmptyState(
                icon: Icons.bloodtype_outlined,
                title: 'No results yet',
                body: 'Enter the values you’re following and see them flagged and trended.',
                action: 'Add results',
                onAction: () => push(context, LabEntryPage(patient: patient), dialog: true),
              ),
            ]);
          }
          final si = context.session.settings.si;
          final times = <DateTime>[];
          for (final l in labs) {
            if (!times.contains(l.taken)) times.add(l.taken);
          }
          final cell = <String, Map<DateTime, LabResult>>{};
          for (final l in labs) {
            (cell[l.test] ??= {})[l.taken] = l;
          }
          final groups = <String, List<LabTest>>{};
          for (final t in labTests) {
            if (cell.containsKey(t.key)) (groups[t.group] ??= []).add(t);
          }
          final scale = MediaQuery.textScalerOf(context);
          final h = 6 + scale.scale(40), w = scale.scale(82), top = 8 + scale.scale(42), bar = 8 + scale.scale(20);
          return PageList(top: 12, children: [
            Row(children: [
              Expanded(child: Text('Tap a test for its trend', style: context.t.small)),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 42)),
                icon: const Icon(Icons.add, size: 20),
                label: const Text('Add results'),
                onPressed: () => push(context, LabEntryPage(patient: patient), dialog: true),
              ),
            ]),
            const SizedBox(height: 12),
            Panel(
              padding: EdgeInsets.zero,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: scale.scale(148).clamp(148, 190),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(height: top),
                    for (final g in groups.entries) ...[
                      _groupBar(context, g.key),
                      for (final t in g.value)
                        InkWell(
                          onTap: () => showTrend(context, patient, t),
                          child: Container(
                            height: h,
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.only(left: 14, right: 6),
                            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(t.name, style: context.t.smallStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                              Text(t.unitFor(si), style: context.t.micro.copyWith(fontSize: 11)),
                            ]),
                          ),
                        ),
                    ],
                  ]),
                ),
                Container(width: 1, height: top + groups.values.fold(0.0, (n, g) => n + bar + g.length * h), color: context.dc.line),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        for (final d in times)
                          InkWell(
                            onLongPress: () => _removeSet(context, d),
                            child: SizedBox(
                              width: w,
                              height: top,
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                Text(fmtShortDate(d), style: context.t.smallStrong),
                                Text(fmtTime(d), style: context.t.mono(12, color: context.dc.ink2)),
                              ]),
                            ),
                          ),
                      ]),
                      for (final g in groups.entries) ...[
                        Container(height: bar, width: w * times.length, color: context.dc.sunken),
                        for (final t in g.value)
                          Row(children: [
                            for (final d in times) SizedBox(width: w, height: h, child: _value(context, t, cell[t.key]![d], si)),
                          ]),
                      ],
                    ]),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            Text('H and L are against typical adult ranges; HH and LL are common critical limits. Your lab’s own ranges come first.',
                style: context.t.small),
          ]);
        },
      );

  Widget _groupBar(BuildContext context, String name) => Container(
        height: 8 + MediaQuery.textScalerOf(context).scale(20),
        color: context.dc.sunken,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 14),
        child: Text(name, style: context.t.micro, maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  Widget? _value(BuildContext context, LabTest t, LabResult? r, bool si) {
    if (r == null) return Center(child: Text('·', style: context.t.small));
    final f = t.flag(r.value, patient.sex, si: si);
    final c = flagColor(context, f);
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Text(t.show(r.value, si).toStringAsFixed(t.dpFor(si)), style: context.t.mono(15, weight: f.abnormal ? 700 : 450, color: c)),
      if (f.abnormal) Padding(padding: const EdgeInsets.only(left: 3), child: Text(f.mark, style: context.t.micro.copyWith(color: c, fontSize: 11))),
    ]);
  }

  Future<void> _removeSet(BuildContext context, DateTime d) async {
    if (await confirm(context, title: 'Delete results from ${midSentence(fmtDayTime(d))}?', body: 'Every value taken at that time is removed.', action: 'Delete')) {
      if (context.mounted) {
        context.db.run('DELETE FROM labs WHERE patient_id = ? AND taken = ?', [patient.id, d.millisecondsSinceEpoch], table: 'labs');
      }
    }
  }
}

Future<void> showTrend(BuildContext context, Patient p, LabTest t) {
  final si = context.session.settings.si;
  final pts = [
    for (final r in context.db.all('SELECT * FROM labs WHERE patient_id = ? AND test = ? ORDER BY taken', [p.id, t.key])) LabResult(r)
  ];
  final r = t.range(p.sex);
  final db = context.db;
  return showDcSheet(context, title: t.name, children: [
    Text(
      'Typical range ${fmtNum(t.show(r.low, si), t.dpFor(si))}–${fmtNum(t.show(r.high, si), t.dpFor(si))} ${t.unitFor(si)}',
      style: context.t.small,
    ),
    const SizedBox(height: 14),
    if (pts.length > 1) TrendChart(points: pts, test: t, sex: p.sex, si: si) else Text('One value so far. Add another to see a trend.', style: context.t.body),
    const SizedBox(height: 14),
    for (final x in pts.reversed)
      Builder(builder: (context) {
        final f = t.flag(x.value, p.sex, si: si);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(fmtDayTime(x.taken), style: context.t.body)),
            Text('${t.show(x.value, si).toStringAsFixed(t.dpFor(si))} ${f.mark}'.trim(),
                style: context.t.mono(16, weight: f.abnormal ? 700 : 450, color: flagColor(context, f))),
            IconButton(
              tooltip: 'Delete value',
              icon: Icon(Icons.close, size: 18, color: context.dc.ink2),
              onPressed: () {
                db.delete('labs', x.id);
                Navigator.pop(context);
              },
            ),
          ]),
        );
      }),
  ]);
}

/// Single series. Touch or drag to read a point; the table below carries the
/// same numbers for anyone who can't use the plot.
class TrendChart extends StatefulWidget {
  const TrendChart({super.key, required this.points, required this.test, required this.sex, required this.si});
  final List<LabResult> points;
  final LabTest test;
  final String? sex;
  final bool si;

  @override
  State<TrendChart> createState() => _TrendChartState();
}

class _TrendChartState extends State<TrendChart> {
  int? _sel;

  @override
  Widget build(BuildContext context) {
    final first = widget.points.first, last = widget.points.last;
    return Semantics(
      label: '${widget.test.name} from ${fmtNum(widget.test.show(first.value, widget.si))} to ${fmtNum(widget.test.show(last.value, widget.si))} over ${widget.points.length} results',
      child: LayoutBuilder(builder: (context, c) {
        final g = _Geometry(widget, Size(c.maxWidth, 210));
        void pick(Offset o) {
          var best = 0;
          for (var i = 1; i < g.pts.length; i++) {
            if ((g.pts[i].dx - o.dx).abs() < (g.pts[best].dx - o.dx).abs()) best = i;
          }
          setState(() => _sel = best);
        }

        return GestureDetector(
          onTapDown: (d) => pick(d.localPosition),
          onHorizontalDragUpdate: (d) => pick(d.localPosition),
          child: CustomPaint(size: g.size, painter: _TrendPainter(g, widget, _sel, context.dc, context.t)),
        );
      }),
    );
  }
}

class _Geometry {
  _Geometry(TrendChart w, this.size) {
    final r = w.test.range(w.sex);
    final v = [for (final p in w.points) p.value];
    lo = [...v, r.low].reduce(min);
    hi = [...v, r.high].reduce(max);
    final pad = max((hi - lo) * .12, hi.abs() * .01 + 1e-6);
    lo = lo > 0 ? max(0, lo - pad) : lo - pad;
    hi += pad;
    plot = Rect.fromLTRB(4, 26, size.width - 46, size.height - 24);
    final t0 = w.points.first.taken.millisecondsSinceEpoch, t1 = w.points.last.taken.millisecondsSinceEpoch;
    pts = [
      for (final p in w.points)
        Offset(plot.left + 6 + (plot.width - 12) * (t1 == t0 ? .5 : (p.taken.millisecondsSinceEpoch - t0) / (t1 - t0)), y(p.value))
    ];
    band = Rect.fromLTRB(plot.left, y(r.high), plot.right, y(r.low));
    refs = [r.low, r.high];
  }
  final Size size;
  late double lo, hi;
  late Rect plot, band;
  late List<Offset> pts;
  late List<double> refs;
  double y(double v) => plot.bottom - (v - lo) / (hi - lo) * plot.height;
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.g, this.w, this.sel, this.dc, this.t);
  final _Geometry g;
  final TrendChart w;
  final int? sel;
  final Dc dc;
  final DcText t;

  void _text(Canvas c, String s, TextStyle style, Offset at, {double align = 0}) {
    final p = TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr)..layout();
    final x = (at.dx - p.width * align).clamp(0.0, max(0.0, g.size.width - p.width)).toDouble();
    p.paint(c, Offset(x, at.dy - p.height / 2));
  }

  String _fmt(double v) => w.test.show(v, w.si).toStringAsFixed(w.test.dpFor(w.si));

  @override
  void paint(Canvas canvas, Size size) {
    // Reference band: neutral, labelled at its edges.
    canvas.drawRect(g.band, Paint()..color = dc.tint);
    for (final v in g.refs) {
      _text(canvas, fmtNum(w.test.show(v, w.si), w.test.dpFor(w.si)), t.mono(11.5, color: dc.ink2), Offset(g.plot.right + 6, g.y(v)));
    }
    canvas.drawLine(g.plot.bottomLeft, g.plot.bottomRight, Paint()..color = dc.line);

    final path = Path()..moveTo(g.pts.first.dx, g.pts.first.dy);
    for (final p in g.pts.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..color = dc.primary);

    if (sel != null) {
      final x = g.pts[sel!].dx;
      canvas.drawLine(Offset(x, g.plot.top), Offset(x, g.plot.bottom), Paint()..color = dc.ink2.withValues(alpha: .5));
    }
    for (final (i, p) in g.pts.indexed) {
      final f = w.test.flag(w.points[i].value, w.sex, si: w.si);
      final c = f.critical ? dc.danger : (f.abnormal ? dc.warn : dc.primary);
      canvas.drawCircle(p, i == sel ? 8 : 6.5, Paint()..color = dc.bg);
      canvas.drawCircle(p, i == sel ? 6 : 4.5, Paint()..color = c);
      if (f.abnormal && i != sel && g.pts.length <= 10) {
        _text(canvas, f.mark, t.micro.copyWith(color: c, fontSize: 11), Offset(p.dx, p.dy + (f == Flag.low || f == Flag.critLow ? 14 : -14)), align: .5);
      }
    }
    _text(canvas, fmtShortDate(w.points.first.taken), t.micro, Offset(g.plot.left, size.height - 8));
    _text(canvas, fmtShortDate(w.points.last.taken), t.micro, Offset(g.plot.right, size.height - 8), align: 1);

    // Readout: the touched point, or the latest.
    final i = sel ?? w.points.length - 1;
    _text(canvas, '${_fmt(w.points[i].value)} ${w.test.unitFor(w.si)}  ${fmtDayTime(w.points[i].taken)}', t.smallStrong, Offset(g.pts[i].dx, 9), align: .5);
  }

  @override
  bool shouldRepaint(_TrendPainter old) => old.sel != sel || old.dc != dc || old.w != w;
}

/// Type a whole panel at once; blanks are skipped.
class LabEntryPage extends StatefulWidget {
  const LabEntryPage({super.key, required this.patient});
  final Patient patient;

  @override
  State<LabEntryPage> createState() => _LabEntryPageState();
}

class _LabEntryPageState extends State<LabEntryPage> {
  final _c = <String, TextEditingController>{};
  DateTime _at = DateTime.now().copyWith(second: 0, millisecond: 0, microsecond: 0);
  bool _dirty = false;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final db = context.db, si = context.session.settings.si;
    final values = <LabTest, double>{};
    for (final t in labTests) {
      final s = _c[t.key]?.text.trim().replaceAll(',', '.') ?? '';
      if (s.isEmpty) continue;
      final v = double.tryParse(s);
      if (v == null || v < 0) return toast(context, 'Check ${t.name}: “$s” isn’t a number');
      values[t] = t.store(v, si);
    }
    if (values.isEmpty) return toast(context, 'Enter at least one value');
    db.transaction(() {
      for (final e in values.entries) {
        db.put('labs', {'patient_id': widget.patient.id, 'test': e.key.key, 'value': e.value, 'taken': _at});
      }
    });
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final si = context.session.settings.si;
    final groups = <String, List<LabTest>>{};
    for (final t in labTests) {
      (groups[t.group] ??= []).add(t);
    }
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        final nav = Navigator.of(context);
        if (await confirm(context, title: 'Discard these results?', body: 'Nothing you typed here will be saved.', action: 'Discard')) nav.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Close', onPressed: () => Navigator.maybePop(context)),
          title: const Text('Add results'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 40)), onPressed: _save, child: const Text('Save')),
            ),
          ],
        ),
        body: PageList(top: 8, children: [
          RowItem(
            title: 'Taken ${midSentence(fmtDayTime(_at))}',
            subtitle: widget.patient.name,
            leading: const Icon(Icons.schedule),
            trailing: const Icon(Icons.edit_outlined, size: 20),
            onTap: () async {
              final d = await pickMoment(context, _at);
              if (d != null) setState(() => _at = d);
            },
          ),
          for (final g in groups.entries) ...[
            SectionTitle(g.key, top: 18),
            RowGroup(children: [
              for (final t in g.value)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                  child: Row(children: [
                    Expanded(child: Text(t.name, style: context.t.body)),
                    SizedBox(
                      width: 96,
                      child: TextField(
                        controller: _c[t.key] ??= TextEditingController(),
                        textAlign: TextAlign.right,
                        style: context.t.mono(16),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        textInputAction: TextInputAction.next,
                        onChanged: (_) {
                          if (!_dirty) setState(() => _dirty = true);
                        },
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '–',
                          fillColor: context.dc.bg,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                        ),
                      ),
                    ),
                    SizedBox(width: 78, child: Padding(padding: const EdgeInsets.only(left: 8), child: Text(t.unitFor(si), style: context.t.small))),
                  ]),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}
