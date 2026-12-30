import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/forms.dart';
import '../../core/session.dart';
import '../../core/share.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../scan/scan_page.dart';
import 'image_tools.dart';
import 'vault_image.dart';

Future<void> editMedia(BuildContext context, Media m) => editRecord(
      context,
      table: 'media',
      title: 'Photo details',
      initial: m.r,
      fields: [
        F.choice('category', 'Type', {for (final c in Category.values) c.name: c.short}),
        const F.patient(),
        const F.text('title', 'Title', hint: 'Chest X-ray, day 2'),
        const F.text('site', 'Body site or specimen'),
        const F.moment('taken', 'Taken'),
        const F.text('note', 'Findings and notes', lines: 4),
        const F.toggle('consent', 'Patient agreed to this photo', hint: 'Record consent before clinical photography'),
      ],
    );

/// Full-screen viewer over a set of pictures, with film windowing.
class ViewerPage extends StatefulWidget {
  const ViewerPage({super.key, required this.ids, required this.index});
  final List<String> ids;
  final int index;

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  late final _pages = PageController(initialPage: widget.index);
  late int _i = widget.index;
  bool _chrome = true, _window = false, _zoomed = false;
  double _contrast = 1, _bright = 0;
  bool _invert = false;

  void _resetWindow() => setState(() {
        _contrast = 1;
        _bright = 0;
        _invert = false;
      });

  List<double> get _matrix {
    final k = _invert ? -_contrast : _contrast;
    final o = 127.5 * (1 - k) + _bright * 255;
    return [k, 0, 0, 0, o, 0, k, 0, 0, o, 0, 0, k, 0, o, 0, 0, 0, 1, 0];
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _share(Media m) async {
    final s = context.session;
    final choice = await showDcSheet<String>(context, title: 'Share this picture', children: [
      Text('Location and device data were already removed. Anything written or visible in the picture is still there.', style: context.t.small),
      const SizedBox(height: 10),
      RowItem(
        title: 'Cover identifiers first',
        subtitle: 'Black out names, faces or record numbers on a copy',
        leading: const Icon(Icons.format_paint_outlined),
        onTap: () => Navigator.pop(context, 'redact'),
      ),
      RowItem(
        title: 'Share as it is',
        leading: const Icon(Icons.ios_share),
        onTap: () => Navigator.pop(context, 'share'),
      ),
    ]);
    if (!mounted || choice == null) return;
    if (choice == 'redact') return push(context, RedactPage(media: m));
    await shareBytes(await s.vault.readAll(m.id), '${m.category.short.toLowerCase()}.jpg', 'image/jpeg');
  }

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'media', 'patients'},
        query: (db) => db.byId('media', widget.ids[_i]),
        builder: (context, row) {
          if (row == null) return const Scaffold(backgroundColor: Colors.black);
          final m = Media(row);
          final who = context.db.byId('patients', m.patientId)?['name'] as String?;
          const w = Colors.white;
          return Scaffold(
            backgroundColor: Colors.black,
            body: Stack(children: [
              Positioned.fill(
                child: GestureDetector(
                  onTap: () => setState(() => _chrome = !_chrome),
                  child: ColorFiltered(
                    colorFilter: ColorFilter.matrix(_matrix),
                    child: PageView.builder(
                      controller: _pages,
                      physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
                      onPageChanged: (i) => setState(() {
                        _i = i;
                        _zoomed = false;
                      }),
                      itemCount: widget.ids.length,
                      itemBuilder: (_, i) => _Zoomable(id: widget.ids[i], onZoom: (z) {
                        if (z != _zoomed) setState(() => _zoomed = z);
                      }),
                    ),
                  ),
                ),
              ),
              if (_chrome) ...[
                Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    color: Colors.black.withValues(alpha: .62),
                    child: SafeArea(
                      bottom: false,
                      child: Row(children: [
                        const BackButton(color: w),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                            Text(m.label, style: context.t.bodyStrong.copyWith(color: w), overflow: TextOverflow.ellipsis),
                            Text([?who, m.category.label, fmtDayTime(m.taken)].join(' · '),
                                style: context.t.micro.copyWith(color: Colors.white70), overflow: TextOverflow.ellipsis),
                          ]),
                        ),
                        IconButton(
                          tooltip: m.starred ? 'Remove star' : 'Star',
                          icon: Icon(m.starred ? Icons.star : Icons.star_border, color: m.starred ? const Color(0xFFFFD166) : w),
                          onPressed: () => context.db.put('media', {'id': m.id, 'starred': !m.starred}),
                        ),
                      ]),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    color: Colors.black.withValues(alpha: .62),
                    child: SafeArea(
                      top: false,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        if (m.note != null && !_window)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(m.note!, style: context.t.body.copyWith(color: w), maxLines: 5, overflow: TextOverflow.ellipsis),
                            ),
                          ),
                        if (_window) _windowPanel(context),
                        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                          for (final (icon, label, act) in [
                            if (m.category == Category.bloods || m.category == Category.document)
                              (Icons.document_scanner_outlined, 'Read', () => push(context, ScanPage(mediaId: m.id, kind: m.category == Category.bloods ? SheetKind.lab : SheetKind.history, patientId: m.patientId)))
                            else
                              (Icons.tonality, 'Window', () => setState(() => _window = !_window)),
                            (Icons.edit_outlined, 'Details', () => editMedia(context, m)),
                            (Icons.format_paint_outlined, 'Redact', () => push(context, RedactPage(media: m))),
                            (Icons.ios_share, 'Share', () => _share(m)),
                            (Icons.delete_outline, 'Delete', () async {
                              final s = context.session;
                              if (await confirm(context,
                                  title: 'Delete this picture?', body: 'It isn’t in your gallery, so this can’t be undone.', action: 'Delete')) {
                                if (context.mounted) Navigator.pop(context);
                                await deleteImage(s, m.id);
                              }
                            }),
                          ])
                            Expanded(
                              child: InkWell(
                                onTap: act,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 11),
                                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                                    Icon(icon, color: w, size: 23),
                                    const SizedBox(height: 4),
                                    FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: context.t.micro.copyWith(color: w))),
                                  ]),
                                ),
                              ),
                            ),
                        ]),
                      ]),
                    ),
                  ),
                ),
              ],
            ]),
          );
        },
      );

  Widget _windowPanel(BuildContext context) {
    final label = context.t.micro.copyWith(color: Colors.white70);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 12, 0),
      child: Column(children: [
        for (final (name, v, lo, hi, set) in [
          ('Contrast', _contrast, .4, 3.0, (double x) => _contrast = x),
          ('Brightness', _bright, -.6, .6, (double x) => _bright = x),
        ])
          Row(children: [
            SizedBox(width: 74, child: Text(name, style: label)),
            Expanded(
              child: Slider(
                value: v,
                min: lo,
                max: hi,
                activeColor: Colors.white,
                inactiveColor: Colors.white24,
                onChanged: (x) => setState(() => set(x)),
              ),
            ),
          ]),
        Row(children: [
          Text('Invert', style: label),
          Switch(value: _invert, onChanged: (v) => setState(() => _invert = v)),
          const Spacer(),
          TextButton(style: TextButton.styleFrom(foregroundColor: Colors.white), onPressed: _resetWindow, child: const Text('Reset')),
        ]),
      ]),
    );
  }
}

class _Zoomable extends StatefulWidget {
  const _Zoomable({required this.id, required this.onZoom});
  final String id;
  final ValueChanged<bool> onZoom;

  @override
  State<_Zoomable> createState() => _ZoomableState();
}

class _ZoomableState extends State<_Zoomable> {
  final _t = TransformationController();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onDoubleTapDown: (d) {
          final zoomed = _t.value.getMaxScaleOnAxis() > 1.01;
          _t.value = zoomed
              ? Matrix4.identity()
              : (Matrix4.identity()
                ..translateByDouble(-d.localPosition.dx * 1.6, -d.localPosition.dy * 1.6, 0, 1)
                ..scaleByDouble(2.6, 2.6, 1, 1));
          widget.onZoom(!zoomed);
        },
        onDoubleTap: () {},
        child: InteractiveViewer(
          transformationController: _t,
          maxScale: 10,
          onInteractionEnd: (_) => widget.onZoom(_t.value.getMaxScaleOnAxis() > 1.01),
          child: Image(
            image: VaultImage(context.session.vault, widget.id),
            fit: BoxFit.contain,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, _, _) =>
                Center(child: Text('This picture can’t be opened', style: context.t.body.copyWith(color: Colors.white))),
          ),
        ),
      );
}

/// Two pictures side by side, zooming together: yesterday's film and today's.
class ComparePage extends StatefulWidget {
  const ComparePage({super.key, required this.a, required this.b});
  final Media a, b;

  @override
  State<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<ComparePage> {
  final _t = TransformationController();
  bool _linked = true;
  final _t2 = TransformationController();

  @override
  void dispose() {
    _t.dispose();
    _t2.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = [widget.a, widget.b]..sort((a, b) => a.taken.compareTo(b.taken));
    final gap = items[1].taken.difference(items[0].taken);
    Widget pane(Media m, TransformationController t) => Expanded(
          child: Column(children: [
            Expanded(
              child: ClipRect(
                child: InteractiveViewer(
                  transformationController: t,
                  maxScale: 10,
                  child: Image(
                    image: VaultImage(context.session.vault, m.id),
                    fit: BoxFit.contain,
                    width: double.infinity,
                    height: double.infinity,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('${m.label} · ${fmtDayTime(m.taken)}', style: context.t.micro.copyWith(color: Colors.white70)),
            ),
          ]),
        );
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          gap.inHours < 48 ? '${gap.inHours} h apart' : '${gap.inDays} days apart',
          style: context.t.heading.copyWith(color: Colors.white),
        ),
        actions: [
          IconButton(
            tooltip: _linked ? 'Zoom separately' : 'Zoom together',
            icon: Icon(_linked ? Icons.link : Icons.link_off, color: Colors.white),
            onPressed: () => setState(() => _linked = !_linked),
          ),
        ],
      ),
      body: SafeArea(
        child: Flex(
          direction: MediaQuery.orientationOf(context) == Orientation.portrait ? Axis.vertical : Axis.horizontal,
          children: [pane(items[0], _t), const SizedBox.square(dimension: 2), pane(items[1], _linked ? _t : _t2)],
        ),
      ),
    );
  }
}

/// Paints solid boxes over identifiers and saves a flattened copy, so what's
/// underneath is gone from the shared file rather than hidden.
class RedactPage extends StatefulWidget {
  const RedactPage({super.key, required this.media});
  final Media media;

  @override
  State<RedactPage> createState() => _RedactPageState();
}

class _RedactPageState extends State<RedactPage> {
  ui.Image? _im;
  final _boxes = <Rect>[];
  Offset? _start;
  Rect? _live;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_im == null) _load(context.session);
  }

  Future<void> _load(Session s) async {
    final im = await decodeBounded(await s.vault.readAll(widget.media.id), maxSide: 4096);
    if (mounted) setState(() => _im = im);
  }

  @override
  void dispose() {
    _im?.dispose();
    super.dispose();
  }

  Future<void> _save({required bool share}) async {
    setState(() => _busy = true);
    final s = context.session;
    try {
      final flat = await flattenRedaction(_im!, _boxes);
      final m = widget.media;
      final r = await addImage(s, flat,
          category: m.category, patientId: m.patientId, taken: m.taken, title: '${m.label} (redacted)', consent: m.consent);
      if (share) await shareBytes(await s.vault.readAll(r.id), '${m.category.short.toLowerCase()}.jpg', 'image/jpeg');
      if (mounted) {
        toast(context, 'Redacted copy saved');
        Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('Drag over identifiers', style: context.t.heading.copyWith(color: Colors.white)),
          actions: [
            IconButton(
              tooltip: 'Undo',
              icon: const Icon(Icons.undo),
              onPressed: _boxes.isEmpty ? null : () => setState(_boxes.removeLast),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: _im == null
                  ? const SizedBox()
                  : Center(
                      child: AspectRatio(
                        aspectRatio: _im!.width / _im!.height,
                        child: LayoutBuilder(builder: (context, box) {
                          final k = _im!.width / box.maxWidth;
                          return GestureDetector(
                            onPanStart: (d) => _start = d.localPosition * k,
                            onPanUpdate: (d) => setState(() => _live = Rect.fromPoints(_start!, d.localPosition * k)),
                            onPanEnd: (_) => setState(() {
                              if (_live != null && _live!.shortestSide > 6) _boxes.add(_live!);
                              _live = null;
                            }),
                            child: CustomPaint(painter: _RedactPainter(_im!, [..._boxes, ?_live])),
                          );
                        }),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Expanded(
                  child: OutlinedButton(onPressed: _busy || _boxes.isEmpty ? null : () => _save(share: false), child: const Text('Save copy')),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black, disabledBackgroundColor: Colors.white24),
                    onPressed: _busy || _boxes.isEmpty ? null : () => _save(share: true),
                    child: Text(_busy ? 'Saving…' : 'Save and share'),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      );
}

class _RedactPainter extends CustomPainter {
  _RedactPainter(this.im, this.boxes);
  final ui.Image im;
  final List<Rect> boxes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / im.width);
    canvas.drawImage(im, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    for (final b in boxes) {
      canvas.drawRect(b, Paint()..color = Colors.black);
      canvas.drawRect(
          b,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = im.width / size.width
            ..color = Colors.white54);
    }
  }

  @override
  bool shouldRepaint(_RedactPainter old) => true;
}

Future<Uint8List> flattenRedaction(ui.Image im, List<Rect> boxes) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawImage(im, Offset.zero, Paint());
  for (final b in boxes) {
    c.drawRect(b, Paint()..color = const Color(0xFF000000));
  }
  final pic = rec.endRecording();
  final flat = await pic.toImage(im.width, im.height);
  pic.dispose();
  final out = await encodeJpeg(flat, quality: 92);
  flat.dispose();
  return out;
}
