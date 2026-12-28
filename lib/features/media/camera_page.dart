import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import 'image_tools.dart';
import 'sort_page.dart';
import 'vault_image.dart';

/// The app's own camera. Using it, rather than the phone's camera app, is what
/// keeps patient photos out of the gallery and out of cloud photo backup.
class CameraPage extends StatefulWidget {
  const CameraPage({super.key, this.patientId, this.category, this.single = false});
  final String? patientId;
  final Category? category;

  /// Take one photo and hand back its id, for scanning.
  final bool single;

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> with WidgetsBindingObserver {
  CameraController? _c;
  List<CameraDescription> _cams = [];
  int _cam = 0;
  String? _problem;
  FlashMode _flash = FlashMode.off;
  late Category? _category = widget.category;
  late final String? _patient = widget.patientId;
  final _shots = <Shot>[];
  int _saving = 0;
  bool _shutter = false;
  double _zoom = 1, _zoomBase = 1, _zoomMax = 1;
  Offset? _focus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  Future<void> _open() async {
    try {
      if (_cams.isEmpty) _cams = await availableCameras();
      if (_cams.isEmpty) throw CameraException('none', 'This device has no camera');
      final c = CameraController(_cams[_cam], ResolutionPreset.max, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
      await c.initialize();
      if (!mounted) return await c.dispose();
      _zoomMax = min(await c.getMaxZoomLevel(), 8);
      _zoom = 1;
      try {
        await c.setFlashMode(_flash);
      } on CameraException {
        // Front cameras often have no flash.
      }
      if (!mounted) return await c.dispose();
      setState(() {
        _c = c;
        _problem = null;
      });
    } on CameraException catch (e) {
      if (mounted) {
        setState(() => _problem = e.code.contains('Denied') || e.code.contains('Restricted')
            ? 'Camera access is off. Turn it on for DocCompanion in your phone’s settings.'
            : e.description ?? 'The camera isn’t available right now.');
      }
    } catch (e) {
      if (mounted) setState(() => _problem = 'The camera isn’t available right now.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _c;
    if (state == AppLifecycleState.inactive && c != null && c.value.isInitialized) {
      setState(() => _c = null);
      c.dispose();
    } else if (state == AppLifecycleState.resumed && _c == null) {
      _open();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c?.dispose();
    super.dispose();
  }

  Future<void> _shoot() async {
    final c = _c;
    if (c == null || c.value.isTakingPicture) return;
    HapticFeedback.mediumImpact();
    final s = context.session;
    setState(() => _shutter = true);
    Timer(const Duration(milliseconds: 90), () {
      if (mounted) setState(() => _shutter = false);
    });
    try {
      final x = await c.takePicture();
      final bytes = await x.readAsBytes();
      // The plugin writes to this app's private cache; remove that copy at once.
      await File(x.path).delete();
      await _add(s, bytes);
    } catch (e) {
      if (mounted) toast(context, 'That photo didn’t save. $e');
    }
  }

  Future<void> _add(Session s, Uint8List bytes, {DateTime? taken}) async {
    if (mounted) setState(() => _saving++);
    try {
      final r = await addImage(s, bytes, category: _category, patientId: _patient, taken: taken);
      _shots.add((id: r.id, suggestions: _category == null ? r.suggestions : [_category!, ...r.suggestions.where((x) => x != _category)]));
    } finally {
      _saving--;
      if (mounted) setState(() {});
      if (mounted && widget.single && _shots.isNotEmpty) Navigator.pop(context, _shots.last.id);
    }
  }

  Future<void> _import() async {
    final s = context.session;
    final files = widget.single
        ? [?await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false)]
        : await ImagePicker().pickMultiImage(requestFullMetadata: false);
    if (files.isEmpty) return;
    var failed = 0;
    for (final f in files) {
      try {
        await _add(s, await f.readAsBytes());
        if (Platform.isAndroid || Platform.isIOS) await File(f.path).delete(); // picker's private copy
      } catch (_) {
        failed++;
      }
    }
    if (!mounted || widget.single && failed == 0) return;
    if (failed > 0) toast(context, '$failed of ${files.length} couldn’t be read');
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Originals are still in your gallery'),
        content: const Text('Encrypted copies are now in the vault. Delete the originals from your gallery, and from its “recently deleted” album, to keep them private.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Got it'))],
      ),
    );
    if (mounted) _done();
  }

  void _done() {
    if (_shots.isEmpty) return Navigator.pop(context);
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => SortPage(shots: _shots, patientId: _patient)));
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    const white = Colors.white;
    return PopScope(
      canPop: _shots.isEmpty,
      onPopInvokedWithResult: (did, _) {
        if (!did) _done();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(children: [
                IconButton(tooltip: 'Close', icon: const Icon(Icons.close, color: white), onPressed: _done),
                Expanded(
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.lock_outline, size: 15, color: Colors.white70),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        (context.db.byId('patients', _patient)?['name'] as String?) ?? 'Goes to the vault, not the gallery',
                        overflow: TextOverflow.ellipsis,
                        style: context.t.small.copyWith(color: Colors.white70),
                      ),
                    ),
                  ]),
                ),
                IconButton(
                  tooltip: _flash == FlashMode.off ? 'Turn light on' : 'Turn light off',
                  icon: Icon(_flash == FlashMode.off ? Icons.flash_off : Icons.flashlight_on, color: white),
                  onPressed: c == null
                      ? null
                      : () async {
                          final f = _flash == FlashMode.off ? FlashMode.torch : FlashMode.off;
                          try {
                            await c.setFlashMode(f);
                            setState(() => _flash = f);
                          } on CameraException {
                            if (context.mounted) toast(context, 'This camera has no light');
                          }
                        },
                ),
              ]),
            ),
            Expanded(
              child: _problem != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(_problem!, textAlign: TextAlign.center, style: context.t.body.copyWith(color: white)),
                          const SizedBox(height: 14),
                          OutlinedButton(onPressed: _open, child: const Text('Try again')),
                        ]),
                      ),
                    )
                  : c == null
                      ? const SizedBox()
                      : _preview(c),
            ),
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  for (final k in <Category?>[null, ...Category.values])
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: white,
                          backgroundColor: k == _category ? (k?.color ?? Colors.white24) : null,
                          minimumSize: const Size(48, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 13),
                          textStyle: context.t.smallStrong,
                        ),
                        onPressed: () => setState(() => _category = k),
                        child: Text(k?.short ?? 'Suggest type'),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 8, 26, 18),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                SizedBox(
                  width: 58,
                  child: IconButton(
                    tooltip: 'Import from gallery',
                    icon: const Icon(Icons.photo_library_outlined, color: white, size: 28),
                    onPressed: _import,
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Take photo',
                  child: GestureDetector(
                    onTap: _shoot,
                    child: Container(
                      width: 76,
                      height: 76,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: white, width: 3.5)),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 90),
                        margin: EdgeInsets.all(_shutter ? 5 : 0),
                        decoration: BoxDecoration(shape: BoxShape.circle, color: c == null ? Colors.white38 : white),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 58, height: 58, child: _stack()),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _stack() {
    if (_shots.isEmpty) {
      if (_saving > 0) return const Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)));
      return IconButton(
        tooltip: 'Switch camera',
        icon: const Icon(Icons.cameraswitch_outlined, color: Colors.white, size: 28),
        onPressed: _cams.length < 2
            ? null
            : () async {
                final old = _c;
                setState(() {
                  _c = null;
                  _cam = (_cam + 1) % _cams.length;
                });
                await old?.dispose();
                await _open();
              },
      );
    }
    final m = context.db.byId('media', _shots.last.id);
    return Semantics(
      button: true,
      label: _shots.length == 1 ? 'Sort 1 photo' : 'Sort ${_shots.length} photos',
      child: GestureDetector(
        onTap: _done,
        child: Stack(clipBehavior: Clip.none, children: [
          if (m != null) Positioned.fill(child: VaultThumb(Media(m), showCap: false)),
          Positioned(
            right: -6,
            top: -6,
            child: CircleAvatar(
              radius: 12,
              backgroundColor: const Color(0xFF86D3C1),
              child: Text('${_shots.length}', style: context.t.mono(12, weight: 700, color: Colors.black)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _preview(CameraController c) => LayoutBuilder(
        builder: (context, box) => GestureDetector(
          onScaleStart: (_) => _zoomBase = _zoom,
          onScaleUpdate: (d) {
            final z = (_zoomBase * d.scale).clamp(1.0, _zoomMax);
            if ((z - _zoom).abs() < .02) return;
            setState(() => _zoom = z);
            c.setZoomLevel(z).ignore();
          },
          onTapUp: (d) {
            final o = Offset(d.localPosition.dx / box.maxWidth, d.localPosition.dy / box.maxHeight);
            c.setFocusPoint(o).ignore();
            c.setExposurePoint(o).ignore();
            setState(() => _focus = d.localPosition);
            Timer(const Duration(milliseconds: 900), () {
              if (mounted) setState(() => _focus = null);
            });
          },
          child: Stack(fit: StackFit.expand, children: [
            Center(child: CameraPreview(c)),
            if (_shutter) const ColoredBox(color: Colors.black54),
            if (_focus != null)
              Positioned(
                left: _focus!.dx - 32,
                top: _focus!.dy - 32,
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 1.4), borderRadius: BorderRadius.circular(8)),
                ),
              ),
            if (_zoom > 1.04)
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text('${_zoom.toStringAsFixed(1)}×', style: context.t.mono(15, color: Colors.white)),
                ),
              ),
          ]),
        ),
      );
}
