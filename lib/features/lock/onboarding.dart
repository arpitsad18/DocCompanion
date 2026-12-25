import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/keys.dart';
import '../../core/ui.dart';
import 'pin_pad.dart';

const _weak = {'123456', '654321', '012345', '123123', '121212', '112233', '159753', '147258'};
bool isWeakPin(String p) => _weak.contains(p) || p.split('').toSet().length == 1;

/// Welcome → PIN → repeat → recovery code. No account, no email, no network.
class Onboarding extends StatefulWidget {
  const Onboarding({super.key, required this.keys, required this.onDone});
  final KeyManager keys;
  final Future<void> Function(Uint8List key) onDone;

  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  int _step = 0;
  String _pin = '', _first = '';
  String? _note;
  ({Uint8List key, String recovery})? _made;
  bool _saved = false, _busy = false;

  Future<void> _digits(String v) async {
    setState(() => _pin = v);
    if (v.length < pinLength) return;
    if (_step == 1) {
      if (isWeakPin(v)) {
        setState(() {
          _pin = '';
          _note = 'That PIN is easy to guess. Pick another';
        });
        return;
      }
      setState(() {
        _first = v;
        _pin = '';
        _note = null;
        _step = 2;
      });
    } else if (v != _first) {
      setState(() {
        _pin = _first = '';
        _step = 1;
        _note = 'Those didn’t match. Start again';
      });
    } else {
      setState(() => _busy = true);
      try {
        final m = await widget.keys.create(v);
        if (mounted) {
          setState(() {
            _made = m;
            _step = 3;
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _pin = _first = '';
            _step = 1;
            _note = 'This phone’s secure storage refused the key. $e';
          });
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dc = context.dc;
    final soft = context.t.body.copyWith(color: dc.onHero2);
    final light = FilledButton.styleFrom(backgroundColor: dc.onHero, foregroundColor: dc.hero, minimumSize: const Size.fromHeight(54));
    return Scaffold(
      backgroundColor: dc.hero,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(26, 20, 26, 20),
              child: switch (_step) {
                0 => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Spacer(),
                    const TubeRow(),
                    const SizedBox(height: 34),
                    Text('Your clinical day,\nkept to yourself.', style: context.t.display.copyWith(color: dc.onHero, fontSize: 32)),
                    const SizedBox(height: 14),
                    Text(
                      'Photos, scans, recordings and notes go into an encrypted vault on this phone. '
                      'They never appear in your gallery, and there is no account or cloud.',
                      style: soft,
                    ),
                    const Spacer(flex: 2),
                    FilledButton(style: light, onPressed: () => setState(() => _step = 1), child: const Text('Set a PIN')),
                  ]),
                1 || 2 => Center(
                    child: SingleChildScrollView(
                      child: Column(children: [
                        Text(_step == 1 ? 'Choose a 6-digit PIN' : 'Enter it again', style: context.t.title.copyWith(color: dc.onHero)),
                        const SizedBox(height: 8),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _busy ? 'Creating your vault…' : _note ?? 'Different from the PIN that unlocks this phone',
                            style: soft,
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const SizedBox(height: 32),
                        PinPad(value: _pin, onChanged: _digits, enabled: !_busy),
                      ]),
                    ),
                  ),
                _ => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const SizedBox(height: 20),
                    Text('Write down your recovery code', style: context.t.title.copyWith(color: dc.onHero)),
                    const SizedBox(height: 10),
                    Text(
                      'If you forget your PIN this is the only way back in. We can’t reset it, because we never see it. '
                      'Keep it on paper, away from this phone.',
                      style: soft,
                    ),
                    const SizedBox(height: 24),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 22),
                      decoration: BoxDecoration(color: dc.onHero, borderRadius: BorderRadius.circular(14)),
                      child: Text(
                        _made!.recovery.replaceFirstMapped(RegExp(r'^(.{14})-'), (m) => '${m[1]}\n'),
                        textAlign: TextAlign.center,
                        style: context.t.mono(22, weight: 600, color: const Color(0xFF0D3F38)).copyWith(height: 1.6),
                      ),
                    ),
                    const SizedBox(height: 14),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      side: BorderSide(color: dc.onHero2, width: 1.6),
                      activeColor: dc.onHero,
                      checkColor: dc.hero,
                      value: _saved,
                      onChanged: (v) => setState(() => _saved = v!),
                      title: Text('I’ve written it down', style: context.t.body.copyWith(color: dc.onHero)),
                    ),
                    const Spacer(),
                    FilledButton(
                      style: light.copyWith(
                        backgroundColor: WidgetStateProperty.resolveWith(
                            (s) => s.contains(WidgetState.disabled) ? dc.onHero.withValues(alpha: .25) : dc.onHero),
                      ),
                      onPressed: _saved ? () => widget.onDone(_made!.key) : null,
                      child: const Text('Open my vault'),
                    ),
                  ]),
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The specimen rack motif: caps in order of draw.
class TubeRow extends StatelessWidget {
  const TubeRow({super.key});
  static const _caps = [Color(0xFF5DAFDB), Color(0xFFD8474E), Color(0xFFDDA631), Color(0xFF55A873), Color(0xFFA287DB), Color(0xFF95A3AA)];
  static const _fill = [.55, .8, .7, .45, .62, .35];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Row(children: [
          for (final (i, c) in _caps.indexed)
            Padding(padding: const EdgeInsets.only(right: 13), child: Tube(color: c, fill: _fill[i], height: 104, onDark: true)),
        ]),
      );
}

class Tube extends StatelessWidget {
  const Tube({super.key, required this.color, required this.fill, this.height = 72, this.onDark = false, this.selected = false});
  final Color color;
  final double fill, height;
  final bool onDark, selected;

  @override
  Widget build(BuildContext context) {
    final w = height * .27;
    final glass = onDark ? Colors.white.withValues(alpha: .09) : context.dc.sunken;
    return SizedBox(
      width: w,
      height: height,
      child: Column(children: [
        Container(
          height: height * .25,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(w * .18)),
        ),
        Expanded(
          child: Container(
            margin: EdgeInsets.symmetric(horizontal: w * .1),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: glass,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(w * .42)),
            ),
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: fill.clamp(0, 1),
              widthFactor: 1,
              child: ColoredBox(color: color.withValues(alpha: selected ? .95 : (onDark ? .75 : .55))),
            ),
          ),
        ),
      ]),
    );
  }
}
