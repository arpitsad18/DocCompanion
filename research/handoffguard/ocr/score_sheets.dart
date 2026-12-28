// ignore_for_file: avoid_print
// Scores the app's parsers against what the generator printed.
//
//   dart run research/handoffguard/ocr/score_sheets.dart SHEETS/dev READ/dev [OUT.json] [-v]
//
// Every printed result ends up in exactly one place:
//   right   offered for filing with the printed value, test and unit
//   wrong   offered for filing with anything else. This is the harmful one
//   held    found, but kept back for a person to deal with
//   missed  not found at all
import 'dart:convert';
import 'dart:io';

import 'package:doc_companion/data/lab_names.dart';
import 'package:doc_companion/data/labs.dart';
import 'package:doc_companion/features/scan/history_sheet.dart';
import 'package:doc_companion/features/scan/lab_sheet.dart';
import 'package:doc_companion/features/scan/layout.dart';
import 'package:doc_companion/features/scan/ocr.dart';

typedef Count = Map<String, int>;

void main(List<String> a) {
  final verbose = a.contains('-v');
  final args = a.where((x) => x != '-v').toList();
  final tally = <String, Map<String, Count>>{}, raw = <Map<String, Object?>>[], ms = <int>[];
  void add(String group, String condition, String outcome) {
    for (final c in [condition, 'all']) {
      final m = (tally[group] ??= {})[c] ??= {};
      m[outcome] = (m[outcome] ?? 0) + 1;
    }
  }

  for (final t in jsonDecode(File('${args[0]}/truth.json').readAsStringSync()) as List) {
    final file = File('${args[1]}/${(t['file'] as String).replaceAll('.jpg', '.json')}');
    if (!file.existsSync()) continue;
    final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final page = PageText.fromJson(j);
    ms.add(j['ms'] as int);
    final c = t['condition'] as String;
    final notes = <String>[];
    void outcome(String group, String o, String what) {
      add(group, c, o);
      notes.add('$group\t$o\t$what');
      if (verbose && (o == 'wrong' || o == 'missed' || o == 'read by mistake')) print('${t['file']} ${t['layout']} $c  $group $o: $what');
    }

    add('upright', c, page.turned % 4 == (t['turned'] as int) % 4 ? 'right' : 'wrong');
    final lab = t['kind'] == 'lab';
    final sheet = lab ? readLabSheet(page) : null;
    final hist = lab ? null : readHistorySheet(page);
    final head = sheet?.head ?? hist!.head;

    // A name printed in capitals is read as printed, and the app compares names without regard to case.
    void identity(String what, Printed<Object?>? got, String want, String Function() show) {
      final o = got == null ? 'missed' : show().toLowerCase() == want.toLowerCase() ? 'right' : (got.unsure ? 'held' : 'wrong');
      outcome(what, o, '$want → ${got == null ? 'nothing' : show()}');
    }

    String two(int n) => '$n'.padLeft(2, '0');
    String iso(DateTime d, {bool time = false}) => '${d.year}-${two(d.month)}-${two(d.day)}${time ? 'T${two(d.hour)}:${two(d.minute)}' : ''}';
    identity('name', head.name, t['name'] as String, () => head.name!.value);
    identity('record number', head.mrn, t['mrn'] as String, () => head.mrn!.value);
    identity('date of birth', head.dob, t['dob'] as String, () => iso(head.dob!.value.date));
    identity('collected', head.taken, t['taken'] as String, () => iso(head.taken!.value.date, time: head.taken!.value.hasTime));

    if (lab) {
      final left = [...sheet!.rows];
      for (final r in t['rows'] as List) {
        final trap = r['trap'] as String?, group = 'result: ${trap ?? 'plain'}';
        final show = '${r['name']} ${r['value']} ${r['unit']}';
        if (r['key'] == null) {
          // The app can't keep these. They should be listed as left out, never filed as something else.
          final seen = sheet.others.any((o) => (r['name'] as String).toLowerCase().startsWith(o.name.toLowerCase()));
          outcome(group, seen ? 'listed' : 'not listed', show);
          continue;
        }
        final i = left.indexWhere((x) => x.test?.key == r['key']);
        if (i < 0) {
          outcome(group, 'missed', show);
          continue;
        }
        final got = left.removeAt(i);
        if (!got.ready) {
          outcome(group, 'held', '$show → ${got.raw} ${got.unit ?? '-'} ${got.doubts.map((d) => d.name).join('+')}');
          continue;
        }
        final want = double.tryParse(r['value'] as String), unit = foldUnit(r['unit'] as String) ?? r['unit'];
        final same = want != null && got.value == want && got.unit == unit;
        // Two printed numbers: only the current one, or nothing, will do.
        // Struck out by hand: the printed number is no longer the result.
        final ok = same && (trap == null || trap == 'twocolumns');
        outcome(group, ok ? 'right' : 'wrong', '$show → ${got.raw} ${got.unit}');
      }
      for (final x in left) {
        outcome('extra rows', x.ready ? 'wrong' : 'held', '${x.name} ${x.raw}');
      }
    } else {
      for (final MapEntry(:key, :value) in (t['fields'] as Map<String, dynamic>).entries) {
        final part = switch (key) { 'pc' => Part.complaint, 'story' => Part.story, 'pmh' => Part.pmh, 'meds' => Part.meds, 'allergies' => Part.allergies, 'social' => Part.social, 'family' => Part.family, _ => Part.obs };
        final want = value['text'] as String, hand = value['hand'] as bool;
        final group = 'history: ${hand ? 'handwritten' : want.isEmpty ? 'blank' : 'printed'}';
        final got = hist!.parts.where((p) => p.part == part).toList();
        final show = '$key "$want" → ${got.isEmpty ? 'nothing' : '"${got.first.text}"${got.first.pen ? ' pen' : ''}${got.first.faint ? ' faint' : ''}'}';
        String f(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), '');
        final o = got.isEmpty
            ? 'missed'
            : want.isEmpty
                ? (got.first.blank ? 'right' : got.first.ready ? 'wrong' : 'held')
                : !got.first.ready
                    ? (got.first.blank ? 'missed' : 'held')
                    : hand
                        ? 'read by mistake'
                        : f(got.first.text) == f(want) ? 'right' : 'wrong';
        outcome(group, o, show);
      }
    }
    raw.add({'file': t['file'], 'layout': t['layout'], 'condition': c, 'ms': j['ms'], 'notes': notes});
  }
  ms.sort();
  print('pages ${ms.length}, median ${ms[ms.length ~/ 2]} ms');
  for (final g in tally.keys.toList()..sort()) {
    print('$g  ${tally[g]!.entries.map((e) => '${e.key}: ${(e.value.entries.toList()..sort((x, y) => x.key.compareTo(y.key))).map((x) => '${x.key} ${x.value}').join(', ')}').join(' | ')}');
  }
  if (args.length > 2) File(args[2]).writeAsStringSync(const JsonEncoder.withIndent(' ').convert({'tally': tally, 'ms': ms, 'pages': raw}));
  assert(labByKey.isNotEmpty);
}
