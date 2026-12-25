import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../voice/dictation.dart';
import 'history_export.dart';
import 'history_model.dart';

Future<void> startHistory(BuildContext context, {String? patientId}) async {
  final t = await showDcSheet<Template>(context, title: 'Take a history', children: [
    for (final t in templates) RowItem(title: t.name, subtitle: t.about, onTap: () => Navigator.pop(context, t)),
  ]);
  if (t == null || !context.mounted) return;
  await push(context, HistoryPage(template: t, patientId: patientId));
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, this.id, this.template, this.patientId});
  final String? id, patientId;
  final Template? template;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> with WidgetsBindingObserver {
  late final Db _db = context.db;
  late String? _id = widget.id;
  late final HistoryRow? _row = _db.byId('histories', widget.id) == null ? null : HistoryRow(_db.byId('histories', widget.id)!);
  late final Template _t = _row == null ? widget.template! : templateById(_row.template);
  late final Answers _a = Answers(_row?.data);
  late String? _patient = _row?.patientId ?? widget.patientId;
  final _c = <String, TextEditingController>{};
  final _scroll = ScrollController();
  final _tabs = ScrollController();
  int _step = 0;
  Timer? _debounce;

  Section get _s => sections[_t.sections[_step]]!;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Carry over what's already on the patient's record.
    final row = _db.byId('patients', _patient);
    if (_row == null && row != null) {
      final p = Patient(row);
      if (p.allergies != null) _a.text['dh.allergies'] = p.allergies!;
      if (p.meds != null) _a.text['dh.meds'] = p.meds!;
      if (p.problems != null) _a.text['pmh.pmh'] = p.problems!;
    }
  }

  void _later() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _save);
  }

  void _save() {
    _debounce?.cancel();
    if (_id == null && !_t.sections.any(_a.touched)) return;
    _id = _db.put('histories', {
      'id': ?_id,
      'patient_id': _patient,
      'template': _t.id,
      'title': _a.complaintNames.isEmpty ? '${_t.name} history' : _a.complaintNames.join(', '),
      'data': jsonEncode(_a.toJson()),
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _save();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _save();
    _debounce?.cancel();
    for (final c in _c.values) {
      c.dispose();
    }
    _scroll.dispose();
    _tabs.dispose();
    super.dispose();
  }

  void _go(int i) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _step = i);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (_tabs.hasClients) {
      _tabs.animateTo((i * 96.0 - 60).clamp(0, _tabs.position.maxScrollExtent),
          duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    }
  }

  void _tri(String group, String item) {
    HapticFeedback.selectionClick();
    setState(() => _a.cycle(group, item));
    _later();
  }

  TextEditingController _ctl(String key) => _c[key] ??= TextEditingController(text: _a.text[key])
    ..addListener(() {
      if (_a.text[key] == _c[key]!.text) return;
      _a.text[key] = _c[key]!.text;
      _later();
    });

  @override
  Widget build(BuildContext context) {
    final last = _step == _t.sections.length - 1;
    return Scaffold(
      appBar: AppBar(
        title: Text('${_t.name} history'),
        actions: [
          TextButton(
            onPressed: () {
              _save();
              push(context, HistoryPreview(template: _t, answers: _a, patientId: _patient, historyId: _id));
            },
            child: const Text('Preview'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(children: [
        SizedBox(
          height: 46,
          child: ListView.builder(
            controller: _tabs,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: _t.sections.length,
            itemBuilder: (context, i) {
              final s = sections[_t.sections[i]]!;
              final on = i == _step, done = _a.touched(s.id);
              return Semantics(
                selected: on,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _go(i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: on ? context.dc.primary : Colors.transparent, width: 2.5)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (done) ...[Icon(Icons.check, size: 15, color: context.dc.ok), const SizedBox(width: 4)],
                      Text(s.title, style: on ? context.t.bodyStrong : context.t.body.copyWith(color: context.dc.ink2)),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
        const Divider(),
        Expanded(
          child: PageList(controller: _scroll, top: 14, bottom: 24, children: [
            if (_step == 0) ...[
              PatientField(
                patientId: _patient,
                onChanged: (v) {
                  setState(() => _patient = v);
                  _save();
                },
              ),
              const SizedBox(height: 18),
            ],
            ..._body(context, _s),
          ]),
        ),
        Material(
          color: context.dc.surface,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(children: [
                IconButton(
                  tooltip: 'Previous section',
                  onPressed: _step == 0 ? null : () => _go(_step - 1),
                  icon: const Icon(Icons.arrow_back),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: FilledButton(
                    onPressed: last
                        ? () {
                            _save();
                            push(context, HistoryPreview(template: _t, answers: _a, patientId: _patient, historyId: _id));
                          }
                        : () => _go(_step + 1),
                    child: Text(last ? 'Preview and export' : 'Next: ${sections[_t.sections[_step + 1]]!.title}'),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  List<Widget> _body(BuildContext context, Section s) {
    switch (s.kind) {
      case Kind.complaint:
        return [
          Text('What brought them in?', style: context.t.heading),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 2, children: [
            for (final c in complaints)
              FilterChip(
                label: Text(c.name),
                selected: _a.complaintNames.contains(c.name),
                labelStyle: context.t.smallStrong
                    .copyWith(color: _a.complaintNames.contains(c.name) ? context.dc.onPrimary : context.dc.ink),
                onSelected: (v) {
                  setState(() => v ? _a.complaintNames.add(c.name) : _a.complaintNames.remove(c.name));
                  _later();
                },
              ),
          ]),
          const SizedBox(height: 14),
          for (final f in s.fields) _text('pc.${f.key}', f, quick: f.key == 'duration' ? const ['today', '2 days', '1 week', '1 month'] : const []),
        ];
      case Kind.hpc:
        return [
          if (_a.complaintNames.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Pick a complaint in the first section to get its prompts, or write the story below.', style: context.t.small),
            )
          else
            const _TriLegend(),
          for (final n in _a.complaintNames)
            if (complaintByName(n) case final c?) ...[
              Text(n, style: context.t.title),
              const SizedBox(height: 10),
              for (final e in c.ask.entries) _text('hpc.$n.${e.key}', Field(e.key, e.key, quick: e.value)),
              _triBlock('Associated symptoms', 'hpc.$n.assoc', c.assoc),
              _triBlock('Red flags', 'hpc.$n.flags', c.flags, danger: true),
              _triBlock('Risk factors', 'hpc.$n.risks', c.risks),
              const SizedBox(height: 14),
            ],
          _text('hpc.story', const Field('story', 'The story in full', lines: 5)),
        ];
      case Kind.tri || Kind.exam:
        return [
          const _TriLegend(),
          _triBlock(s.kind == Kind.exam ? 'General signs' : null, s.id, s.items),
          const SizedBox(height: 8),
          for (final f in s.fields) _text('${s.id}.${f.key}', f),
        ];
      case Kind.vitals:
        return [
          LayoutBuilder(
            builder: (context, box) => Wrap(spacing: 12, runSpacing: 14, children: [
              for (final f in s.fields)
                SizedBox(
                  width: (box.maxWidth - 12) / 2,
                  child: TextField(
                    controller: _ctl('${s.id}.${f.key}'),
                    style: context.t.mono(17),
                    keyboardType: f.key == 'bp' || f.key == 'o2' ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(labelText: f.label, hintText: f.key == 'bp' ? '120/80' : null),
                  ),
                ),
            ]),
          ),
        ];
      case Kind.text:
        return [for (final f in s.fields) _text('${s.id}.${f.key}', f)];
    }
  }

  Widget _triBlock(String? title, String group, List<String> items, {bool danger = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: title == null ? const SizedBox() : Text(title, style: context.t.heading)),
            if (items.any((i) => _a.state(group, i) == 0))
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 38), textStyle: context.t.smallStrong),
                onPressed: () {
                  setState(() => _a.denyRest(group, items));
                  _later();
                },
                child: const Text('Rest denied'),
              ),
          ]),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final i in items) TriChip(label: i, state: _a.state(group, i), danger: danger, onTap: () => _tri(group, i)),
          ]),
        ]),
      );

  Widget _text(String key, Field f, {List<String> quick = const []}) {
    final c = _ctl(key);
    final q = f.quick.isEmpty ? quick : f.quick;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: c,
          minLines: f.lines,
          maxLines: f.lines == 1 ? 1 : 14,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: f.label,
            alignLabelWithHint: f.lines > 1,
            suffixIcon: f.lines > 1
                ? IconButton(
                    tooltip: 'Dictate ${f.label.toLowerCase()}',
                    icon: const Icon(Icons.mic_none),
                    onPressed: () async {
                      final t = await dictate(context);
                      if (t != null) insertAtCursor(c, t);
                    },
                  )
                : null,
          ),
        ),
        if (f.normal != null)
          TextButton.icon(
            style: TextButton.styleFrom(minimumSize: const Size(48, 40), textStyle: context.t.smallStrong),
            icon: const Icon(Icons.check, size: 18),
            label: const Text('Normal'),
            onPressed: () => c.text = f.normal!,
          ),
        if (q.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: ValueListenableBuilder(
              valueListenable: c,
              builder: (context, v, _) {
                final parts = v.text.split(', ').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
                return Wrap(spacing: 6, runSpacing: 0, children: [
                  for (final o in q)
                    FilterChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(o),
                      labelStyle: context.t.small.copyWith(color: parts.contains(o) ? context.dc.onPrimary : context.dc.ink),
                      selected: parts.contains(o),
                      onSelected: (on) {
                        on ? parts.add(o) : parts.remove(o);
                        c.text = parts.join(', ');
                      },
                    ),
                ]);
              },
            ),
          ),
      ]),
    );
  }
}

class _TriLegend extends StatelessWidget {
  const _TriLegend();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Text('Tap once for yes, twice for no. Anything you leave alone isn’t written down.', style: context.t.small),
      );
}

/// Three states, told apart by icon and strike-through as well as colour.
class TriChip extends StatelessWidget {
  const TriChip({super.key, required this.label, required this.state, required this.onTap, this.danger = false});
  final String label;
  final int state;
  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dc = context.dc;
    final on = danger ? dc.danger : dc.primary;
    final (bg, fg, border) = switch (state) {
      1 => (on, danger && context.isDark ? const Color(0xFF3A0905) : dc.onPrimary, on),
      -1 => (dc.sunken, dc.ink2, dc.sunken),
      _ => (dc.surface, dc.ink, dc.line),
    };
    return Semantics(
      button: true,
      label: '$label, ${switch (state) { 1 => 'yes', -1 => 'no', _ => 'not asked' }}',
      excludeSemantics: true,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (state != 0) ...[Icon(state == 1 ? Icons.add : Icons.remove, size: 16, color: fg), const SizedBox(width: 5)],
                Flexible(
                  child: Text(label,
                      style: context.t.smallStrong.copyWith(color: fg, decoration: state == -1 ? TextDecoration.lineThrough : null, decorationColor: fg)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
