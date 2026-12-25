import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/keys.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import 'pin_pad.dart';

class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.keys, required this.onKey});
  final KeyManager keys;
  final Future<void> Function(Uint8List key, {bool recovered}) onKey;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  String? _message;
  bool _busy = false, _bio = false, _recovery = false;
  DateTime? _until;
  Timer? _tick;
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    _hold(await widget.keys.lockedUntil);
    final on = await widget.keys.biometricsOn;
    if (!mounted) return;
    setState(() => _bio = on);
    if (on) unawaited(_biometric());
  }

  void _hold(DateTime? until) {
    if (until == null || !mounted) return;
    _until = until;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (DateTime.now().isAfter(_until!)) {
        t.cancel();
        _until = null;
        _message = null;
      }
      setState(() {});
    });
    setState(() {});
  }

  Future<void> _biometric() async {
    try {
      final k = await widget.keys.unlockWithBiometrics();
      if (k != null) return await widget.onKey(k);
      if (mounted) setState(() => _message = 'Enter your PIN');
    } catch (_) {
      // Cancelled, locked out, or biometrics were re-enrolled: the PIN always works.
      if (mounted) setState(() => _message = 'Enter your PIN');
    }
  }

  Future<void> _try(Future<Uint8List?> Function() attempt, String wrong) async {
    setState(() => _busy = true);
    try {
      final k = await attempt();
      if (k != null) return await widget.onKey(k, recovered: _recovery);
      _message = wrong;
    } on LockedOut catch (e) {
      _message = null;
      _hold(e.until);
    } catch (e) {
      _message = 'Couldn’t open the vault. $e';
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pin = '';
        });
      }
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dc = context.dc;
    final wait = _until?.difference(DateTime.now());
    final text = wait != null ? 'Too many tries. Wait ${fmtDuration(wait)}' : _message ?? 'Enter your PIN';
    return Material(
      color: dc.hero,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              Icon(Icons.lock_outline, color: dc.onHero2, size: 30),
              const SizedBox(height: 14),
              Text('DocCompanion', style: context.t.title.copyWith(color: dc.onHero)),
              const SizedBox(height: 6),
              Semantics(
                liveRegion: true,
                child: Text(_busy ? 'Opening…' : text, style: context.t.body.copyWith(color: dc.onHero2), textAlign: TextAlign.center),
              ),
              const SizedBox(height: 30),
              if (_recovery) ...[
                SizedBox(
                  width: 340,
                  child: TextField(
                    controller: _code,
                    autocorrect: false,
                    enableSuggestions: false,
                    textCapitalization: TextCapitalization.characters,
                    style: context.t.mono(17),
                    minLines: 2,
                    maxLines: 2,
                    decoration: const InputDecoration(hintText: 'XXXX-XXXX-XXXX-XXXX-XXXX-XXXX'),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: dc.onHero, foregroundColor: dc.hero),
                  onPressed: _busy || wait != null
                      ? null
                      : () => _try(() => widget.keys.unlockWithRecovery(_code.text), 'That code doesn’t match'),
                  child: const Text('Unlock with code'),
                ),
              ] else
                PinPad(
                  value: _pin,
                  enabled: !_busy && wait == null,
                  corner: _bio
                      ? IconButton(
                          tooltip: 'Use biometrics',
                          icon: Icon(Icons.fingerprint, color: dc.onHero, size: 32),
                          onPressed: _biometric,
                        )
                      : null,
                  onChanged: (v) {
                    setState(() => _pin = v);
                    if (v.length == pinLength) _try(() => widget.keys.unlockWithPin(v), 'Wrong PIN. Try again');
                  },
                ),
              const SizedBox(height: 18),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: dc.onHero2),
                onPressed: () => setState(() => _recovery = !_recovery),
                child: Text(_recovery ? 'Use PIN instead' : 'Forgot PIN? Use recovery code'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
