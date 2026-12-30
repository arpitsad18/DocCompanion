import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../core/crypto.dart';

typedef Rec = Map<String, Object?>;

/// The encrypted record store (SQLite3 Multiple Ciphers, ChaCha20-Poly1305 per
/// page). Queries are synchronous: the data set is one clinician's, so reads
/// take well under a frame and the UI never shows a spinner for local data.
class Db {
  Db._(this._db);

  final Database _db;
  final _changes = StreamController<String>.broadcast(sync: true);

  /// Emits the name of each table that changed.
  Stream<String> get changes => _changes.stream;

  static Future<Db> open(Directory root, Uint8List dataKey) async {
    final key = await subkey(dataKey, 'dc/db');
    return openAt(p.join(root.path, 'records.db'), key);
  }

  static Db openAt(String path, List<int> key) {
    final db = sqlite3.open(path);
    try {
      db.execute("PRAGMA cipher='chacha20'");
      db.execute("PRAGMA hexkey='${hex(key)}'");
      db.select('SELECT count(*) FROM sqlite_master'); // throws on a wrong key
      db.execute('PRAGMA journal_mode=WAL');
      db.execute('PRAGMA synchronous=FULL');
      db.execute('PRAGMA secure_delete=ON');
      db.execute('PRAGMA temp_store=MEMORY');
      _migrate(db);
    } catch (_) {
      db.close();
      rethrow;
    }
    return Db._(db);
  }

  @visibleForTesting
  static const migrations = <String>[
    '''
    CREATE TABLE patients(id TEXT PRIMARY KEY, name TEXT NOT NULL, mrn TEXT, dob TEXT, age TEXT, sex TEXT,
      ward TEXT, bed TEXT, phone TEXT, diagnosis TEXT, problems TEXT, allergies TEXT, meds TEXT, plan TEXT,
      status TEXT NOT NULL DEFAULT 'inpatient', severity TEXT NOT NULL DEFAULT 'stable', created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE TABLE media(id TEXT PRIMARY KEY, patient_id TEXT, category TEXT NOT NULL, title TEXT, note TEXT, site TEXT,
      taken INTEGER NOT NULL, width INTEGER, height INTEGER, bytes INTEGER, consent INTEGER NOT NULL DEFAULT 0,
      starred INTEGER NOT NULL DEFAULT 0, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE INDEX media_patient ON media(patient_id, taken);
    CREATE INDEX media_category ON media(category, taken);
    CREATE TABLE recordings(id TEXT PRIMARY KEY, patient_id TEXT, title TEXT, kind TEXT NOT NULL, started INTEGER NOT NULL,
      duration_ms INTEGER NOT NULL DEFAULT 0, state TEXT NOT NULL, consent INTEGER NOT NULL DEFAULT 0, transcript TEXT,
      speakers TEXT, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE TABLE notes(id TEXT PRIMARY KEY, patient_id TEXT, title TEXT, body TEXT, kind TEXT NOT NULL, pinned INTEGER NOT NULL DEFAULT 0,
      created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE TABLE histories(id TEXT PRIMARY KEY, patient_id TEXT, template TEXT NOT NULL, title TEXT, data TEXT NOT NULL,
      created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE TABLE labs(id TEXT PRIMARY KEY, patient_id TEXT NOT NULL, test TEXT NOT NULL, value REAL NOT NULL, taken INTEGER NOT NULL,
      created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE INDEX labs_patient ON labs(patient_id, test, taken);
    CREATE TABLE events(id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL, starts INTEGER NOT NULL, ends INTEGER NOT NULL,
      location TEXT, notes TEXT, patient_id TEXT, remind_min INTEGER, alarm_id INTEGER, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE INDEX events_starts ON events(starts);
    CREATE TABLE tasks(id TEXT PRIMARY KEY, title TEXT NOT NULL, patient_id TEXT, due INTEGER, urgent INTEGER NOT NULL DEFAULT 0,
      done INTEGER, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE TABLE consults(id TEXT PRIMARY KEY, patient_id TEXT, direction TEXT NOT NULL, specialty TEXT, contact TEXT, urgency TEXT NOT NULL,
      question TEXT, background TEXT, response TEXT, status TEXT NOT NULL, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE TABLE cme(id TEXT PRIMARY KEY, title TEXT NOT NULL, provider TEXT, kind TEXT NOT NULL, credits REAL NOT NULL, date INTEGER NOT NULL,
      notes TEXT, media_id TEXT, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE TABLE logbook(id TEXT PRIMARY KEY, procedure TEXT NOT NULL, role TEXT NOT NULL, date INTEGER NOT NULL, specialty TEXT,
      supervisor TEXT, reference TEXT, notes TEXT, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE TABLE sheets(id TEXT PRIMARY KEY, title TEXT NOT NULL, body TEXT, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE TABLE articles(id TEXT PRIMARY KEY, data TEXT NOT NULL, note TEXT, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE TABLE kv(id TEXT PRIMARY KEY, value TEXT, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    ''',
    // The ward list and handover. Every new column may be null, and null means
    // "not known", so older rows and older backups say so instead of guessing.
    '''
    ALTER TABLE patients ADD COLUMN diagnosis_at INTEGER;
    ALTER TABLE patients ADD COLUMN plan_at INTEGER;
    ALTER TABLE patients ADD COLUMN severity_at INTEGER;
    ALTER TABLE patients ADD COLUMN allergies_at INTEGER;
    ALTER TABLE tasks ADD COLUMN owner TEXT;
    ALTER TABLE tasks ADD COLUMN ack INTEGER;
    ALTER TABLE tasks ADD COLUMN test TEXT;
    ALTER TABLE tasks ADD COLUMN state TEXT;
    ALTER TABLE tasks ADD COLUMN state_at INTEGER;
    ALTER TABLE tasks ADD COLUMN reason TEXT;
    ALTER TABLE labs ADD COLUMN source TEXT;
    ALTER TABLE histories ADD COLUMN source TEXT;
    CREATE TABLE handovers(id TEXT PRIMARY KEY, giver TEXT, receiver TEXT, status TEXT NOT NULL, given INTEGER, accepted INTEGER,
      note TEXT, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE TABLE handover_items(id TEXT PRIMARY KEY, handover_id TEXT NOT NULL, patient_id TEXT NOT NULL, data TEXT NOT NULL,
      confirmed INTEGER, accepted INTEGER, readback TEXT, created INTEGER NOT NULL, updated INTEGER NOT NULL);
    CREATE INDEX handover_items_handover ON handover_items(handover_id);
    CREATE INDEX tasks_patient ON tasks(patient_id, done);
    ''',
  ];

  static void _migrate(Database db) {
    for (var v = db.userVersion; v < migrations.length; v++) {
      db.execute('BEGIN');
      try {
        db.execute(migrations[v]);
        db.userVersion = v + 1;
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    }
  }

  /// Every table a backup carries.
  static const tables = [
    'patients', 'media', 'recordings', 'notes', 'histories', 'labs', 'events', //
    'tasks', 'consults', 'cme', 'logbook', 'sheets', 'articles', 'kv', 'handovers', 'handover_items',
  ];

  /// Patient fields whose last review matters at handover.
  static const reviewed = ['diagnosis', 'plan', 'severity', 'allergies'];

  List<Rec> all(String sql, [List<Object?> args = const []]) =>
      [for (final r in _db.select(sql, _args(args))) Map<String, Object?>.of(r)];

  Rec? one(String sql, [List<Object?> args = const []]) {
    final r = all(sql, args);
    return r.isEmpty ? null : r.first;
  }

  int count(String sql, [List<Object?> args = const []]) => (_db.select(sql, _args(args)).first.values.first as num).toInt();

  Rec? byId(String table, String? id) => id == null ? null : one('SELECT * FROM $table WHERE id = ?', [id]);

  /// Inserts or updates by id, stamping `created`/`updated`. Returns the id.
  String put(String table, Rec values) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = values['id'] as String? ?? newId();
    final row = {...values, 'id': id, 'updated': now};
    final old = values['id'] == null ? null : byId(table, id);
    if (table == 'patients') _stamp(row, old, now);
    if (old != null) {
      row.remove('created');
      final cols = row.keys.where((k) => k != 'id').toList();
      _db.execute(
        'UPDATE $table SET ${cols.map((c) => '$c = ?').join(', ')} WHERE id = ?',
        [for (final c in cols) _sql(row[c]), id],
      );
    } else {
      row['created'] ??= now;
      final cols = row.keys.toList();
      _db.execute(
        'INSERT INTO $table(${cols.join(', ')}) VALUES(${List.filled(cols.length, '?').join(', ')})',
        [for (final c in cols) _sql(row[c])],
      );
    }
    _changes.add(table);
    return id;
  }

  /// A field that changed was looked at just now. One saved unchanged was not:
  /// opening the form to fix a bed number doesn't make yesterday's plan today's.
  static void _stamp(Rec row, Rec? old, int now) {
    for (final f in reviewed) {
      if (!row.containsKey(f)) continue;
      final v = _sql(row[f]);
      if (v != old?[f]) row['${f}_at'] = v == null ? null : now;
    }
  }

  /// Writes a row exactly as given: used when restoring a backup.
  void restoreRow(String table, Rec row) {
    final known = _columns(table);
    final cols = row.keys.where(known.contains).toList();
    _db.execute(
      'INSERT OR REPLACE INTO $table(${cols.join(', ')}) VALUES(${List.filled(cols.length, '?').join(', ')})',
      [for (final c in cols) row[c]],
    );
  }

  final _columnCache = <String, Set<String>>{};
  Set<String> _columns(String table) => _columnCache[table] ??= {
        for (final r in _db.select('PRAGMA table_info($table)')) r['name'] as String,
      };

  void delete(String table, String id) {
    _db.execute('DELETE FROM $table WHERE id = ?', [id]);
    _changes.add(table);
  }

  void run(String sql, List<Object?> args, {required String table}) {
    _db.execute(sql, _args(args));
    _changes.add(table);
  }

  T transaction<T>(T Function() body) {
    _db.execute('BEGIN');
    try {
      final r = body();
      _db.execute('COMMIT');
      return r;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void notifyAll() => tables.forEach(_changes.add);

  String? kv(String key) => one('SELECT value FROM kv WHERE id = ?', [key])?['value'] as String?;
  void setKv(String key, String? value) => put('kv', {'id': key, 'value': value});

  static List<Object?> _args(List<Object?> a) => [for (final v in a) v is DateTime ? v.millisecondsSinceEpoch : v];

  static Object? _sql(Object? v) => switch (v) {
        bool b => b ? 1 : 0,
        DateTime d => d.millisecondsSinceEpoch,
        String s when s.trim().isEmpty => null,
        _ => v,
      };

  void close() {
    _changes.close();
    _db.close();
  }
}

/// Rebuilds with a fresh [query] whenever one of [tables] changes.
class Live<T> extends StatefulWidget {
  const Live({super.key, required this.db, required this.tables, required this.query, required this.builder});

  final Db db;
  final Set<String> tables;
  final T Function(Db db) query;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<Live<T>> createState() => _LiveState<T>();
}

class _LiveState<T> extends State<Live<T>> {
  late StreamSubscription<String> _sub;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _sub = widget.db.changes.where(widget.tables.contains).listen((_) {
      if (_scheduled) return; // coalesce bursts of writes into one rebuild
      _scheduled = true;
      scheduleMicrotask(() {
        _scheduled = false;
        if (mounted) setState(() {});
      });
    });
  }

  @override
  void didUpdateWidget(Live<T> old) {
    super.didUpdateWidget(old);
    if (old.db != widget.db) {
      _sub.cancel();
      _listen();
    }
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, widget.query(widget.db));
}
