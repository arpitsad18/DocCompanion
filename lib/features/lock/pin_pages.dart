import 'package:material_ui/material_ui.dart';

import '../../core/keys.dart';
import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/models.dart' show fmtTime;
import 'onboarding.dart' show isWeakPin;
import 'pin_pad.dart';

/// Checks the current PIN before anything that would let someone else in
/// later, or destroy the vault. An unlocked phone on a desk isn't proof.
Future<bool> confirmPin(BuildContext context, String why) async =>
    await push<bool>(context, _PinPage(title: why, step: (context, pin) async {
      final keys = context.session.keys;
      if (await keys.unlockWithPin(pin) == null) return 'Wrong PIN. Try again';
      if (context.mounted) Navigator.pop(context, true);
      return null;
    }), dialog: true) ??
    false;

/// Choose and repeat a new PIN.
Future<bool> setNewPin(BuildContext context, {String title = 'Choose a new 6-digit PIN'}) async {
  String? first;
  return await push<bool>(context, _PinPage(title: title, step: (context, pin) async {
        final s = context.session;
        if (first == null) {
          if (isWeakPin(pin)) return 'That PIN is easy to guess. Pick another';
          first = pin;
          return 'Enter it again';
        }
        if (pin != first) {
          first = null;
          return 'Those didn’t match. Start again';
        }
        await s.keys.changePin(s.key, pin);
        if (context.mounted) Navigator.pop(context, true);
        return null;
      }), dialog: true) ??
      false;
}

class _PinPage extends StatefulWidget {
  const _PinPage({required this.title, required this.step});
  final String title;

  /// Handles a complete PIN. Returns what to say next, or null when finished.
  final Future<String?> Function(BuildContext context, String pin) step;

  @override
  State<_PinPage> createState() => _PinPageState();
}

class _PinPageState extends State<_PinPage> {
  String _pin = '';
  String? _say;
  bool _busy = false;

  Future<void> _done(String v) async {
    setState(() => _busy = true);
    String? say;
    try {
      say = await widget.step(context, v);
    } on LockedOut catch (e) {
      say = 'Too many tries. Try again after ${fmtTime(e.until.add(const Duration(minutes: 1)))}';
    } catch (e) {
      say = 'That didn’t work. $e';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _pin = '';
        _say = say;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dc = context.dc;
    return Scaffold(
      backgroundColor: dc.hero,
      appBar: AppBar(backgroundColor: dc.hero, foregroundColor: dc.onHero, leading: const CloseButton()),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            Text(widget.title, style: context.t.title.copyWith(color: dc.onHero), textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Semantics(liveRegion: true, child: Text(_busy ? 'Checking…' : _say ?? '', style: context.t.body.copyWith(color: dc.onHero2), textAlign: TextAlign.center)),
            const SizedBox(height: 28),
            PinPad(
              value: _pin,
              enabled: !_busy,
              onChanged: (v) {
                setState(() => _pin = v);
                if (v.length == pinLength) _done(v);
              },
            ),
          ]),
        ),
      ),
    );
  }
}
