import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/db.dart';
import '../data/models.dart';
import 'session.dart';
import 'ui.dart';

enum FieldType { text, choice, moment, day, birthday, number, toggle, patient }

/// One field of a declarative record editor.
class F {
  const F.text(this.key, this.label,
      {this.hint, this.required = false, this.lines = 1, this.suggestions = const [], this.keyboard, this.caps = true})
      : type = FieldType.text, options = const {}, optional = true;
  const F.number(this.key, this.label, {this.hint, this.required = false})
      : type = FieldType.number, lines = 1, options = const {}, suggestions = const [], keyboard = null, caps = false, optional = true;
  const F.choice(this.key, this.label, this.options)
      : type = FieldType.choice, hint = null, required = false, lines = 1, suggestions = const [], keyboard = null, caps = false, optional = false;

  /// Date and time, stored as epoch ms.
  const F.moment(this.key, this.label, {this.optional = false})
      : type = FieldType.moment, hint = null, required = false, lines = 1, options = const {}, suggestions = const [], keyboard = null, caps = false;

  /// Date only, stored as epoch ms.
  const F.day(this.key, this.label, {this.optional = false})
      : type = FieldType.day, hint = null, required = false, lines = 1, options = const {}, suggestions = const [], keyboard = null, caps = false;

  /// Date of birth, stored as ISO text; or an approximate age in [hint]'s column.
  const F.birthday(this.key, this.label)
      : type = FieldType.birthday, hint = null, required = false, lines = 1, options = const {}, suggestions = const [], keyboard = null, caps = false, optional = true;
  const F.toggle(this.key, this.label, {this.hint})
      : type = FieldType.toggle, required = false, lines = 1, options = const {}, suggestions = const [], keyboard = null, caps = false, optional = false;
  const F.patient([this.key = 'patient_id'])
      : type = FieldType.patient, label = 'Patient', hint = null, required = false, lines = 1, options = const {}, suggestions = const [], keyboard = null, caps = false, optional = true;

  final String key, label;
  final FieldType type;
  final String? hint;
  final bool required, caps, optional;
  final int lines;
  final Map<Object?, String> options;
  final List<String> suggestions;
  final TextInputType? keyboard;
}

/// Opens the editor. Returns the saved id, or null if nothing was saved.
Future<String?> editRecord(
  BuildContext context, {
  required String table,
  required String title,
  required List<F> fields,
  Rec initial = const {},
  String? deleteNoun,
  String? Function(Rec values)? validate,
  Rec Function(Rec values)? beforeSave,
}) =>
    push<String>(
      context,
      RecordEditor(
        table: table,
        title: title,
        fields: fields,
        initial: initial,
        deleteNoun: deleteNoun,
        validate: validate,
        beforeSave: beforeSave,
      ),
      dialog: true,
    );

class RecordEditor extends StatefulWidget {
  const RecordEditor({
    super.key,
    required this.table,
    required this.title,
    required this.fields,
    required this.initial,
    this.deleteNoun,
    this.validate,
    this.beforeSave,
  });

  final String table, title;
  final List<F> fields;
  final Rec initial;
  final String? deleteNoun;
  final String? Function(Rec)? validate;
  final Rec Function(Rec)? beforeSave;

  @override
  State<RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<RecordEditor> {
  late final Rec _v = {...widget.initial};
  final _controllers = <String, TextEditingController>{};
  final _errors = <String, String>{};
  bool _dirty = false;

  bool get _isNew => widget.initial['id'] == null;

  TextEditingController _c(F f) => _controllers[f.key] ??= TextEditingController(
      text: f.type == FieldType.number && _v[f.key] != null ? fmtNum(_v[f.key] as num, 4) : (_v[f.key] as String?) ?? '');

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _set(String k, Object? v) => setState(() {
        _v[k] = v;
        _dirty = true;
      });

  void _save() {
    _errors.clear();
    for (final f in widget.fields) {
      if (f.type == FieldType.text) {
        final s = _c(f).text.trim();
        _v[f.key] = s;
        if (f.required && s.isEmpty) _errors[f.key] = 'Enter ${f.label.toLowerCase()}';
      } else if (f.type == FieldType.number) {
        final s = _c(f).text.trim().replaceAll(',', '.');
        final n = double.tryParse(s);
        if (s.isNotEmpty && n == null) _errors[f.key] = 'Enter a number';
        if (f.required && s.isEmpty) _errors[f.key] = 'Enter ${f.label.toLowerCase()}';
        _v[f.key] = n;
      }
    }
    if (_errors.isNotEmpty) return setState(() {});
    final problem = widget.validate?.call(_v);
    if (problem != null) return toast(context, problem);
    final id = context.db.put(widget.table, widget.beforeSave?.call({..._v}) ?? _v);
    HapticFeedback.lightImpact();
    _dirty = false;
    Navigator.pop(context, id);
  }

  Future<void> _delete() async {
    final ok = await confirm(context,
        title: 'Delete this ${widget.deleteNoun}?', body: 'This can’t be undone.', action: 'Delete');
    if (!ok || !mounted) return;
    context.db.delete(widget.table, widget.initial['id'] as String);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_dirty,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final nav = Navigator.of(context);
          if (await confirm(context, title: 'Discard changes?', body: 'What you entered here won’t be saved.', action: 'Discard')) {
            nav.pop();
          }
        },
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Close', onPressed: () => Navigator.maybePop(context)),
            title: Text(widget.title),
            actions: [
              if (!_isNew && widget.deleteNoun != null)
                IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _delete),
              Padding(
                padding: const EdgeInsets.only(right: 12, left: 4),
                child: FilledButton(
                  onPressed: _save,
                  style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
                  child: const Text('Save'),
                ),
              ),
            ],
          ),
          body: PageList(top: 10, children: [
            for (final f in widget.fields) Padding(padding: const EdgeInsets.only(bottom: 14), child: _field(f)),
          ]),
        ),
      );

  Widget _labelled(F f, Widget child) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(left: 2, bottom: 4), child: Text(f.label, style: context.t.small)),
        child,
      ]);

  Widget _field(F f) {
    switch (f.type) {
      case FieldType.text:
        final c = _c(f);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: c,
            minLines: f.lines,
            maxLines: f.lines == 1 ? 1 : 12,
            keyboardType: f.lines > 1 ? TextInputType.multiline : f.keyboard,
            textCapitalization: f.caps ? TextCapitalization.sentences : TextCapitalization.none,
            decoration: InputDecoration(
              labelText: f.label,
              hintText: f.hint,
              errorText: _errors[f.key],
              alignLabelWithHint: f.lines > 1,
            ),
            onChanged: (_) {
              if (!_dirty || f.suggestions.isNotEmpty) setState(() => _dirty = true);
            },
          ),
          if (f.suggestions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(spacing: 6, children: [
                for (final s in f.suggestions
                    .where((s) => s.toLowerCase() != c.text.toLowerCase() && s.toLowerCase().contains(c.text.trim().toLowerCase()))
                    .take(8))
                  ActionChip(
                    label: Text(s),
                    onPressed: () {
                      c.text = s;
                      setState(() => _dirty = true);
                    },
                  ),
              ]),
            ),
        ]);
      case FieldType.number:
        return TextField(
          controller: _c(f),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: context.t.mono(16),
          decoration: InputDecoration(labelText: f.label, hintText: f.hint, errorText: _errors[f.key]),
          onChanged: (_) => _dirty = true,
        );
      case FieldType.choice:
        return _labelled(f, Choice<Object?>(options: f.options, value: _v[f.key], onChanged: (v) => _set(f.key, v)));
      case FieldType.toggle:
        return Panel(
          padding: EdgeInsets.zero,
          child: SwitchListTile(
            title: Text(f.label, style: context.t.bodyStrong),
            subtitle: f.hint == null ? null : Text(f.hint!, style: context.t.small),
            value: _v[f.key] == true || _v[f.key] == 1,
            onChanged: (v) => _set(f.key, v ? 1 : 0),
          ),
        );
      case FieldType.patient:
        return _labelled(f, PatientField(patientId: _v[f.key] as String?, onChanged: (v) => _set(f.key, v)));
      case FieldType.birthday:
        final d = DateTime.tryParse(_v[f.key] as String? ?? '');
        return _PickerField(
          label: f.label,
          value: d == null ? null : '${fmtDate(d)}  (${ageLabel(d, DateTime.now())})',
          onClear: () => _set(f.key, null),
          onTap: () async {
            final r = await showDatePicker(
              context: context,
              initialDate: d ?? DateTime(DateTime.now().year - 45),
              firstDate: DateTime(1900),
              lastDate: DateTime.now(),
              initialDatePickerMode: d == null ? DatePickerMode.year : DatePickerMode.day,
              helpText: f.label,
            );
            if (r != null) _set(f.key, r.toIso8601String().substring(0, 10));
          },
        );
      case FieldType.moment || FieldType.day:
        final ms = (_v[f.key] as num?)?.toInt();
        final d = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
        return _PickerField(
          label: f.label,
          value: d == null ? null : (f.type == FieldType.day ? fmtDate(d) : '${fmtDate(d)}, ${fmtTime(d)}'),
          onClear: f.optional ? () => _set(f.key, null) : null,
          onTap: () async {
            final r = await pickMoment(context, d ?? DateTime.now(), time: f.type == FieldType.moment);
            if (r != null) _set(f.key, r.millisecondsSinceEpoch);
          },
        );
    }
  }
}

Future<DateTime?> pickMoment(BuildContext context, DateTime initial, {bool time = true}) async {
  final day = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2000),
    lastDate: DateTime(DateTime.now().year + 6),
  );
  if (day == null || !context.mounted) return null;
  if (!time) return day;
  final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
  return t == null ? null : DateTime(day.year, day.month, day.day, t.hour, t.minute);
}

class _PickerField extends StatelessWidget {
  const _PickerField({required this.label, required this.value, required this.onTap, this.onClear});
  final String label;
  final String? value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: InputDecorator(
          isEmpty: value == null,
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: value != null && onClear != null
                ? IconButton(icon: const Icon(Icons.close, size: 20), tooltip: 'Clear', onPressed: onClear)
                : const Icon(Icons.calendar_today_outlined, size: 20),
          ),
          child: value == null ? null : Text(value!, style: context.t.body),
        ),
      );
}
