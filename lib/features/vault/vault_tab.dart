import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../history/history_page.dart';
import '../lock/onboarding.dart' show Tube;
import '../media/camera_page.dart';
import '../media/image_tools.dart';
import '../media/media_grid.dart';
import '../media/sort_page.dart';
import '../notes/note_editor.dart';
import '../patients/patient_page.dart' show HistoryTile;
import '../voice/record_page.dart';
import '../voice/recording_page.dart';

enum VaultSection { images, audio, notes }

class VaultTab extends StatefulWidget {
  const VaultTab({super.key, this.section});
  final ValueNotifier<VaultSection>? section;
  @override
  State<VaultTab> createState() => _VaultTabState();
}

class _VaultTabState extends State<VaultTab> {
  late final _section = widget.section ?? ValueNotifier(VaultSection.images);
  Category? _cat;
  bool _unassigned = false;

  @override
  void dispose() {
    if (widget.section == null) _section.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: _section,
        builder: (context, s, _) => Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('Vault', style: context.t.display),
                  Text.rich(TextSpan(children: [
                    WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: const EdgeInsets.only(right: 5), child: Icon(Icons.lock_outline, size: 16, color: context.dc.ink2))),
                    const TextSpan(text: 'Encrypted, not in your gallery'),
                  ], style: context.t.small)),
                ]),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<VaultSection>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: VaultSection.images, label: Text('Images')),
                    ButtonSegment(value: VaultSection.audio, label: Text('Audio')),
                    ButtonSegment(value: VaultSection.notes, label: Text('Notes')),
                  ],
                  selected: {s},
                  onSelectionChanged: (v) => _section.value = v.first,
                ),
              ),
            ]),
          ),
          Expanded(
            child: switch (s) {
              VaultSection.images => _images(context),
              VaultSection.audio => const _Audio(),
              VaultSection.notes => const _Notes(),
            },
          ),
        ]),
      );

  Widget _images(BuildContext context) => Live(
        db: context.db,
        tables: const {'media'},
        query: (db) => [for (final r in db.all('SELECT * FROM media ORDER BY taken DESC')) Media(r)],
        builder: (context, all) {
          if (all.isEmpty) {
            return PageList(children: [
              EmptyState(
                icon: Icons.photo_library_outlined,
                title: 'Your clinical images live here',
                body: 'X-rays, CT, MRI, bloods, slides, wounds and reports, each sorted into its own tube and kept out of your phone’s gallery.',
                action: 'Open camera',
                onAction: () => push(context, const CameraPage()),
              ),
              Center(child: TextButton(onPressed: () => importImages(context), child: const Text('Import from gallery'))),
            ]);
          }
          final loose = all.where((m) => m.patientId == null).length;
          final shown = all.where((m) => (_cat == null || m.category == _cat) && (!_unassigned || m.patientId == null)).toList();
          return MediaGrid(
            items: shown,
            header: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 14),
              SpecimenRack(media: all, selected: _cat, onSelect: (c) => setState(() => _cat = _cat == c ? null : c)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Row(children: [
                  if (loose > 0)
                    FilterChip(label: Text('No patient yet, $loose'), selected: _unassigned, onSelected: (v) => setState(() => _unassigned = v)),
                  const Spacer(),
                  TextButton.icon(icon: const Icon(Icons.add_photo_alternate_outlined, size: 20), label: const Text('Import'), onPressed: () => importImages(context)),
                ]),
              ),
              if (shown.isEmpty)
                const EmptyState(icon: Icons.filter_alt_off_outlined, title: 'Nothing matches', body: 'Tap the selected tube again to see everything.'),
            ]),
          );
        },
      );
}

/// Every image type as a tube, filled by how many it holds. Tap to filter.
class SpecimenRack extends StatelessWidget {
  const SpecimenRack({super.key, required this.media, required this.selected, required this.onSelect});
  final List<Media> media;
  final Category? selected;
  final ValueChanged<Category> onSelect;

  @override
  Widget build(BuildContext context) {
    final n = {for (final c in Category.values) c: 0};
    for (final m in media) {
      n[m.category] = n[m.category]! + 1;
    }
    final most = n.values.reduce(max);
    final order = [...Category.values.where((c) => n[c]! > 0), ...Category.values.where((c) => n[c] == 0)];
    return SizedBox(
      height: 98 + MediaQuery.textScalerOf(context).scale(36),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: order.length,
        itemBuilder: (context, i) {
          final c = order[i];
          final on = c == selected;
          return Semantics(
            button: true,
            selected: on,
            label: '${c.label}, ${n[c]}',
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: n[c] == 0
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onSelect(c);
                    },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 72,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(color: on ? context.dc.tint : null, borderRadius: BorderRadius.circular(14)),
                child: Opacity(
                  opacity: n[c] == 0 ? .42 : 1,
                  child: Column(children: [
                    Tube(color: c.color, fill: n[c] == 0 ? 0 : .12 + .8 * n[c]! / most, height: 68, selected: on),
                    const SizedBox(height: 6),
                    Text(c.short, style: context.t.micro, maxLines: 1),
                    Text('${n[c]}', style: context.t.mono(13, weight: on ? 700 : 500, color: context.dc.ink2)),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

Future<void> importImages(BuildContext context, {String? patientId}) async {
  final s = context.session;
  final picked = await ImagePicker().pickMultiImage(requestFullMetadata: false);
  if (picked.isEmpty || !context.mounted) return;
  toast(context, picked.length == 1 ? 'Encrypting 1 picture…' : 'Encrypting ${picked.length} pictures…');
  final shots = <Shot>[];
  var failed = 0;
  for (final f in picked) {
    try {
      final r = await addImage(s, await f.readAsBytes(), patientId: patientId);
      shots.add(r);
    } catch (_) {
      failed++;
    } finally {
      // The picker's private copy, not the gallery original.
      if (Platform.isAndroid || Platform.isIOS) await File(f.path).delete().then((_) {}, onError: (_) {});
    }
  }
  if (!context.mounted) return;
  if (failed > 0) toast(context, failed == 1 ? '1 picture couldn’t be read and was skipped.' : '$failed pictures couldn’t be read and were skipped.');
  if (shots.isNotEmpty) {
    await push(context, SortPage(shots: shots, patientId: patientId));
    if (context.mounted) toast(context, 'The originals are still in your gallery. Delete them there if they show patients.');
  }
}

class _Audio extends StatelessWidget {
  const _Audio();
  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'recordings', 'patients'},
        query: (db) => [for (final r in db.all("SELECT * FROM recordings WHERE state != 'recording' ORDER BY started DESC")) Recording(r)],
        builder: (context, l) => PageList(top: 14, children: [
          if (l.isEmpty)
            EmptyState(
              icon: Icons.mic_none,
              title: 'No recordings yet',
              body: 'Record a consultation, dictate a letter or leave yourself a memo. Audio is encrypted as it’s recorded and can be transcribed on this phone.',
              action: 'Start recording',
              onAction: () => push(context, const RecordPage()),
            )
          else
            for (final (label, items) in _byMonth(l, (r) => r.started)) ...[
              SectionTitle(label, top: 12),
              RowGroup(children: [for (final r in items) RecordingTile(r)]),
            ],
        ]),
      );
}

Iterable<(String, List<T>)> _byMonth<T>(List<T> l, DateTime Function(T) at) {
  final out = <String, List<T>>{};
  final now = DateTime.now();
  for (final x in l) {
    final d = at(x);
    final k = now.difference(d).inDays < 7 ? 'This week' : DateFormat('MMMM y').format(d);
    (out[k] ??= []).add(x);
  }
  return out.entries.map((e) => (e.key, e.value));
}

class _Notes extends StatefulWidget {
  const _Notes();
  @override
  State<_Notes> createState() => _NotesState();
}

class _NotesState extends State<_Notes> {
  String _q = '';

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'notes', 'histories', 'patients'},
        query: (Db db) => (
          notes: [for (final r in db.all('SELECT * FROM notes ORDER BY pinned DESC, updated DESC')) Note(r)],
          histories: [for (final r in db.all('SELECT * FROM histories ORDER BY updated DESC')) HistoryRow(r)],
        ),
        builder: (context, v) {
          final q = _q.toLowerCase();
          final notes = v.notes.where((n) => q.isEmpty || '${n.title} ${n.body}'.toLowerCase().contains(q)).toList();
          final hist = v.histories.where((h) => q.isEmpty || '${h.title}'.toLowerCase().contains(q)).toList();
          return PageList(top: 14, children: [
            Row(children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(hintText: 'Search notes', prefixIcon: Icon(Icons.search)),
                  onChanged: (x) => setState(() => _q = x),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(tooltip: 'New note', icon: const Icon(Icons.edit_note), onPressed: () => openNote(context)),
            ]),
            if (v.notes.isEmpty && v.histories.isEmpty)
              EmptyState(
                icon: Icons.sticky_note_2_outlined,
                title: 'No notes yet',
                body: 'Free notes, SOAP, progress, discharge and meeting templates, typed or dictated.',
                action: 'Take a history',
                onAction: () => startHistory(context),
              ),
            if (hist.isNotEmpty) ...[const SectionTitle('Histories', top: 18), RowGroup(children: [for (final h in hist) HistoryTile(h)])],
            if (notes.isNotEmpty) ...[const SectionTitle('Notes', top: 18), RowGroup(children: [for (final n in notes) NoteTile(n)])],
          ]);
        },
      );
}
