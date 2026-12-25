import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import 'recorder.dart';
import 'recording_page.dart';
import 'waveform.dart';

/// Choose what's being recorded, confirm consent, record.
class RecordPage extends StatefulWidget {
  const RecordPage({super.key, this.patientId, this.kind = RecordingKind.visit});
  final String? patientId;
  final RecordingKind kind;

  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> {
  final _rec = VoiceRecorder.instance;
  late RecordingKind _kind = widget.kind;
  late String? _patient = widget.patientId;
  bool _consent = false, _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      final ok = await _rec.start(context.session, kind: _kind, patientId: _patient, consent: _consent);
      if (!ok && mounted) toast(context, 'Microphone access is off. Turn it on in your phone’s settings for DocCompanion');
    } catch (e) {
      if (mounted) toast(context, 'Couldn’t start the microphone. $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    setState(() => _busy = true);
    final id = await _rec.stop();
    if (!mounted || id == null) return;
    await Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => RecordingPage(id: id)));
  }

  Future<void> _discard() async {
    if (await confirm(context, title: 'Discard this recording?', body: 'The audio is deleted now and can’t be recovered.', action: 'Discard')) {
      await _rec.discard();
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _rec,
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: Text(_rec.active ? 'Recording' : 'New recording')),
          body: _rec.active ? _live(context) : _setup(context),
        ),
      );

  Widget _setup(BuildContext context) => Column(children: [
        Expanded(
          child: PageList(top: 10, children: [
            Choice(
              options: {for (final k in RecordingKind.values) k: k.label},
              value: _kind,
              onChanged: (v) => setState(() => _kind = v),
            ),
            const SizedBox(height: 14),
            PatientField(patientId: _patient, onChanged: (v) => setState(() => _patient = v)),
            if (_kind == RecordingKind.visit) ...[
              const SizedBox(height: 14),
              Panel(
                padding: EdgeInsets.zero,
                child: CheckboxListTile(
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _consent,
                  onChanged: (v) => setState(() => _consent = v!),
                  title: Text('Everyone present has agreed to be recorded', style: context.t.bodyStrong),
                  subtitle: Text('Saved with the recording. Check your hospital’s policy and local law first.', style: context.t.small),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Text(
              'Audio is encrypted as it’s recorded and stays on this phone. Recording carries on if the screen locks.',
              style: context.t.small,
            ),
          ]),
        ),
        SafeArea(
          minimum: const EdgeInsets.all(16),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: const Color(0xFFB3261E),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.mic),
            label: const Text('Start recording'),
            onPressed: _busy || (_kind == RecordingKind.visit && !_consent) ? null : _start,
          ),
        ),
      ]);

  Widget _live(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            const Spacer(),
            Text(_rec.paused ? 'Paused' : 'Listening', style: context.t.small),
            const SizedBox(height: 6),
            Text(fmtDuration(_rec.elapsed), style: context.t.mono(54, weight: 400)),
            const SizedBox(height: 28),
            Waveform(levels: _rec.levels, color: _rec.paused ? context.dc.ink2 : null),
            if (_rec.error != null) ...[
              const SizedBox(height: 16),
              Pill('The microphone reported a problem', color: context.dc.danger, icon: Icons.error_outline),
            ],
            const Spacer(flex: 2),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _RoundButton(icon: Icons.delete_outline, label: 'Discard', onTap: _busy ? null : _discard),
              _RoundButton(icon: Icons.stop, label: 'Finish', big: true, onTap: _busy ? null : _stop),
              _RoundButton(
                icon: _rec.paused ? Icons.play_arrow : Icons.pause,
                label: _rec.paused ? 'Resume' : 'Pause',
                onTap: _busy ? null : (_rec.paused ? _rec.resume : _rec.pause),
              ),
            ]),
          ]),
        ),
      );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap, this.big = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final s = big ? 84.0 : 60.0;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Material(
          color: big ? const Color(0xFFB3261E) : context.dc.surface,
          shape: CircleBorder(side: BorderSide(color: big ? Colors.transparent : context.dc.line)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(width: s, height: s, child: Icon(icon, size: big ? 38 : 26, color: big ? Colors.white : context.dc.ink)),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: context.t.small),
      ]),
    );
  }
}

/// Shown above the tab bar while something is recording elsewhere.
class RecordingBar extends StatelessWidget {
  const RecordingBar({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: VoiceRecorder.instance,
        builder: (context, _) {
          final r = VoiceRecorder.instance;
          if (!r.active) return const SizedBox.shrink();
          return Material(
            color: const Color(0xFFB3261E),
            child: InkWell(
              onTap: () => push(context, const RecordPage()),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                child: Row(children: [
                  Icon(r.paused ? Icons.pause : Icons.mic, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(r.paused ? 'Recording paused' : 'Recording', style: context.t.bodyStrong.copyWith(color: Colors.white))),
                  Text(fmtDuration(r.elapsed), style: context.t.mono(16, color: Colors.white)),
                ]),
              ),
            ),
          );
        },
      );
}
