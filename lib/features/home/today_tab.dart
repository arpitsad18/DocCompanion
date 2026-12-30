import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../media/camera_page.dart';
import '../media/sort_page.dart';
import '../media/vault_image.dart';
import '../patients/patient_forms.dart';
import '../patients/patient_page.dart';
import '../schedule/event_form.dart';
import '../schedule/schedule_page.dart';
import '../settings/sample_data.dart';
import '../settings/settings_page.dart';
import '../tools/tools.dart';
import '../work/cme_page.dart';
import '../work/handover_page.dart';
import '../work/tasks_page.dart';
import '../work/tiles.dart';
import 'search_page.dart';
import 'shell.dart';

/// Cards on Today. The user picks which, and in what order.
enum TodayCard {
  agenda('Schedule'),
  jobs('Jobs'),
  watch('Patients to watch'),
  tools('Pinned tools'),
  consults('Consults waiting'),
  unsorted('Pictures without a patient'),
  cme('CME progress');

  const TodayCard(this.label);
  final String label;

  static List<TodayCard> chosen(Settings s) {
    final l = s.list('today');
    return l.isEmpty ? values : [for (final n in l) ?values.where((v) => v.name == n).firstOrNull];
  }
}

class TodayTab extends StatefulWidget {
  const TodayTab({super.key});
  @override
  State<TodayTab> createState() => _TodayTabState();
}

typedef _Data = ({List<Event> week, List<Task> jobs, List<Patient> watch, List<Consult> consults, List<Media> loose, double cme, bool empty});

class _TodayTabState extends State<TodayTab> {
  DateTime _day = dayOf(DateTime.now());

  static _Data _load(Db db) {
    final t = dayOf(DateTime.now()), end = DateTime(t.year, t.month, t.day + 1);
    return (
      week: [for (final r in db.all('SELECT * FROM events WHERE starts < ? AND ends > ? ORDER BY starts', [DateTime(t.year, t.month, t.day + 7), t])) Event(r)],
      jobs: [for (final r in db.all('SELECT * FROM tasks WHERE done IS NULL ORDER BY urgent DESC, due IS NULL, due, created')) Task(r)]
          .where((x) => x.due == null || x.due!.isBefore(end))
          .toList(),
      watch: [for (final r in db.all("SELECT * FROM patients WHERE status = 'inpatient' AND severity != 'stable' ORDER BY severity, name")) Patient(r)],
      consults: [for (final r in db.all("SELECT * FROM consults WHERE status = 'open' ORDER BY created")) Consult(r)],
      loose: [for (final r in db.all('SELECT * FROM media WHERE patient_id IS NULL ORDER BY taken DESC')) Media(r)],
      cme: (db.one('SELECT coalesce(sum(credits), 0) s FROM cme WHERE date >= ?', [DateTime(t.year)])!['s'] as num).toDouble(),
      empty: db.count('SELECT (SELECT count(*) FROM patients) + (SELECT count(*) FROM media) + (SELECT count(*) FROM events) + (SELECT count(*) FROM tasks)') == 0,
    );
  }

  /// "2 events and 3 jobs. Ruth Sample is unstable."
  static String summary(_Data d) {
    final today = dayOf(DateTime.now()), next = DateTime(today.year, today.month, today.day + 1);
    final events = d.week.where((e) => e.starts.isBefore(next) && e.ends.isAfter(DateTime.now())).length;
    String n(int x, String one) => '$x $one${x == 1 ? '' : 's'}';
    final first = [if (events > 0) '${n(events, 'event')} ahead', if (d.jobs.isNotEmpty) '${n(d.jobs.length, 'job')} to do'].join(' and ');
    final sick = d.watch.where((p) => p.severity == Severity.unstable).toList();
    final second = switch (sick.length) { 0 => '', 1 => '${sick.first.name} is unstable.', final k => '$k patients are unstable.' };
    return [first.isEmpty ? 'Nothing booked and no jobs due.' : '$first.', second].where((s) => s.isNotEmpty).join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.session, dc = context.dc;
    return ListenableBuilder(
      listenable: s.settings,
      builder: (context, _) => Live(
        db: s.db,
        tables: const {'events', 'tasks', 'patients', 'consults', 'media', 'cme'},
        query: _load,
        builder: (context, d) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: dc.surface),
          child: CustomScrollView(slivers: [
            SliverAppBar(
              pinned: true,
              backgroundColor: dc.hero,
              foregroundColor: dc.onHero,
              surfaceTintColor: Colors.transparent,
              titleSpacing: 18,
              title: Text(DateFormat('EEEE d MMMM').format(DateTime.now()), style: context.t.heading.copyWith(color: dc.onHero)),
              actions: [
                IconButton(tooltip: 'Search everything', icon: const Icon(Icons.search), onPressed: () => push(context, const SearchPage())),
                IconButton(tooltip: 'Settings', icon: const Icon(Icons.tune), onPressed: () => push(context, const SettingsPage())),
                const SizedBox(width: 6),
              ],
            ),
            SliverToBoxAdapter(child: _hero(context, d)),
            SliverLayoutBuilder(builder: (context, c) {
              final side = c.crossAxisExtent > 760 ? (c.crossAxisExtent - 720) / 2 : 16.0;
              return SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 40),
                sliver: SliverList.list(children: [
                  if (d.empty) const _Start(),
                  for (final card in TodayCard.chosen(s.settings)) ..._card(context, card, d),
                  const SizedBox(height: 22),
                  Center(child: TextButton(onPressed: () => showDcSheet<void>(context, title: 'Cards on Today', children: const [_Arrange()]), child: const Text('Choose cards'))),
                ]),
              );
            }),
          ]),
        ),
      ),
    );
  }

  Widget _hero(BuildContext context, _Data d) {
    final dc = context.dc, t = context.t;
    final now = DateTime.now(), today = dayOf(now);
    return Container(
      decoration: BoxDecoration(color: dc.hero, borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26))),
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(summary(d), style: t.title.copyWith(color: dc.onHero, height: 1.3)),
            const SizedBox(height: 18),
            Row(children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: _HeroDay(
                    day: DateTime(today.year, today.month, today.day + i),
                    events: d.week,
                    selected: _day == DateTime(today.year, today.month, today.day + i),
                    onTap: (x) => setState(() => _day = x),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }

  List<Widget> _card(BuildContext context, TodayCard card, _Data d) {
    final s = context.session;
    switch (card) {
      case TodayCard.agenda:
        final next = DateTime(_day.year, _day.month, _day.day + 1);
        final l = d.week.where((e) => e.starts.isBefore(next) && e.ends.isAfter(_day)).toList();
        return [
          SectionTitle(_day == dayOf(DateTime.now()) ? 'Schedule' : fmtDay(_day), action: 'Calendar', onAction: () => push(context, SchedulePage(day: _day)), top: 20),
          if (l.isEmpty)
            Panel(
              onTap: () => editEvent(context, day: _day),
              child: Row(children: [
                Expanded(child: Text('Nothing booked', style: context.t.body.copyWith(color: context.dc.ink2))),
                Icon(Icons.add, color: context.dc.primary, size: 22),
              ]),
            )
          else
            RowGroup(children: [for (final e in l) EventTile(e)]),
        ];
      case TodayCard.jobs:
        if (d.jobs.isEmpty) return const [];
        return [
          SectionTitle('Jobs', action: d.jobs.length > 5 ? 'All ${d.jobs.length}' : 'All jobs', onAction: () => push(context, const TasksPage())),
          RowGroup(children: [for (final x in d.jobs.take(5)) TaskTile(x)]),
        ];
      case TodayCard.watch:
        if (d.watch.isEmpty) return const [];
        final l = [...d.watch]..sort((a, b) => b.severity.index.compareTo(a.severity.index));
        return [
          SectionTitle('Patients to watch', action: 'Handover', onAction: () => push(context, const HandoverPage())),
          RowGroup(children: [
            for (final p in l)
              RowItem(
                title: p.name,
                subtitle: [p.place, ?p.diagnosis].where((x) => x.isNotEmpty).join('\n'),
                leading: PatientBadge(p),
                trailing: Pill(p.severity.label, color: severityColor(context, p.severity)),
                onTap: () => push(context, PatientPage(id: p.id)),
              ),
          ]),
        ];
      case TodayCard.tools:
        return [
          SectionTitle('Tools', action: 'All', onAction: () => Shell.maybeOf(context)?.go(3)),
          GridView.extent(
            maxCrossAxisExtent: 230,
            mainAxisExtent: 18 + MediaQuery.textScalerOf(context).scale(42),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            children: [for (final t in quickTools(s.settings)) _ToolCard(t)],
          ),
        ];
      case TodayCard.consults:
        if (d.consults.isEmpty) return const [];
        return [
          SectionTitle('Consults waiting', action: 'All', onAction: () => push(context, const ConsultsPage())),
          RowGroup(children: [for (final c in d.consults.take(4)) ConsultTile(c)]),
        ];
      case TodayCard.unsorted:
        if (d.loose.isEmpty) return const [];
        return [
          SectionTitle('No patient yet',
              action: 'Sort ${d.loose.length}',
              onAction: () => push(context, SortPage(shots: [for (final m in d.loose) (id: m.id, suggestions: [m.category])], patientId: null))),
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: d.loose.length.clamp(0, 12),
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(width: 92, child: VaultThumb(d.loose[i])),
              ),
            ),
          ),
        ];
      case TodayCard.cme:
        if (d.cme == 0) return const [];
        return [
          SectionTitle('CME this year', action: 'Open', onAction: () => push(context, const CmePage())),
          CmeMeter(total: d.cme, target: s.settings.cmeTarget),
        ];
    }
  }
}

class _HeroDay extends StatelessWidget {
  const _HeroDay({required this.day, required this.events, required this.selected, required this.onTap});
  final DateTime day;
  final List<Event> events;
  final bool selected;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final dc = context.dc;
    final next = DateTime(day.year, day.month, day.day + 1);
    final n = events.where((e) => e.starts.isBefore(next) && e.ends.isAfter(day)).length;
    final fg = selected ? dc.hero : dc.onHero;
    return Semantics(
      button: true,
      selected: selected,
      label: '${DateFormat('EEEE d MMMM').format(day)}, ${n == 0 ? 'nothing booked' : n == 1 ? '1 event' : '$n events'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap(day);
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(vertical: 5),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(color: selected ? dc.onHero : null, borderRadius: BorderRadius.circular(13)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(DateFormat.E().format(day), style: context.t.micro.copyWith(color: selected ? dc.hero : dc.onHero2)),
            const SizedBox(height: 2),
            Text('${day.day}', style: context.t.mono(18, weight: 650, color: fg)),
            const SizedBox(height: 5),
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < n.clamp(0, 3); i++)
                Container(width: 5, height: 5, margin: const EdgeInsets.symmetric(horizontal: 1), decoration: BoxDecoration(color: selected ? dc.hero : dc.onHero2, shape: BoxShape.circle)),
              if (n == 0) const SizedBox(height: 5),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _ToolCard extends StatelessWidget {
  const _ToolCard(this.t);
  final ToolRef t;

  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        onTap: () => push(context, t.open()),
        child: Row(children: [
          Icon(t.icon, size: 21, color: context.dc.primary),
          const SizedBox(width: 11),
          Expanded(child: Text(t.title, style: context.t.smallStrong, maxLines: 2, overflow: TextOverflow.ellipsis)),
        ]),
      );
}

class _Start extends StatefulWidget {
  const _Start();
  @override
  State<_Start> createState() => _StartState();
}

class _StartState extends State<_Start> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle('Start here', top: 20),
        RowGroup(children: [
          RowItem(
            title: 'Take a clinical photo',
            subtitle: 'It goes straight into the vault, not your gallery',
            leading: const Icon(Icons.photo_camera_outlined),
            onTap: () => push(context, const CameraPage()),
          ),
          RowItem(title: 'Add a patient', subtitle: 'Initials are fine', leading: const Icon(Icons.person_add_alt), onTap: () => editPatient(context)),
          RowItem(
            title: _busy ? 'Adding sample patients…' : 'Look around with sample patients',
            subtitle: 'Four made-up patients. Remove them any time in Settings',
            leading: const Icon(Icons.science_outlined),
            onTap: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    await SampleData.add(context.session);
                    if (mounted) setState(() => _busy = false);
                  },
          ),
        ]),
      ]);
}

class _Arrange extends StatefulWidget {
  const _Arrange();
  @override
  State<_Arrange> createState() => _ArrangeState();
}

class _ArrangeState extends State<_Arrange> {
  late final _on = {...TodayCard.chosen(context.session.settings)};
  late final _order = [..._on, ...TodayCard.values.where((c) => !_on.contains(c))];

  void _save() => context.session.settings.setList('today', [for (final c in _order) if (_on.contains(c)) c.name]);

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Drag to reorder. Cards with nothing in them stay hidden.', style: context.t.small),
        const SizedBox(height: 8),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderItem: (a, b) => setState(() {
            _order.insert(b, _order.removeAt(a));
            _save();
          }),
          children: [
            for (final (i, c) in _order.indexed)
              Row(key: ValueKey(c), children: [
                ReorderableDragStartListener(index: i, child: Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.drag_indicator, color: context.dc.ink2))),
                Expanded(child: Text(c.label, style: context.t.bodyStrong)),
                Switch(
                  value: _on.contains(c),
                  onChanged: _on.contains(c) && _on.length == 1
                      ? null
                      : (v) => setState(() {
                            v ? _on.add(c) : _on.remove(c);
                            _save();
                          }),
                ),
              ]),
          ],
        ),
      ]);
}
