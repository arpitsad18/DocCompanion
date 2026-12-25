import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/session.dart';
import '../../core/share.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../notes/note_editor.dart';
import 'recorder.dart';
import 'speech_ui.dart';
import 'transcriber.dart';

/// Transcriptions keep running if you leave the page.
final transcribing = ValueNotifier<Map<String, double>>({});

Future<void> runTranscription(Session s, String id, TranscribeJob job) async {
  void set(double? v) {
    final m = {...transcribing.value};
    v == null ? m.remove(id) : m[id] = v;
    transcribing.value = m;
  }

  set(0);
  try {
    final pcm = await s.vault.readAll(id, allowTruncated: true);
    final result = await transcribe(pcm, job, onProgress: set);
    s.db.put('recordings', {'id': id, 'transcript': jsonEncode([for (final u in result) u.toJson()]), 'state': 'transcribed'});
  } finally {
    set(null);
  }
}

class RecordingPage extends StatefulWidget {
  const RecordingPage({super.key, required this.id});
  final String id;

  @override
  State<RecordingPage> createState() => _RecordingPageState();
}

class _RecordingPageState extends State<RecordingPage> {
  final _player = AudioPlayer();
  final _subs = <StreamSubscription<Object?>>[];
  Duration _pos = Duration.zero;
  bool _playing = false, _loading = false;
  double _rate = 1;
  File? _tmp;

  @override
  void initState() {
    super.initState();
    _subs.addAll([
      _player.onPositionChanged.listen((d) => setState(() => _pos = d)),
      _player.onPlayerStateChanged.listen((s) => setState(() => _playing = s == PlayerState.playing)),
      _player.onPlayerComplete.listen((_) => setState(() => _pos = Duration.zero)),
    ]);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    _tmp?.delete().ignore();
    super.dispose();
  }

  /// Players need a file. It lives in private scratch only while this page is open.
  Future<void> _ensureLoaded() async {
    final vault = context.session.vault;
    if (_tmp != null && await _tmp!.exists()) return;
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final pcm = await vault.readAll(widget.id, allowTruncated: true);
      final f = File(p.join((await Session.scratch()).path, '${widget.id}.wav'));
      await f.writeAsBytes(wavFrom(pcm), flush: true);
      _tmp = f;
      await _player.setSourceDeviceFile(f.path, mimeType: 'audio/wav');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggle() async {
    if (_playing) return _player.pause();
    try {
      await _ensureLoaded();
      await _player.resume();
    } catch (e) {
      if (mounted) toast(context, 'Couldn’t play this recording. $e');
    }
  }

  Future<void> _seek(Duration d, {bool play = false}) async {
    await _ensureLoaded();
    await _player.seek(d);
    if (play) await _player.resume();
    setState(() => _pos = d);
  }

  Future<void> _transcribe(Recording r) async {
    final s = context.session;
    final c = await chooseTranscription(context, conversation: r.kind == RecordingKind.visit);
    if (c == null || !mounted) return;
    if (c.speakers != 0 && r.duration > maxDiarise) {
      toast(context, 'Voices aren’t separated in recordings over ${maxDiarise.inMinutes} minutes');
    }
    final job = await s.speech.job(c.pack, speakers: c.speakers, language: c.language, translate: c.translate);
    try {
      await runTranscription(s, widget.id, job);
    } catch (e) {
      if (mounted) toast(context, 'Couldn’t transcribe this. $e');
    }
  }

  void _names(Recording r) {
    final n = r.transcript!.map((u) => u.speaker).reduce((a, b) => a > b ? a : b) + 1;
    void save(List<String> names) {
      context.db.put('recordings', {'id': r.id, 'speakers': jsonEncode(names)});
      Navigator.pop(context);
    }

    final first = r.transcript!.first;
    showDcSheet<void>(context, title: 'Who is ${r.speakerName(0)}?', children: [
      Text('They said: “${first.text.length > 120 ? '${first.text.substring(0, 120)}…' : first.text}”', style: context.t.body),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => save(['Doctor', 'Patient', for (var i = 2; i < n; i++) 'Speaker ${i + 1}']),
            child: const Text('The doctor'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton(
            onPressed: () => save(['Patient', 'Doctor', for (var i = 2; i < n; i++) 'Speaker ${i + 1}']),
            child: const Text('The patient'),
          ),
        ),
      ]),
    ]);
  }

  Future<void> _menu(String v, Recording r) async {
    final db = context.db, vault = context.session.vault;
    switch (v) {
      case 'rename':
        final c = TextEditingController(text: r.title);
        final t = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Name this recording'),
            content: TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.sentences),
            actions: [TextButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Save'))],
          ),
        );
        if (t != null) db.put('recordings', {'id': r.id, 'title': t});
      case 'share':
        if (!await confirm(context,
            title: 'Share the audio?',
            body: 'The copy you share is not encrypted, and voices can identify a patient.',
            action: 'Share',
            danger: false)) {
          return;
        }
        await shareBytes(wavFrom(await vault.readAll(r.id, allowTruncated: true)), 'recording.wav', 'audio/wav');
      case 'delete':
        if (await confirm(context, title: 'Delete this recording?', body: 'The audio and transcript are removed for good.', action: 'Delete')) {
          await vault.delete(r.id);
          if (mounted) Navigator.pop(context);
          db.delete('recordings', r.id);
        }
    }
  }

  @override
  Widget build(BuildContext context) => Live(
        db: context.db,
        tables: const {'recordings', 'patients'},
        query: (db) => db.byId('recordings', widget.id),
        builder: (context, row) {
          if (row == null) return const Scaffold();
          final r = Recording(row);
          final t = r.transcript;
          final many = t != null && t.any((u) => u.speaker > 0);
          return Scaffold(
            appBar: AppBar(
              title: Text(r.kind.label),
              actions: [
                PopupMenuButton<String>(
                  onSelected: (v) => _menu(v, r),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: Text('Rename')),
                    PopupMenuItem(value: 'share', child: Text('Share audio')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ],
            ),
            body: PageList(children: [
              Text(r.label, style: context.t.title),
              const SizedBox(height: 4),
              Text([fmtDayTime(r.started), fmtDuration(r.duration), if (r.consent) 'consent recorded'].join(' · '), style: context.t.small),
              const SizedBox(height: 14),
              PatientField(patientId: r.patientId, onChanged: (v) => context.db.put('recordings', {'id': r.id, 'patient_id': v})),
              const SizedBox(height: 14),
              Panel(
                padding: const EdgeInsets.fromLTRB(8, 10, 14, 10),
                child: Row(children: [
                  IconButton.filled(
                    tooltip: _playing ? 'Pause' : 'Play',
                    iconSize: 28,
                    onPressed: _loading ? null : _toggle,
                    icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                  ),
                  Expanded(
                    child: Slider(
                      value: _pos.inMilliseconds.clamp(0, r.duration.inMilliseconds).toDouble(),
                      max: r.duration.inMilliseconds.toDouble().clamp(1, double.infinity),
                      onChanged: (v) => _seek(Duration(milliseconds: v.round())),
                    ),
                  ),
                  Text(fmtDuration(_pos), style: context.t.mono(13, color: context.dc.ink2)),
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(48, 40), padding: EdgeInsets.zero),
                    onPressed: () {
                      _rate = switch (_rate) { 1 => 1.5, 1.5 => 2, _ => 1 };
                      _player.setPlaybackRate(_rate);
                      setState(() {});
                    },
                    child: Text('${fmtNum(_rate, 1)}×'),
                  ),
                ]),
              ),
              ValueListenableBuilder(
                valueListenable: transcribing,
                builder: (context, all, _) {
                  final v = all[r.id];
                  if (v != null) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Transcribing on this phone, ${(v * 100).round()}%', style: context.t.bodyStrong),
                        const SizedBox(height: 10),
                        LinearProgressIndicator(value: v == 0 ? null : v, backgroundColor: context.dc.sunken),
                        const SizedBox(height: 8),
                        Text('You can leave this page. Keep the app open.', style: context.t.small),
                      ]),
                    );
                  }
                  if (t == null) {
                    return EmptyState(
                      icon: Icons.notes,
                      title: 'No transcript yet',
                      body: 'Turn this into text without the audio leaving your phone.',
                      action: 'Transcribe',
                      onAction: () => _transcribe(r),
                    );
                  }
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SectionTitle('Transcript', action: 'Redo', onAction: () => _transcribe(r)),
                    if (t.isEmpty) Text('No speech was found in this recording.', style: context.t.body),
                    if (many && r.speakers.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: OutlinedButton.icon(
                          onPressed: () => _names(r),
                          icon: const Icon(Icons.people_outline),
                          label: const Text('Say who’s who'),
                        ),
                      ),
                    for (final u in t)
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _seek(Duration(milliseconds: (u.start * 1000).round()), play: true),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            SizedBox(
                              width: MediaQuery.textScalerOf(context).scale(48),
                              child: Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(fmtDuration(Duration(seconds: u.start.floor())), style: context.t.mono(12.5, color: context.dc.ink2)),
                              ),
                            ),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                if (many)
                                  Text(r.speakerName(u.speaker),
                                      style: context.t.smallStrong.copyWith(color: u.speaker == 0 ? context.dc.primary : context.dc.warn)),
                                Text(u.text, style: context.t.body),
                              ]),
                            ),
                          ]),
                        ),
                      ),
                    if (t.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Wrap(spacing: 10, runSpacing: 10, children: [
                        FilledButton.icon(
                          icon: const Icon(Icons.edit_note),
                          label: const Text('Make a note'),
                          onPressed: () => openNote(context, patientId: r.patientId, title: r.title, body: r.transcriptText),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.copy),
                          label: const Text('Copy'),
                          onPressed: () => copyText(context, r.transcriptText),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      Text('Machine transcript: check drug names, doses and negatives against the audio.', style: context.t.small),
                    ],
                  ]);
                },
              ),
            ]),
          );
        },
      );
}

class RecordingTile extends StatelessWidget {
  const RecordingTile(this.r, {super.key, this.showPatient = true});
  final Recording r;
  final bool showPatient;

  @override
  Widget build(BuildContext context) {
    final who = showPatient ? (context.db.byId('patients', r.patientId)?['name'] as String?) : null;
    return RowItem(
      title: r.label,
      subtitle: [?who, fmtDuration(r.duration), if (r.state == 'transcribed') 'transcribed' else 'audio only'].join(' · '),
      leading: Icon(r.kind.icon),
      onTap: () => push(context, RecordingPage(id: r.id)),
    );
  }
}
