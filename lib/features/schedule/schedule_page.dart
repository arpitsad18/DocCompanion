import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/ui.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../work/tiles.dart';
import 'event_form.dart';

/// Events that touch [day], including a night shift that started yesterday.
List<Event> eventsOn(Db db, DateTime day) {
  final a = dayOf(day), b = DateTime(a.year, a.month, a.day + 1);
  return [for (final r in db.all('SELECT * FROM events WHERE starts < ? AND ends > ? ORDER BY starts', [b, a])) Event(r)];
}

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key, this.day});
  final DateTime? day;

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  late DateTime _day = dayOf(widget.day ?? DateTime.now());
  late DateTime _month = DateTime(_day.year, _day.month);

  void _go(int months) => setState(() => _month = DateTime(_month.year, _month.month + months));

  @override
  Widget build(BuildContext context) {
    final first = _month.subtract(Duration(days: _month.weekday - 1));
    final weeks = ((_month.weekday - 1 + DateTime(_month.year, _month.month + 1, 0).day) / 7).ceil();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Schedule'),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              _day = dayOf(DateTime.now());
              _month = DateTime(_day.year, _day.month);
            }),
            child: const Text('Today'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => editEvent(context, day: _day),
        icon: const Icon(Icons.add),
        label: const Text('Event'),
      ),
      body: Live(
        db: context.db,
        tables: const {'events', 'patients'},
        query: (db) => (
          month: [
            for (final r in db.all('SELECT * FROM events WHERE starts < ? AND ends > ? ORDER BY starts',
                [DateTime(first.year, first.month, first.day + weeks * 7), first]))
              Event(r)
          ],
          day: eventsOn(db, _day),
        ),
        builder: (context, v) => PageList(bottom: 100, children: [
          Row(children: [
            Expanded(child: Text(DateFormat('MMMM y').format(_month), style: context.t.title)),
            IconButton(tooltip: 'Previous month', icon: const Icon(Icons.chevron_left), onPressed: () => _go(-1)),
            IconButton(tooltip: 'Next month', icon: const Icon(Icons.chevron_right), onPressed: () => _go(1)),
          ]),
          const SizedBox(height: 6),
          GestureDetector(
            onHorizontalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0).abs() > 200) _go(d.primaryVelocity! < 0 ? 1 : -1);
            },
            child: Column(children: [
              Row(children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Center(child: Text(DateFormat.E().format(DateTime(2024, 1, 1 + i)), style: context.t.micro.copyWith(color: context.dc.ink2))),
                  ),
              ]),
              const SizedBox(height: 4),
              for (var w = 0; w < weeks; w++)
                Row(children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(child: _cell(context, DateTime(first.year, first.month, first.day + w * 7 + i), v.month)),
                ]),
            ]),
          ),
          SectionTitle(fmtDay(_day), top: 18),
          if (v.day.isEmpty)
            EmptyState(
              icon: Icons.event_available_outlined,
              title: 'Nothing booked',
              body: 'Clinics, shifts, meetings and follow-ups appear here and on the Today page.',
              action: 'Add an event',
              onAction: () => editEvent(context, day: _day),
            )
          else
            RowGroup(children: [for (final e in v.day) EventTile(e)]),
        ]),
      ),
    );
  }

  Widget _cell(BuildContext context, DateTime d, List<Event> month) {
    final next = DateTime(d.year, d.month, d.day + 1);
    final here = month.where((e) => e.starts.isBefore(next) && e.ends.isAfter(d)).toList();
    return DayCell(
      day: d,
      colors: [for (final e in here.take(3)) e.kind.color],
      count: here.length,
      selected: d == _day,
      faded: d.month != _month.month,
      onTap: () => setState(() => _day = d),
    );
  }
}

class DayCell extends StatelessWidget {
  const DayCell({super.key, required this.day, required this.colors, required this.count, required this.selected, required this.onTap, this.faded = false, this.height = 50});
  final DateTime day;
  final List<Color> colors;
  final int count;
  final bool selected, faded;
  final VoidCallback onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    final today = day == dayOf(DateTime.now());
    final dc = context.dc;
    return Semantics(
      button: true,
      selected: selected,
      label: '${DateFormat('EEEE d MMMM').format(day)}, ${count == 0 ? 'nothing booked' : count == 1 ? '1 event' : '$count events'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: height,
          margin: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: selected ? dc.primary : null,
            border: today && !selected ? Border.all(color: dc.primary, width: 1.5) : null,
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('${day.day}',
                style: context.t.mono(15, weight: today || selected ? 700 : 450, color: selected ? dc.onPrimary : (faded ? dc.ink2.withValues(alpha: .55) : dc.ink))),
            const SizedBox(height: 3),
            SizedBox(
              height: 6,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final c in colors)
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(color: selected ? dc.onPrimary : c, shape: BoxShape.circle),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
