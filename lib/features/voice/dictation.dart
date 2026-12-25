import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import 'recorder.dart';
import 'speech_packs.dart';
import 'speech_ui.dart';
import 'transcriber.dart';
import 'waveform.dart';

/// Speak, tap stop, get text. The audio isn't kept.
Future<String?> dictate(BuildContext context) async {
  final session = context.session;
  if (VoiceRecorder.instance.active) {
    toast(context, 'Finish the current recording first');
    return null;
  }
  var pack = speechPacks.where(session.speech.ready).firstOrNull;
  if (pack == null) {
    final c = await chooseTranscription(context, conversation: false);
    if (c == null || !context.mounted) return null;
    pack = c.pack;
  }
  if (!context.mounted) return null;
  return showModalBottomSheet<String>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    showDragHandle: false,
    builder: (_) => SessionScope(session: session, child: _Dictation(pack!)),
  );
}

class _Dictation extends StatefulWidget {
  const _Dictation(this.pack);
  final SpeechPack pack;

  @override
  State<_Dictation> createState() => _DictationState();
}

class _DictationState extends State<_Dictation> {
  final _rec = VoiceRecorder.instance;
  double? _progress;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    try {
      if (await _rec.start(context.session, kind: RecordingKind.dictation)) return;
      _fail('Microphone access is off. Turn it on in your phone’s settings for DocCompanion');
    } catch (e) {
      _fail('Couldn’t start the microphone. $e');
    }
  }

  void _fail(String m) {
    if (!mounted) return;
    toast(context, m);
    Navigator.pop(context);
  }

  Future<void> _finish() async {
    final s = context.session;
    setState(() => _progress = 0);
    final id = await _rec.stop();
    if (id == null) return;
    try {
      final pcm = await s.vault.readAll(id);
      final job = await s.speech.job(widget.pack);
      final r = await transcribe(pcm, job, onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      await s.vault.delete(id);
      s.db.delete('recordings', id);
      if (!mounted) return;
      final text = r.map((u) => u.text).join('\n').trim();
      if (text.isEmpty) toast(context, 'No speech was heard');
      Navigator.pop(context, text.isEmpty ? null : text);
    } catch (e) {
      // The audio is still in the vault under Recordings, so nothing said is lost.
      _fail('Couldn’t write that out. The audio is saved under Vault, Audio');
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 18),
            child: ListenableBuilder(
              listenable: _rec,
              builder: (context, _) => Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_progress != null ? 'Writing it out…' : (_rec.active ? 'Listening' : 'Starting microphone…'), style: context.t.heading),
                const SizedBox(height: 4),
                Text(
                  widget.pack.engine == Engine.medasr
                      ? 'Say “period”, “comma” or “new paragraph” for punctuation'
                      : 'Speak naturally; punctuation is added for you',
                  style: context.t.small,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                if (_progress != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 30),
                    child: LinearProgressIndicator(value: _progress == 0 ? null : _progress, backgroundColor: context.dc.sunken),
                  )
                else
                  Waveform(levels: _rec.levels, height: 64),
                Text(fmtDuration(_rec.elapsed), style: context.t.mono(20)),
                const SizedBox(height: 18),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _progress != null
                          ? null
                          : () async {
                              await _rec.discard();
                              if (context.mounted) Navigator.pop(context);
                            },
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(onPressed: _progress != null || !_rec.active ? null : _finish, child: const Text('Done')),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      );
}

/// Puts [text] at the cursor with sensible spacing.
void insertAtCursor(TextEditingController c, String text) {
  final t = c.text;
  final sel = c.selection;
  final a = sel.isValid ? sel.start : t.length, b = sel.isValid ? sel.end : t.length;
  final before = t.substring(0, a), after = t.substring(b);
  final lead = before.isEmpty || before.endsWith(' ') || before.endsWith('\n') ? '' : ' ';
  c.value = TextEditingValue(
    text: '$before$lead$text$after',
    selection: TextSelection.collapsed(offset: before.length + lead.length + text.length),
  );
}
