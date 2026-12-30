import 'package:material_ui/material_ui.dart';

import '../../core/forms.dart' show pickMoment;
import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/labs.dart';
import '../../data/models.dart';
import '../notes/note_editor.dart';
import 'calc.dart';

Color levelColor(BuildContext context, Level l) => switch (l) {
      Level.ok => context.dc.ok,
      Level.warn => context.dc.warn,
      Level.danger => context.dc.danger,
      Level.info => context.dc.ink2,
    };

IconData levelIcon(Level l) => switch (l) {
      Level.ok => Icons.check_circle_outline,
      Level.warn => Icons.error_outline,
      Level.danger => Icons.warning_amber_rounded,
      Level.info => Icons.info_outline,
    };

class CalcPage extends StatefulWidget {
  const CalcPage(this.calc, {super.key, this.patientId});
  final Calc calc;
  final String? patientId;

  @override
  State<CalcPage> createState() => _CalcPageState();
}

class _CalcPageState extends State<CalcPage> {
  late final Map<String, Object?> _a = {...widget.calc.initial};

  /// Which option was tapped. Two options can carry the same points.
  late final Map<String, String> _labels = {
    for (final i in widget.calc.inputs)
      if (i case Pick(:final initial?)) i.key: i.options.entries.firstWhere((e) => e.value == initial).key,
  };
  final _c = <String, TextEditingController>{};
  final _si = <String, bool>{};
  final _from = <String, String>{};
  String? _patient;

  @override
  void initState() {
    super.initState();
    final s = context.session.settings;
    WidgetsBinding.instance.addPostFrameCallback((_) => s.touchRecent('calc:${widget.calc.id}'));
    for (final i in widget.calc.inputs) {
      if (i is Num) _si[i.key] = i.si != null && s.si;
    }
    for (final i in widget.calc.inputs) {
      if (i case Num(:final initial?)) _c[i.key] = TextEditingController(text: fmt(_shown(i, initial), 3));
    }
    if (widget.patientId != null) _fill(widget.patientId!);
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  double _shown(Num i, double base) => _si[i.key]! ? base * i.factor : base;

  int _dp(Num i, double shown) => shown.abs() >= 100 ? 0 : (shown.abs() >= 10 ? 1 : 2);

  void _setNum(Num i, String text) {
    final v = double.tryParse(text.trim().replaceAll(',', '.'));
    setState(() {
      _a[i.key] = v == null ? null : (_si[i.key]! ? v / i.factor : v);
      _from.remove(i.key);
    });
  }

  void _flip(Num i) => setState(() {
        _si[i.key] = !_si[i.key]!;
        final v = _a[i.key] as double?;
        if (v != null) {
          final s = _shown(i, v);
          _c[i.key]!.text = fmt(s, _dp(i, s));
        }
      });

  String? _filled;

  void _fill(String patientId) {
    final db = context.db;
    final row = db.byId('patients', patientId);
    if (row == null) return;
    final p = Patient(row);
    var n = 0;
    void put(Num i, double v, String from) {
      _a[i.key] = v;
      final s = _shown(i, v);
      (_c[i.key] ??= TextEditingController()).text = fmt(s, _dp(i, s));
      _from[i.key] = from;
      n++;
    }

    for (final i in widget.calc.inputs) {
      if (i.key == 'sex' && i is Pick && (p.sex == 'female' || p.sex == 'male')) {
        final f = p.sex == 'female';
        _a['sex'] = i.options.values.elementAt(f ? 1 : 0);
        _labels['sex'] = i.options.keys.elementAt(f ? 1 : 0);
        n++;
      }
      if (i is! Num) continue;
      if (i.key == 'age' && i.unit == 'years') {
        final y = RegExp(r'^(\d+)\s*(y|$)').firstMatch(p.age ?? '')?[1];
        if (y != null) put(i, double.parse(y), 'From the record');
      }
      if (i.lab != null && labByKey.containsKey(i.lab)) {
        final r = db.one('SELECT * FROM labs WHERE patient_id = ? AND test = ? ORDER BY taken DESC LIMIT 1', [p.id, i.lab]);
        if (r != null) put(i, LabResult(r).value, 'Result from ${midSentence(fmtDayTime(LabResult(r).taken))}');
      }
    }
    setState(() => _patient = p.id);
    _filled = n == 0 ? 'Nothing in ${p.name}’s record fits this calculator.' : 'Filled in $n from ${p.name}’s record. Check the dates.';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.calc, s = context.session.settings;
    final fav = s.isFavourite('calc:${c.id}');
    return Scaffold(
      appBar: AppBar(
        title: Text(c.name),
        actions: [
          if (c.inputs.any((i) => i.key == 'sex' || i.key == 'age' || i is Num && i.lab != null))
            IconButton(
              tooltip: 'Fill in from a patient',
              icon: const Icon(Icons.person_search_outlined),
              onPressed: () async {
                final p = await pickPatient(context, allowNone: false);
                if (p != null && p.isNotEmpty && mounted) _fill(p);
              },
            ),
          IconButton(
            tooltip: fav ? 'Unpin' : 'Pin to Today',
            icon: Icon(fav ? Icons.push_pin : Icons.push_pin_outlined),
            onPressed: () => setState(() => s.toggleFavourite('calc:${c.id}')),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: PageList(top: 2, bottom: 24, children: [
            Text(c.about, style: context.t.small),
            const SizedBox(height: 14),
            if (_filled != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Semantics(liveRegion: true, child: Text(_filled!, style: context.t.smallStrong.copyWith(color: context.dc.primary))),
              ),
            ..._inputs(context),
            if (c.caution != null) ...[
              const SizedBox(height: 14),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.warning_amber_rounded, size: 20, color: context.dc.warn),
                const SizedBox(width: 10),
                Expanded(child: Text(c.caution!, style: context.t.body)),
              ]),
            ],
            const SizedBox(height: 18),
            Text('Source: ${c.source}', style: context.t.small),
          ]),
        ),
        _Result(calc: c, answers: _a, patientId: _patient),
      ]),
    );
  }

  Iterable<Widget> _inputs(BuildContext context) sync* {
    final ticks = <Tick>[];
    Widget flush() {
      final g = [...ticks];
      ticks.clear();
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: RowGroup(children: [for (final t in g) _tick(context, t)]),
      );
    }

    for (final i in widget.calc.inputs) {
      if (i is Tick) {
        ticks.add(i);
        continue;
      }
      if (ticks.isNotEmpty) yield flush();
      yield Padding(padding: const EdgeInsets.only(bottom: 14), child: switch (i) { Num() => _num(context, i), Pick() => _pick(context, i), Day() => _day(context, i), Tick() => const SizedBox() });
    }
    if (ticks.isNotEmpty) yield flush();
  }

  Widget _tick(BuildContext context, Tick t) => InkWell(
        onTap: () => setState(() => _a[t.key] = _a[t.key] != true),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
          child: Row(children: [
            Checkbox(value: _a[t.key] == true, onChanged: (v) => setState(() => _a[t.key] = v)),
            Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(t.label, style: context.t.body))),
            if (t.points != 1 && t.points != 10)
              Text('${t.points > 0 ? '+' : '−'}${fmt(t.points.abs())}', style: context.t.mono(13, color: context.dc.ink2)),
          ]),
        ),
      );

  Widget _num(BuildContext context, Num i) {
    final v = _a[i.key] as double?;
    final odd = v != null && ((i.min != null && v < i.min!) || (i.max != null && v > i.max!));
    final unit = _si[i.key]! ? i.si! : i.unit;
    return TextField(
      controller: _c[i.key] ??= TextEditingController(),
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: false),
      style: context.t.mono(18, weight: 600),
      textInputAction: TextInputAction.next,
      onChanged: (t) => _setNum(i, t),
      decoration: InputDecoration(
        labelText: i.optional ? '${i.label} (optional)' : i.label,
        helperText: odd
            ? 'That’s outside the usual range (${fmt(_shown(i, i.min!), 1)} to ${fmt(_shown(i, i.max!), 1)} $unit). Check it.'
            : (_from[i.key] ?? i.hint),
        helperMaxLines: 2,
        helperStyle: context.t.small.copyWith(color: odd ? context.dc.danger : null),
        suffixIcon: unit.isEmpty
            ? null
            : i.si == null
                ? Padding(
                    padding: const EdgeInsets.only(right: 14, left: 8),
                    child: Align(widthFactor: 1, alignment: Alignment.centerRight, child: Text(unit, style: context.t.small)),
                  )
                : Tooltip(
                    message: 'Switch units',
                    child: TextButton.icon(
                      onPressed: () => _flip(i),
                      icon: const Icon(Icons.swap_horiz, size: 18),
                      label: Text(unit),
                      style: TextButton.styleFrom(textStyle: context.t.smallStrong, padding: const EdgeInsets.symmetric(horizontal: 12)),
                    ),
                  ),
      ),
    );
  }

  Widget _pick(BuildContext context, Pick i) {
    final short = i.options.length <= 4 && i.options.keys.every((k) => k.length <= 16);
    void set(String label) => setState(() {
          _labels[i.key] = label;
          _a[i.key] = i.options[label];
        });
    final head = Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(i.label, style: context.t.bodyStrong),
        if (i.hint != null) Text(i.hint!, style: context.t.small),
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      head,
      if (short)
        Choice<String>(options: {for (final k in i.options.keys) k: k}, value: _labels[i.key], onChanged: set)
      else
        RowGroup(children: [
          for (final k in i.options.keys)
            InkWell(
              onTap: () => set(k),
              child: Container(
                color: _labels[i.key] == k ? context.dc.tint : null,
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(children: [
                  Icon(_labels[i.key] == k ? Icons.radio_button_checked : Icons.radio_button_off,
                      size: 21, color: _labels[i.key] == k ? context.dc.primary : context.dc.ink2),
                  const SizedBox(width: 12),
                  Expanded(child: Text(k, style: context.t.body)),
                ]),
              ),
            ),
        ]),
    ]);
  }

  Widget _day(BuildContext context, Day i) {
    final d = _a[i.key] as DateTime?;
    return OutlinedButton.icon(
      icon: const Icon(Icons.calendar_today_outlined, size: 19),
      label: Text(d == null ? i.label : '${i.label}: ${fmtDate(d)}'),
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), alignment: Alignment.centerLeft),
      onPressed: () async {
        final r = await pickMoment(context, d ?? DateTime.now().subtract(const Duration(days: 60)), time: false);
        if (r != null) setState(() => _a[i.key] = r);
      },
    );
  }
}

/// Stays on screen while you answer, so the effect of each answer shows.
class _Result extends StatelessWidget {
  const _Result({required this.calc, required this.answers, this.patientId});
  final Calc calc;
  final Map<String, Object?> answers;
  final String? patientId;

  @override
  Widget build(BuildContext context) {
    final left = calc.missing(answers);
    final r = left > 0 ? null : calc.run(V(answers));
    final long = r != null && r.value.length > 14;
    return Material(
      color: context.dc.surface,
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: .4),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .44),
          child: Semantics(
            liveRegion: true,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
              child: SizedBox(
                width: double.infinity,
                child: r == null
                  ? Text(left == 1 ? '1 answer to go' : '$left answers to go', style: context.t.body.copyWith(color: context.dc.ink2))
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(
                          child: Text.rich(TextSpan(children: [
                            TextSpan(text: r.value, style: long ? context.t.title : context.t.mono(32, weight: 700)),
                            if (r.unit.isNotEmpty) TextSpan(text: '  ${r.unit}', style: context.t.small),
                          ])),
                        ),
                        IconButton(tooltip: 'Copy result', icon: const Icon(Icons.copy, size: 21), onPressed: () => copyText(context, '${calc.name}: ${r.text}')),
                        IconButton(
                          tooltip: 'Save to a note',
                          icon: const Icon(Icons.note_add_outlined, size: 22),
                          onPressed: () => openNote(context, patientId: patientId, title: calc.name, body: r.text),
                        ),
                      ]),
                      if (r.band != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2, bottom: 4),
                          child: Row(children: [
                            Icon(levelIcon(r.level), size: 19, color: levelColor(context, r.level)),
                            const SizedBox(width: 7),
                            Expanded(child: Text(r.band!, style: context.t.bodyStrong.copyWith(color: levelColor(context, r.level)))),
                          ]),
                        ),
                      for (final l in r.lines) Padding(padding: const EdgeInsets.only(top: 4, right: 8), child: Text(l, style: context.t.body)),
                    ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
