import 'dart:async';
import 'dart:io';
import 'dart:math' show max;

import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import '../lock/pin_pages.dart';
import '../voice/recorder.dart';
import '../voice/speech_packs.dart';
import '../voice/speech_ui.dart';
import 'backup_page.dart';
import 'sample_data.dart';

const appVersion = '0.1.0';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool? _bio;
  bool _bioAvailable = false, _busy = false;
  int? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = context.session;
    final on = await s.keys.biometricsOn;
    final bytes = await s.vault.totalBytes;
    var can = false;
    try {
      can = (Platform.isAndroid || Platform.isIOS) && (await LocalAuthentication().getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      // No biometric hardware, or none set up.
    }
    if (mounted) {
      setState(() {
        _bio = on;
        _bytes = bytes;
        _bioAvailable = can;
      });
    }
  }

  Future<void> _toggleBio(bool on) async {
    final s = context.session;
    if (!on) {
      await s.keys.disableBiometrics();
    } else {
      if (!await confirmPin(context, 'Confirm your PIN')) return;
      try {
        await s.keys.enableBiometrics(s.key);
      } catch (_) {
        if (mounted) toast(context, 'This phone didn’t accept that. Your PIN still works.');
      }
    }
    final now = await s.keys.biometricsOn;
    if (mounted) setState(() => _bio = now);
  }

  Future<void> _renew() async {
    final s = context.session;
    if (!await confirmPin(context, 'Confirm your PIN')) return;
    final code = await s.keys.renewRecovery(s.key);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Your new recovery code'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          SelectableText(code.replaceFirstMapped(RegExp(r'^(.{14})-'), (m) => '${m[1]}\n'), style: context.t.mono(20, weight: 650).copyWith(height: 1.6)),
          const SizedBox(height: 12),
          const Text('Write it on paper and keep it away from this phone. The old code no longer works.'),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('I’ve written it down'))],
      ),
    );
  }

  Future<void> _erase() async {
    if (VoiceRecorder.instance.active) return toast(context, 'Stop the recording first.');
    final ok = await confirm(context,
        title: 'Erase everything?',
        body: 'Every patient, picture, recording and note on this phone is destroyed. Only a backup you saved elsewhere can bring them back.',
        action: 'Continue');
    if (!ok || !mounted || !await confirmPin(context, 'Enter your PIN to erase everything') || !mounted) return;
    await DocCompanionApp.of(context).eraseEverything();
  }

  @override
  Widget build(BuildContext context) {
    final session = context.session, s = session.settings, t = context.t;
    Widget toggle(String title, String sub, bool v, ValueChanged<bool>? f) => SwitchListTile(
          title: Text(title, style: t.bodyStrong),
          subtitle: Text(sub, style: t.small),
          value: v,
          onChanged: f,
        );
    Widget block(String label, Widget child) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: t.bodyStrong), const SizedBox(height: 6), child]),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: Listenable.merge([s, session.speech]),
        builder: (context, _) => PageList(children: [
          const SectionTitle('You', top: 6),
          RowGroup(children: [
            RowItem(
              title: s.name.isEmpty ? 'Add your name' : s.name,
              subtitle: [s.grade, s.hospital].where((x) => x.isNotEmpty).join(' · ').ifEmpty('Printed on exports and SBAR messages'),
              leading: const Icon(Icons.badge_outlined),
              trailing: Icon(Icons.chevron_right, color: context.dc.ink2, size: 20),
              onTap: () => push(context, const _Profile()),
            ),
          ]),
          const SectionTitle('Appearance and units'),
          RowGroup(children: [
            block('Theme', Choice(options: const {ThemeMode.system: 'Match phone', ThemeMode.light: 'Light', ThemeMode.dark: 'Dark'}, value: s.theme, onChanged: (v) => s.theme = v)),
            block('Results and calculators', Choice(options: const {false: 'mg/dL, g/dL', true: 'mmol/L, μmol/L'}, value: s.si, onChanged: (v) => s.si = v)),
          ]),
          const SectionTitle('Ward and handover'),
          RowGroup(children: [
            block(
              'A plan is out of date after',
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Choice(options: const {12: '12 hours', 24: '24 hours', 48: '48 hours'}, value: s.staleHours, onChanged: (v) => s.staleHours = v),
                const SizedBox(height: 8),
                Text('The ward list and handover then ask whether it’s still right. This is a reminder, not a clinical standard.', style: context.t.small),
              ]),
            ),
          ]),
          const SectionTitle('Lock and privacy'),
          RowGroup(children: [
            block(
              'Lock when I leave the app for',
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Choice(options: const {0: 'Any time', 60: '1 minute', 300: '5 minutes', 900: '15 minutes'}, value: s.lockAfter, onChanged: (v) => s.lockAfter = v),
                const SizedBox(height: 8),
                Text('It also locks when nobody touches it for ${max(2, s.lockAfter ~/ 60)} minutes, unless it’s recording.', style: context.t.small),
              ]),
            ),
            toggle('Unlock with fingerprint or face', _bioAvailable ? 'The PIN always works too' : 'Set one up in your phone’s settings first', _bio ?? false,
                _bio == null || (!_bioAvailable && !_bio!) ? null : _toggleBio),
            RowItem(
              title: 'Change PIN',
              leading: const Icon(Icons.pin_outlined),
              onTap: () async {
                if (await confirmPin(context, 'Enter your current PIN') && context.mounted && await setNewPin(context) && context.mounted) toast(context, 'PIN changed');
              },
            ),
            RowItem(title: 'New recovery code', subtitle: 'If the old one is lost or was seen', leading: const Icon(Icons.vpn_key_outlined), onTap: _renew),
            toggle('Block screenshots', Platform.isIOS ? 'Hides the app in the app switcher' : 'Also hides the app in recent apps', s.blockScreenshots, (v) => s.blockScreenshots = v),
            toggle('Show details in reminders', s.reminderDetail ? 'Titles can be read on your lock screen' : 'Reminders say “Clinic at 14:00”, with no names', s.reminderDetail,
                (v) => s.reminderDetail = v),
          ]),
          const SectionTitle('Speech to text'),
          RowGroup(children: [
            RowItem(
              title: 'Speech packs',
              subtitle: switch (speechPacks.where(session.speech.ready).length) { 0 => 'None downloaded yet', 1 => '1 downloaded', final n => '$n downloaded' },
              leading: const Icon(Icons.graphic_eq),
              trailing: Icon(Icons.chevron_right, color: context.dc.ink2, size: 20),
              onTap: () => push(context, const SpeechPacksPage()),
            ),
          ]),
          const SectionTitle('Your data'),
          RowGroup(children: [
            RowItem(
              title: 'Back up',
              subtitle: s.lastBackup == null ? 'Never backed up. If this phone is lost, so is everything here' : 'Last backup ${midSentence(fmtDayTime(s.lastBackup!))}',
              leading: const Icon(Icons.save_alt),
              onTap: () => push(context, const BackupPage()),
            ),
            RowItem(title: 'Restore from a backup', leading: const Icon(Icons.settings_backup_restore), onTap: () => push(context, const RestorePage())),
            RowItem(title: 'Storage used', subtitle: _bytes == null ? 'Counting…' : '${fmtBytes(_bytes!)} of encrypted pictures and audio', leading: const Icon(Icons.sd_storage_outlined)),
            RowItem(
              title: _busy ? 'Working…' : (SampleData.present(session.db) ? 'Remove sample patients' : 'Add sample patients'),
              subtitle: 'Four made-up patients for looking around',
              leading: const Icon(Icons.science_outlined),
              onTap: _busy
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      SampleData.present(session.db) ? await SampleData.remove(session) : await SampleData.add(session);
                      if (mounted) setState(() => _busy = false);
                    },
            ),
            RowItem(
              title: 'Erase everything',
              titleStyle: t.bodyStrong.copyWith(color: context.dc.danger),
              leading: Icon(Icons.delete_forever_outlined, color: context.dc.danger),
              onTap: _erase,
            ),
          ]),
          const SectionTitle('About'),
          RowGroup(children: [
            RowItem(
              title: 'Clinical safety',
              subtitle: 'What to trust, and what to check',
              leading: const Icon(Icons.health_and_safety_outlined),
              onTap: () => push(context, const SafetyPage()),
            ),
            RowItem(
              title: 'Licences',
              subtitle: 'Version $appVersion',
              leading: const Icon(Icons.description_outlined),
              onTap: () => showLicensePage(context: context, applicationName: 'DocCompanion', applicationVersion: appVersion),
            ),
          ]),
        ]),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class _Profile extends StatefulWidget {
  const _Profile();
  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  late final _s = context.session.settings;
  late final _c = [for (final v in [_s.name, _s.grade, _s.hospital, _s.registration, fmtNum(_s.cmeTarget)]) TextEditingController(text: v)];

  @override
  void dispose() {
    for (final c in _c) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final v = [for (final c in _c) c.text.trim()];
    _s
      ..name = v[0]
      ..grade = v[1]
      ..hospital = v[2]
      ..registration = v[3]
      ..cmeTarget = double.tryParse(v[4].replaceAll(',', '.')) ?? _s.cmeTarget;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('You'), actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 40)), onPressed: _save, child: const Text('Save')),
          ),
        ]),
        body: PageList(top: 10, children: [
          for (final (i, (l, h)) in const [
            ('Name', 'Dr A Sharma'),
            ('Grade or role', 'Medical resident, year 2'),
            ('Hospital', ''),
            ('Registration number', 'Printed on exports if you add it'),
            ('CME credits needed a year', ''),
          ].indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: TextField(
                controller: _c[i],
                textCapitalization: TextCapitalization.words,
                keyboardType: i == 4 ? const TextInputType.numberWithOptions(decimal: true) : null,
                decoration: InputDecoration(labelText: l, hintText: h),
              ),
            ),
        ]),
      );
}

class SafetyPage extends StatelessWidget {
  const SafetyPage({super.key});

  @override
  Widget build(BuildContext context) {
    Widget part(String h, String b) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SectionTitle(h, top: 18), Text(b, style: context.t.body)]);
    return Scaffold(
      appBar: AppBar(title: const Text('Clinical safety')),
      body: PageList(children: [
        part('This is not a medical device',
            'DocCompanion supports your memory, not your judgement. It hasn’t been assessed by any regulator, and nothing in it should be the only reason for a clinical decision.'),
        part('Calculators and cheat sheets',
            'They were drafted by AI from published papers and guidelines. The calculators were tested against worked examples, but no clinician has reviewed any of it yet. Check doses and thresholds against your local protocol or formulary.'),
        part('Transcripts', 'Speech recognition mishears names, numbers and negatives, such as “no chest pain”. Read a transcript against the audio before you use it.'),
        part('Reference ranges', 'Results are flagged against typical adult ranges. Your laboratory’s own ranges take priority.'),
        part('Patient information',
            'Everything is encrypted and stays on this phone unless you share or back it up. You still need consent for photos and recordings, and your hospital’s policy on personal devices applies.'),
      ]),
    );
  }
}
