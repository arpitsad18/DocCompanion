import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import 'image_tools.dart';
import 'vault_image.dart';

typedef Shot = ({String id, List<Category> suggestions});

/// Everything just captured, on one page: confirm the type, assign a patient
/// once for the lot, done.
class SortPage extends StatefulWidget {
  const SortPage({super.key, required this.shots, this.patientId});
  final List<Shot> shots;
  final String? patientId;

  @override
  State<SortPage> createState() => _SortPageState();
}

class _SortPageState extends State<SortPage> {
  late final List<Shot> _shots = [...widget.shots];
  late String? _patient = widget.patientId;

  void _assign(String? v) {
    final db = context.db;
    db.transaction(() {
      for (final s in _shots) {
        db.put('media', {'id': s.id, 'patient_id': v});
      }
    });
    setState(() => _patient = v);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          titleSpacing: 16,
          title: Text(_shots.length == 1 ? 'Sort 1 photo' : 'Sort ${_shots.length} photos'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ),
          ],
        ),
        body: Live(
          db: context.db,
          tables: const {'media'},
          query: (db) => [
            for (final s in _shots)
              if (db.byId('media', s.id) case final r?) (Media(r), s.suggestions)
          ],
          builder: (context, items) => PageList(top: 8, children: [
            PatientField(patientId: _patient, onChanged: _assign),
            const SizedBox(height: 16),
            for (final (m, sugg) in items) _SortCard(m, sugg, onDelete: () async {
              if (await confirm(context, title: 'Delete this photo?', body: 'It was never in your gallery, so this can’t be undone.', action: 'Delete')) {
                if (!context.mounted) return;
                final s = context.session;
                setState(() => _shots.removeWhere((x) => x.id == m.id));
                await deleteImage(s, m.id);
                if (_shots.isEmpty && context.mounted) Navigator.pop(context);
              }
            }),
          ]),
        ),
      );
}

class _SortCard extends StatelessWidget {
  const _SortCard(this.m, this.suggestions, {required this.onDelete});
  final Media m;
  final List<Category> suggestions;
  final VoidCallback onDelete;

  void _set(BuildContext context, Category c) {
    HapticFeedback.selectionClick();
    context.db.put('media', {'id': m.id, 'category': c.name});
  }

  @override
  Widget build(BuildContext context) {
    final shown = {...suggestions.take(3), m.category};
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 104, height: 128, child: VaultThumb(m, showCap: false)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(m.category.label, style: context.t.bodyStrong)),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Delete photo',
                  icon: Icon(Icons.delete_outline, color: context.dc.ink2, size: 22),
                  onPressed: onDelete,
                ),
              ]),
              Wrap(spacing: 7, runSpacing: 0, children: [
                for (final c in shown) CategoryChip(c, selected: c == m.category, onTap: () => _set(context, c)),
                ActionChip(
                  label: const Text('Other'),
                  onPressed: () async {
                    final c = await pickCategory(context, m.category);
                    if (c != null && context.mounted) _set(context, c);
                  },
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class CategoryChip extends StatelessWidget {
  const CategoryChip(this.c, {super.key, required this.selected, required this.onTap});
  final Category c;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ChoiceChip(
        avatar: Container(
          width: 9,
          height: 16,
          decoration: BoxDecoration(color: selected ? Colors.white : c.color, borderRadius: BorderRadius.circular(2.5)),
        ),
        label: Text(c.short),
        labelStyle: context.t.smallStrong.copyWith(color: selected ? Colors.white : context.dc.ink),
        selectedColor: c.color,
        selected: selected,
        onSelected: (_) => onTap(),
      );
}

Future<Category?> pickCategory(BuildContext context, Category? current) => showDcSheet<Category>(
      context,
      title: 'What is this?',
      children: [
        for (final c in Category.values)
          RowItem(
            title: c.label,
            leading: CapMark(c.color),
            trailing: c == current ? Icon(Icons.check, color: context.dc.primary) : null,
            onTap: () => Navigator.pop(context, c),
          ),
      ],
    );
