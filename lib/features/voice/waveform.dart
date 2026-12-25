import 'package:material_ui/material_ui.dart';

import '../../core/ui.dart';

/// Live level meter: recent loudness, newest at the right.
class Waveform extends StatelessWidget {
  const Waveform({super.key, required this.levels, this.height = 88, this.color});
  final List<double> levels;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(painter: _Wave(List.of(levels), color ?? context.dc.danger, context.dc.line)),
        ),
      );
}

class _Wave extends CustomPainter {
  _Wave(this.levels, this.color, this.rest);
  final List<double> levels;
  final Color color, rest;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 5.0;
    final n = (size.width / step).floor();
    final p = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < n; i++) {
      final k = levels.length - n + i;
      final v = k >= 0 ? levels[k] : 0.0;
      final h = 1 + v * (size.height / 2 - 3);
      final x = i * step + 2.5;
      p.color = k >= 0 ? color : rest;
      canvas.drawLine(Offset(x, size.height / 2 - h), Offset(x, size.height / 2 + h), p);
    }
  }

  @override
  bool shouldRepaint(_Wave old) => true;
}
