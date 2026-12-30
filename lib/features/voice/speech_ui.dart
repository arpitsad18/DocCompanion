import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import 'speech_packs.dart';

Future<bool> downloadPack(BuildContext context, SpeechPack k) async {
  final store = context.session.speech;
  try {
    await store.download(k);
    return true;
  } on DownloadCancelled {
    return false;
  } on FormatException catch (e) {
    if (context.mounted) toast(context, e.message);
  } on SocketException {
    if (context.mounted) toast(context, 'No connection. What’s downloaded so far is kept, so try again later');
  } catch (e) {
    if (context.mounted) toast(context, 'Download stopped: $e. Try again to pick up where it left off');
  }
  return false;
}

/// One downloadable speech pack: get, progress, or remove.
class PackTile extends StatelessWidget {
  const PackTile(this.pack, {super.key});
  final SpeechPack pack;

  @override
  Widget build(BuildContext context) {
    final store = context.session.speech;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = store.progress[pack.id];
        final ready = store.ready(pack);
        return Column(children: [
          RowItem(
            title: pack.name,
            subtitle: '${pack.about}\n${p != null ? '${(p * 100).round()}% of ' : ''}${fmtBytes(pack.bytes)}',
            maxSubtitleLines: 5,
            leading: Icon(ready ? Icons.check_circle : Icons.graphic_eq, color: ready ? context.dc.ok : context.dc.ink2),
            trailing: p != null
                ? TextButton(onPressed: () => store.cancel(pack), child: const Text('Cancel'))
                : ready
                    ? IconButton(
                        tooltip: 'Remove ${pack.name}',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          if (await confirm(context,
                              title: 'Remove ${pack.name}?', body: 'Frees ${fmtBytes(pack.bytes)}. You can download it again.', action: 'Remove')) {
                            await store.remove(pack);
                          }
                        },
                      )
                    : TextButton(onPressed: () => downloadPack(context, pack), child: const Text('Get')),
          ),
          if (p != null) LinearProgressIndicator(value: p, minHeight: 3, backgroundColor: context.dc.sunken),
        ]);
      },
    );
  }
}

class SpeechPacksPage extends StatelessWidget {
  const SpeechPacksPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Speech to text')),
        body: PageList(top: 8, children: [
          Text(
            'Transcription runs on this phone. Download a pack once, on Wi-Fi if you can; after that it works with no signal and no audio is ever sent anywhere.',
            style: context.t.body.copyWith(color: context.dc.ink2),
          ),
          const SizedBox(height: 16),
          RowGroup(children: [for (final k in speechPacks) PackTile(k), const PackTile(speakerPack)]),
          const SizedBox(height: 16),
          Text(
            'Medical dictation is Google’s MedASR, used under the Health AI Developer Foundations terms. Conversation and Many languages are OpenAI Whisper. '
            'Machine transcripts contain mistakes, including drug names, doses and negatives. Read them before you rely on them.',
            style: context.t.small,
          ),
        ]),
      );
}

/// "Which model, which language" before transcribing. Returns a ready setup.
Future<({SpeechPack pack, int speakers, String language, bool translate})?> chooseTranscription(
  BuildContext context, {
  required bool conversation,
}) {
  final session = context.session;
  final store = session.speech;
  var pack = conversation
      ? (store.ready(speechPacks[2]) && !store.ready(speechPacks[1]) ? speechPacks[2] : speechPacks[1])
      : (store.ready(speechPacks[0]) || !speechPacks.any(store.ready) ? speechPacks[0] : speechPacks.firstWhere(store.ready));
  var speakers = conversation ? 2 : 0;
  var language = '';
  var translate = false;

  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => SessionScope(
      session: session,
      child: StatefulBuilder(
        builder: (context, set) => ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final needs = [if (!store.ready(pack)) pack, if (speakers != 0 && !store.ready(speakerPack)) speakerPack];
            final busy = needs.where(store.downloading).firstOrNull;
            return ListView(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(18, 0, 18, 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                Text('Write out this recording', style: context.t.title),
                const SizedBox(height: 14),
                Choice(options: {for (final k in speechPacks) k: k.name}, value: pack, onChanged: (v) => set(() => pack = v)),
                const SizedBox(height: 6),
                Text(pack.about, style: context.t.small),
                if (pack.multilingual) ...[
                  const SizedBox(height: 16),
                  Text('Language spoken', style: context.t.smallStrong),
                  const SizedBox(height: 4),
                  Choice(options: languages, value: language, scroll: true, onChanged: (v) => set(() => language = v)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Write it in English', style: context.t.bodyStrong),
                    value: translate,
                    onChanged: (v) => set(() => translate = v),
                  ),
                ],
                const SizedBox(height: 16),
                Text('Voices', style: context.t.smallStrong),
                const SizedBox(height: 4),
                Choice(
                  options: const {0: 'One', 2: 'Two', 3: 'Three', -1: 'Not sure'},
                  value: speakers,
                  onChanged: (v) => set(() => speakers = v),
                ),
                const SizedBox(height: 20),
                if (busy != null)
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Downloading ${busy.name}, ${((store.progress[busy.id] ?? 0) * 100).round()}%', style: context.t.small),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: store.progress[busy.id], backgroundColor: context.dc.sunken),
                    TextButton(onPressed: () => store.cancel(busy), child: const Text('Cancel download')),
                  ])
                else if (needs.isNotEmpty)
                  FilledButton(
                    onPressed: () async {
                      for (final k in needs) {
                        if (!await downloadPack(context, k)) return;
                      }
                    },
                    child: Text('Download once (${fmtBytes(needs.fold(0, (n, k) => n + k.bytes))})'),
                  )
                else
                  FilledButton(
                    onPressed: () => Navigator.pop(sheet, (pack: pack, speakers: speakers, language: language, translate: translate)),
                    child: const Text('Transcribe on this phone'),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
