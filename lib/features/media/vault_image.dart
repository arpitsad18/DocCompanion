import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../core/vault.dart';
import '../../data/models.dart';

/// Decrypts straight from the vault into Flutter's image cache (memory only,
/// emptied on lock).
class VaultImage extends ImageProvider<VaultImage> {
  const VaultImage(this.vault, this.id);
  final Vault vault;
  final String id;

  @override
  Future<VaultImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(VaultImage key, ImageDecoderCallback decode) => OneFrameImageStreamCompleter(() async {
        final buf = await ui.ImmutableBuffer.fromUint8List(await key.vault.readAll(key.id));
        final frame = await (await decode(buf)).getNextFrame();
        return ImageInfo(image: frame.image);
      }());

  @override
  bool operator ==(Object other) => other is VaultImage && other.id == id && other.vault.dir.path == vault.dir.path;
  @override
  int get hashCode => id.hashCode;
}

class VaultThumb extends StatelessWidget {
  const VaultThumb(this.m, {super.key, this.radius = 10, this.showCap = true});
  final Media m;
  final double radius;
  final bool showCap;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '${{m.category.label, m.label}.join(', ')}, ${fmtShortDate(m.taken)}',
        image: true,
        excludeSemantics: true,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(fit: StackFit.expand, children: [
            Image(
              image: VaultImage(context.session.vault, m.thumbId),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              frameBuilder: (_, child, frame, sync) => ColoredBox(color: context.dc.sunken, child: frame == null ? null : child),
              errorBuilder: (_, _, _) => ColoredBox(color: context.dc.sunken, child: Icon(Icons.broken_image_outlined, color: context.dc.ink2)),
            ),
            if (showCap)
              Positioned(
                left: 6,
                top: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(color: m.category.color, borderRadius: BorderRadius.circular(5)),
                  child: Text(m.category.short, style: context.t.micro.copyWith(color: Colors.white, fontSize: 11)),
                ),
              ),
            if (m.starred) const Positioned(right: 6, top: 6, child: Icon(Icons.star, size: 18, color: Color(0xFFFFD166))),
          ]),
        ),
      );
}
