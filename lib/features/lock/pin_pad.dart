import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/ui.dart';

const pinLength = 6;

/// Dots plus a keypad with large targets: usable one-handed, with gloves.
class PinPad extends StatelessWidget {
  const PinPad({super.key, required this.value, required this.onChanged, this.enabled = true, this.corner});
  final String value;
  final ValueChanged<String> onChanged;
  final bool enabled;

  /// Bottom-left key, e.g. fingerprint.
  final Widget? corner;

  void _tap(String d) {
    if (!enabled || value.length >= pinLength) return;
    HapticFeedback.lightImpact();
    onChanged(value + d);
  }

  @override
  Widget build(BuildContext context) {
    final dc = context.dc;
    Widget key(String d) => Semantics(
          button: true,
          label: d,
          excludeSemantics: true,
          child: InkResponse(
            radius: 44,
            onTap: enabled ? () => _tap(d) : null,
            child: SizedBox(
              width: 84,
              height: 68,
              child: Center(child: Text(d, style: context.t.mono(28, color: enabled ? dc.onHero : dc.onHero2))),
            ),
          ),
        );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        label: '${value.length} of $pinLength digits entered',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < pinLength; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              margin: const EdgeInsets.symmetric(horizontal: 8),
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < value.length ? dc.onHero : Colors.transparent,
                border: Border.all(color: i < value.length ? dc.onHero : dc.onHero2, width: 1.6),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 28),
      for (final row in const ['123', '456', '789'])
        Row(mainAxisSize: MainAxisSize.min, children: [for (final d in row.split('')) key(d)]),
      Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 84, height: 68, child: corner),
        key('0'),
        SizedBox(
          width: 84,
          height: 68,
          child: IconButton(
            tooltip: 'Delete digit',
            icon: Icon(Icons.backspace_outlined, color: dc.onHero),
            onPressed: value.isEmpty || !enabled ? null : () => onChanged(value.substring(0, value.length - 1)),
          ),
        ),
      ]),
    ]);
  }
}
