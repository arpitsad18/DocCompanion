import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/share.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import 'image_tools.dart';
import 'sort_page.dart';
import 'vault_image.dart';
import 'viewer.dart';

enum MediaGrouping { date, category }

/// Grouped thumbnails with multi-select: compare two, or move, share and
/// delete many.
class MediaGrid extends StatefulWidget {
  const MediaGrid({super.key, required this.items, this.groupBy = MediaGrouping.date, this.header});
  final List<Media> items;
  final MediaGrouping groupBy;
  final Widget? header;

  @override
  State<MediaGrid> createState() => _MediaGridState();
}

class _MediaGridState extends State<MediaGrid> {
  final _sel = <String>{};

  List<Media> get _picked => widget.items.where((m) => _sel.contains(m.id)).toList();

  void _toggle(Media m) {
    HapticFeedback.selectionClick();
    setState(() => _sel.contains(m.id) ? _sel.remove(m.id) : _sel.add(m.id));
  }

  Future<void> _share() async {
    final s = context.session;
    if (!await confirm(context,
        title: 'Share ${_sel.length} pictures?',
        body: 'Location and device data were already removed, but names or faces in the picture will be visible. Use Redact in the viewer to cover them first.',
        action: 'Share',
        danger: false)) {
      return;
    }
    await shareFiles([
      for (final (i, m) in _picked.indexed)
        (bytes: await s.vault.readAll(m.id), name: '${m.category.short.toLowerCase()}_${i + 1}.jpg', mime: 'image/jpeg')
    ]);
  }

  Future<void> _delete() async {
    final s = context.session;
    final n = _sel.length;
    if (!await confirm(context,
        title: n == 1 ? 'Delete this picture?' : 'Delete $n pictures?', body: 'They aren’t in your gallery, so this can’t be undone.', action: 'Delete')) {
      return;
    }
    for (final id in _sel.toList()) {
      await deleteImage(s, id);
    }
    if (mounted) setState(_sel.clear);
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Media>>{};
    if (widget.groupBy == MediaGrouping.category) {
      for (final c in Category.values) {
        final l = widget.items.where((m) => m.category == c).toList();
        if (l.isNotEmpty) groups[c.label] = l;
      }
    } else {
      for (final m in widget.items) {
        final recent = DateTime.now().difference(m.taken).inDays < 7;
        (groups[recent ? fmtDay(m.taken) : DateFormat('MMMM y').format(m.taken)] ??= []).add(m);
      }
    }
    final flat = groups.values.expand((g) => g).toList();
    final db = context.db;
    return Column(children: [
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          final cols = (box.maxWidth / 128).floor().clamp(3, 8);
          return CustomScrollView(slivers: [
            if (widget.header != null) SliverToBoxAdapter(child: widget.header),
            for (final g in groups.entries) ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Row(children: [
                    Expanded(child: Text(g.key, style: context.t.heading)),
                    Text('${g.value.length}', style: context.t.mono(13, color: context.dc.ink2)),
                  ]),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 6, crossAxisSpacing: 6),
                  itemCount: g.value.length,
                  itemBuilder: (context, i) {
                    final m = g.value[i];
                    final on = _sel.contains(m.id);
                    return GestureDetector(
                      onTap: () => _sel.isEmpty
                          ? push(context, ViewerPage(ids: [for (final x in flat) x.id], index: flat.indexOf(m)))
                          : _toggle(m),
                      onLongPress: () => _toggle(m),
                      child: Stack(fit: StackFit.expand, children: [
                        VaultThumb(m),
                        if (_sel.isNotEmpty)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              color: on ? context.dc.primary.withValues(alpha: .35) : null,
                              border: on ? Border.all(color: context.dc.primary, width: 3) : null,
                            ),
                            child: Align(
                              alignment: Alignment.bottomRight,
                              child: Padding(
                                padding: const EdgeInsets.all(5),
                                child: Icon(on ? Icons.check_circle : Icons.circle_outlined, color: Colors.white, size: 23),
                              ),
                            ),
                          ),
                      ]),
                    );
                  },
                ),
              ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 30)),
          ]);
        }),
      ),
      if (_sel.isNotEmpty)
        Material(
          color: context.dc.surface,
          elevation: 6,
          child: SafeArea(
            top: false,
            child: Row(children: [
              IconButton(tooltip: 'Clear selection', icon: const Icon(Icons.close), onPressed: () => setState(_sel.clear)),
              Expanded(child: Text('${_sel.length} selected', style: context.t.bodyStrong)),
              if (_sel.length == 2)
                TextButton(
                  onPressed: () {
                    final p = _picked;
                    push(context, ComparePage(a: p[0], b: p[1]));
                  },
                  child: const Text('Compare'),
                ),
              IconButton(
                tooltip: 'Assign to a patient',
                icon: const Icon(Icons.person_add_alt),
                onPressed: () async {
                  final p = await pickPatient(context);
                  if (p == null) return;
                  db.transaction(() {
                    for (final id in _sel) {
                      db.put('media', {'id': id, 'patient_id': p.isEmpty ? null : p});
                    }
                  });
                  setState(_sel.clear);
                },
              ),
              IconButton(
                tooltip: 'Change type',
                icon: const Icon(Icons.label_outline),
                onPressed: () async {
                  final c = await pickCategory(context, null);
                  if (c == null) return;
                  db.transaction(() {
                    for (final id in _sel) {
                      db.put('media', {'id': id, 'category': c.name});
                    }
                  });
                  setState(_sel.clear);
                },
              ),
              IconButton(tooltip: 'Share', icon: const Icon(Icons.ios_share), onPressed: _share),
              IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: _delete),
            ]),
          ),
        ),
    ]);
  }
}
