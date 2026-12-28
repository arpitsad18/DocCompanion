import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import '../scan/scan_page.dart';
import '../history/history_page.dart';
import '../media/camera_page.dart';
import '../notes/note_editor.dart';
import '../patients/patient_forms.dart';
import '../patients/patient_page.dart';
import '../schedule/event_form.dart';
import '../vault/vault_tab.dart';
import '../voice/record_page.dart';
import '../ward/job_sheet.dart';
import '../ward/ward_tab.dart';
import '../work/cme_page.dart';
import '../work/logbook_page.dart';
import 'search_page.dart';
import 'today_tab.dart';
import 'toolkit_tab.dart';

/// Four places and one button. The button is the point of the app: whatever
/// you need to keep, it's one tap from anywhere.
class Shell extends StatefulWidget {
  const Shell({super.key, this.initialTab});

  /// Normally the ward list if anyone is on it, otherwise Today.
  final int? initialTab;

  static ShellState? maybeOf(BuildContext context) => context.findAncestorStateOfType<ShellState>();

  @override
  State<Shell> createState() => ShellState();
}

class ShellState extends State<Shell> {
  late final _home = widget.initialTab ?? (context.db.count("SELECT count(*) FROM patients WHERE status = 'inpatient'") > 0 ? 1 : 0);
  late int _tab = _home;
  late final _seen = {_tab};
  final vaultSection = ValueNotifier(VaultSection.images);
  StreamSubscription<Uri?>? _clicks;
  late final _open = DocCompanionApp.of(context).vaultOpen;
  Uri? _pending;

  @override
  void initState() {
    super.initState();
    _open.addListener(_runPending);
    if ((Platform.isAndroid || Platform.isIOS) && !Platform.environment.containsKey('FLUTTER_TEST')) {
      HomeWidget.initiallyLaunchedFromHomeWidget().then(_link, onError: (_) {});
      _clicks = HomeWidget.widgetClicked.listen(_link, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _open.removeListener(_runPending);
    _clicks?.cancel();
    vaultSection.dispose();
    super.dispose();
  }

  void go(int tab, {VaultSection? section}) {
    if (section != null) vaultSection.value = section;
    setState(() {
      _tab = tab;
      _seen.add(tab);
    });
  }

  /// A tap on the home-screen widget or a launcher shortcut. If the vault is
  /// locked it waits: the PIN comes first, always.
  void _link(Uri? u) {
    if (u == null || u.scheme != 'doccompanion') return;
    _pending = u;
    _runPending();
  }

  void _runPending() {
    final u = _pending;
    if (u == null || !_open.value) return;
    _pending = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (u.host) {
        case 'capture':
          push(context, const CameraPage());
        case 'record':
          push(context, const RecordPage());
        case 'note':
          openNote(context);
        case 'search':
          push(context, const SearchPage());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    const tabs = [TodayTab(), WardTab(), null, ToolkitTab()];
    return PopScope(
      canPop: _tab == _home,
      onPopInvokedWithResult: (did, _) {
        if (!did) go(_home);
      },
      child: Scaffold(
        body: IndexedStack(index: _tab, sizing: StackFit.expand, children: [
          for (final (i, t) in tabs.indexed)
            !_seen.contains(i)
                ? const SizedBox.shrink()
                : i == 0
                    ? t!
                    : SafeArea(bottom: false, child: Padding(padding: const EdgeInsets.only(top: 14), child: t ?? VaultTab(section: vaultSection))),
        ]),
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          const RecordingBar(),
          _Bar(tab: _tab, onTab: go, onNew: () => showNew(context)),
        ]),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.tab, required this.onTab, required this.onNew});
  final int tab;
  final ValueChanged<int> onTab;
  final VoidCallback onNew;

  static const _items = [
    ('Today', Icons.wb_twilight_outlined, Icons.wb_twilight),
    ('Ward', Icons.view_agenda_outlined, Icons.view_agenda),
    ('Vault', Icons.photo_library_outlined, Icons.photo_library),
    ('Toolkit', Icons.medical_services_outlined, Icons.medical_services),
  ];

  @override
  Widget build(BuildContext context) {
    final dc = context.dc;
    Widget item(int i) {
      final (label, icon, on) = _items[i];
      final sel = i == tab;
      return Expanded(
        child: Semantics(
          button: true,
          selected: sel,
          label: label,
          excludeSemantics: true,
          child: InkResponse(
            radius: 40,
            onTap: () {
              HapticFeedback.selectionClick();
              onTab(i);
            },
            child: SizedBox(
              height: 62,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(sel ? on : icon, size: 25, color: sel ? dc.primary : dc.ink2),
                const SizedBox(height: 3),
                Text(label, style: context.t.micro.copyWith(color: sel ? dc.primary : dc.ink2), maxLines: 1, textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25)),
              ]),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(color: dc.surface, border: Border(top: BorderSide(color: dc.line))),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Row(children: [
              item(0),
              item(1),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Semantics(
                  button: true,
                  label: 'New',
                  excludeSemantics: true,
                  child: Material(
                    color: dc.primary,
                    borderRadius: BorderRadius.circular(17),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(17),
                      onTap: onNew,
                      onLongPress: () {
                        HapticFeedback.mediumImpact();
                        push(context, const CameraPage());
                      },
                      child: SizedBox(width: 58, height: 50, child: Icon(Icons.add, color: dc.onPrimary, size: 30)),
                    ),
                  ),
                ),
              ),
              item(2),
              item(3),
            ]),
          ),
        ),
      ),
    );
  }
}

Future<void> showNew(BuildContext context) async {
  final go = await showDcSheet<Future<void> Function(BuildContext)>(context, title: 'New', children: [const _NewGrid()]);
  if (go != null && context.mounted) await go(context);
}

class _NewGrid extends StatelessWidget {
  const _NewGrid();

  @override
  Widget build(BuildContext context) {
    final dc = context.dc;
    final small = <(String, IconData, Future<void> Function(BuildContext))>[
      ('Note', Icons.edit_note, (c) => openNote(c)),
      ('History', Icons.assignment_outlined, (c) => startHistory(c)),
      (
        'Job',
        Icons.add_task,
        (c) => addJob(c, patients: [for (final r in c.db.all("SELECT * FROM patients WHERE status = 'inpatient'")) Patient(r)])
      ),
      ('Scan sheet', Icons.document_scanner_outlined, (c) => startScan(c, null)),
      (
        'Patient',
        Icons.person_add_alt,
        (c) async {
          final id = await editPatient(c);
          if (id != null && c.mounted) await push(c, PatientPage(id: id));
        }
      ),
      ('Event', Icons.event_outlined, (c) => editEvent(c)),
      ('Consult', Icons.forum_outlined, (c) => editConsult(c)),
      ('Import', Icons.add_photo_alternate_outlined, (c) => importImages(c)),
      ('CME', Icons.school_outlined, (c) => editCme(c)),
      ('Procedure', Icons.fact_check_outlined, (c) => editLog(c)),
    ];
    Widget big(String title, String sub, IconData icon, Future<void> Function(BuildContext) go) => Expanded(
          child: Panel(
            color: dc.hero,
            onTap: () => Navigator.pop(context, go),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: dc.onHero, size: 30),
              const SizedBox(height: 22),
              Text(title, style: context.t.heading.copyWith(color: dc.onHero)),
              Text(sub, style: context.t.small.copyWith(color: dc.onHero2)),
            ]),
          ),
        );
    return Column(children: [
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          big('Photo', 'Film, report, slide or wound', Icons.photo_camera_outlined, (c) => push(c, const CameraPage())),
          const SizedBox(width: 10),
          big('Recording', 'Consultation, dictation or memo', Icons.mic_none, (c) => push(c, const RecordPage())),
        ]),
      ),
      const SizedBox(height: 10),
      for (var r = 0; r * 3 < small.length; r++)
        Row(children: [
          for (final (label, icon, go) in small.skip(r * 3).take(3))
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.pop(context, go),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Column(children: [
                    Icon(icon, size: 26, color: dc.primary),
                    const SizedBox(height: 7),
                    Text(label, style: context.t.smallStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ]),
                ),
              ),
            ),
          for (var i = small.length; i < (r + 1) * 3; i++) const Spacer(),
        ]),
    ]);
  }
}
