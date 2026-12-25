import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/share.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../voice/dictation.dart';

Future<void> openNote(BuildContext context, {String? id, String? patientId, String? title, String? body, NoteKind kind = NoteKind.free}) =>
    push(context, NoteEditor(id: id, patientId: patientId, title: title, body: body, kind: kind));

/// Saves as you type. An empty note is never created.
class NoteEditor extends StatefulWidget {
  const NoteEditor({super.key, this.id, this.patientId, this.title, this.body, this.kind = NoteKind.free});
  final String? id, patientId, title, body;
  final NoteKind kind;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> with WidgetsBindingObserver {
  late final Db _db = context.db;
  late String? _id = widget.id;
  late final Note? _existing = _db.byId('notes', widget.id) == null ? null : Note(_db.byId('notes', widget.id)!);
  late final _title = TextEditingController(text: _existing?.title ?? widget.title);
  late final _body = TextEditingController(text: _existing?.body ?? widget.body ?? widget.kind.skeleton);
  late NoteKind _kind = _existing?.kind ?? widget.kind;
  late String? _patient = _existing?.patientId ?? widget.patientId;
  late bool _pinned = _existing?.pinned ?? false;
  Timer? _debounce;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _title.addListener(_later);
    _body.addListener(_later);
    if (widget.body != null) WidgetsBinding.instance.addPostFrameCallback((_) => _save());
  }

  void _later() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _save);
  }

  bool get _blank => _title.text.trim().isEmpty && (_body.text.trim().isEmpty || _body.text == _kind.skeleton);

  void _save() {
    _debounce?.cancel();
    if (_gone || (_id == null && _blank)) return;
    _id = _db.put('notes', {
      'id': ?_id,
      'title': _title.text.trim(),
      'body': _body.text,
      'kind': _kind.name,
      'patient_id': _patient,
      'pinned': _pinned,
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
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _setKind(NoteKind k) {
    final untouched = _body.text.trim().isEmpty || _body.text == _kind.skeleton;
    setState(() => _kind = k);
    if (untouched) _body.text = k.skeleton;
    _save();
  }

  Future<void> _dictate() async {
    final t = await dictate(context);
    if (t != null) insertAtCursor(_body, t);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(_kind.label),
          actions: [
            IconButton(
              tooltip: _pinned ? 'Unpin' : 'Pin',
              icon: Icon(_pinned ? Icons.push_pin : Icons.push_pin_outlined),
              onPressed: () {
                setState(() => _pinned = !_pinned);
                _save();
              },
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                final text = [if (_title.text.isNotEmpty) _title.text, _body.text].join('\n\n');
                switch (v) {
                  case 'copy':
                    await copyText(context, text);
                  case 'share':
                    await shareText(text);
                  case 'delete':
                    if (await confirm(context, title: 'Delete this note?', body: 'This can’t be undone.', action: 'Delete')) {
                      _gone = true;
                      if (_id != null) _db.delete('notes', _id!);
                      if (context.mounted) Navigator.pop(context);
                    }
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'copy', child: Text('Copy text')),
                PopupMenuItem(value: 'share', child: Text('Share text')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: PageList(bottom: 20, children: [
              Choice(options: {for (final k in NoteKind.values) k: k.label}, value: _kind, onChanged: _setKind, scroll: true),
              const SizedBox(height: 10),
              PatientField(
                patientId: _patient,
                onChanged: (v) {
                  setState(() => _patient = v);
                  _save();
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _title,
                style: context.t.title,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Title',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                ),
              ),
              TextField(
                controller: _body,
                style: context.t.body.copyWith(height: 1.55),
                minLines: 12,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Type, or tap Dictate',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                ),
              ),
            ]),
          ),
          Material(
            color: context.dc.surface,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(64, 44)),
                    icon: const Icon(Icons.mic_none),
                    label: const Text('Dictate'),
                    onPressed: _dictate,
                  ),
                  const Spacer(),
                  Text('Saved as you type', style: context.t.small),
                ]),
              ),
            ),
          ),
        ]),
      );
}

class NoteTile extends StatelessWidget {
  const NoteTile(this.n, {super.key, this.showPatient = true});
  final Note n;
  final bool showPatient;

  @override
  Widget build(BuildContext context) {
    final who = showPatient ? (context.db.byId('patients', n.patientId)?['name'] as String?) : null;
    final preview = n.body.replaceAll(RegExp(r'\s+'), ' ').trim();
    return RowItem(
      title: n.label,
      subtitle: '${[?who, fmtDay(n.updated)].join(' · ')}\n$preview',
      leading: const Icon(Icons.notes),
      trailing: n.pinned ? Icon(Icons.push_pin, size: 17, color: context.dc.primary) : Pill(n.kind.label),
      onTap: () => openNote(context, id: n.id),
    );
  }
}
