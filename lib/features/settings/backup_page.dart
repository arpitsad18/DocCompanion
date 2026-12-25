import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/backup.dart';
import '../../core/session.dart';
import '../../core/ui.dart';

class BackupPage extends StatefulWidget {
  const BackupPage({super.key});
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  final _a = TextEditingController(), _b = TextEditingController();
  double? _progress;
  String? _error;
  bool _show = false;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final s = context.session;
    if (_a.text.length < Backup.minPassphrase) return setState(() => _error = 'Use at least ${Backup.minPassphrase} characters. Four random words work well.');
    if (_a.text != _b.text) return setState(() => _error = 'The two passphrases don’t match.');
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _error = null;
      _progress = 0;
    });
    File? f;
    try {
      f = await Backup.create(s, _a.text, onProgress: (v) => mounted ? setState(() => _progress = v) : null);
      final to = await FilePicker.saveFileFromStream(fileName: p.basename(f.path), data: f.openRead().map(Uint8List.fromList));
      if (to != null) {
        s.settings.lastBackup = DateTime.now();
        if (mounted) {
          toast(context, 'Backup saved');
          Navigator.pop(context);
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'The backup couldn’t be saved. $e');
    } finally {
      await f?.delete().then((_) {}, onError: (_) {});
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Back up')),
        body: PageList(children: [
          Text(
            'One encrypted file with every record, picture and recording. Save it to a drive or cloud folder your hospital allows. '
            'It can only be opened with the passphrase you choose here, so write that down.',
            style: context.t.body,
          ),
          const SizedBox(height: 18),
          for (final (i, c) in [_a, _b].indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: c,
                obscureText: !_show,
                autocorrect: false,
                enableSuggestions: false,
                enabled: _progress == null,
                decoration: InputDecoration(
                  labelText: i == 0 ? 'Passphrase' : 'Passphrase again',
                  suffixIcon: i == 0
                      ? IconButton(
                          tooltip: _show ? 'Hide' : 'Show',
                          icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                          onPressed: () => setState(() => _show = !_show),
                        )
                      : null,
                ),
              ),
            ),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: context.t.body.copyWith(color: context.dc.danger))),
          if (_progress != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: LinearProgressIndicator(value: _progress == 0 ? null : _progress)),
          FilledButton(onPressed: _progress != null ? null : _go, child: Text(_progress != null ? 'Encrypting…' : 'Create backup')),
          const SizedBox(height: 14),
          Text('Your PIN, recovery code and downloaded speech packs aren’t included.', style: context.t.small),
        ]),
      );
}

class RestorePage extends StatefulWidget {
  const RestorePage({super.key});
  @override
  State<RestorePage> createState() => _RestorePageState();
}

class _RestorePageState extends State<RestorePage> {
  final _pass = TextEditingController();
  PlatformFile? _file;
  double? _progress;
  String? _error;

  @override
  void dispose() {
    _pass.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final s = context.session;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _error = null;
      _progress = 0;
    });
    // The picked file may live in another app, so work from a private copy.
    final tmp = File(p.join((await Session.scratch()).path, 'restore.dcbackup'));
    try {
      final sink = tmp.openWrite();
      await sink.addStream(_file!.readAsByteStream());
      await sink.close();
      final r = await Backup.restore(s, tmp, _pass.text, onProgress: (v) => mounted ? setState(() => _progress = v) : null);
      if (mounted) {
        Navigator.pop(context);
        toast(context, r.records == 0 && r.files == 0 ? 'Everything in that backup was already here' : 'Restored ${r.records} records and ${r.files} files');
      }
    } on BackupError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'That file couldn’t be read. $e');
    } finally {
      await tmp.delete().then((_) {}, onError: (_) {});
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Restore')),
        body: PageList(children: [
          Text('Adds what’s in the backup to what’s already here. If a record is in both, the one changed last is kept.', style: context.t.body),
          const SizedBox(height: 18),
          RowGroup(children: [
            RowItem(
              title: _file?.name ?? 'Choose a backup file',
              subtitle: _file == null ? 'It ends in .dcbackup' : 'Tap to choose another',
              leading: const Icon(Icons.folder_open_outlined),
              onTap: _progress != null
                  ? null
                  : () async {
                      final f = await FilePicker.pickFile();
                      if (f != null && mounted) setState(() => _file = f);
                    },
            ),
          ]),
          const SizedBox(height: 14),
          TextField(controller: _pass, obscureText: true, autocorrect: false, enableSuggestions: false, enabled: _progress == null, decoration: const InputDecoration(labelText: 'Backup passphrase')),
          const SizedBox(height: 14),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: context.t.body.copyWith(color: context.dc.danger))),
          if (_progress != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: LinearProgressIndicator(value: _progress == 0 ? null : _progress)),
          FilledButton(onPressed: _file == null || _progress != null ? null : _go, child: Text(_progress != null ? 'Restoring…' : 'Restore')),
        ]),
      );
}
