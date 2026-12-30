import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/db.dart';
import '../features/voice/speech_packs.dart';
import 'keys.dart';
import 'vault.dart';

/// Everything that exists only while the vault is open.
class Session {
  Session({required this.db, required this.vault, required this.key, required this.keys, required this.root})
      : settings = Settings(db);

  final Db db;
  final Vault vault;
  final Uint8List key;
  final KeyManager keys;
  final Directory root;
  final Settings settings;
  late final SpeechStore speech = SpeechStore(root);

  static Future<Session> open(KeyManager keys, Uint8List key, {Directory? root}) async {
    final r = root ?? await appRoot();
    return Session(db: await Db.open(r, key), vault: await Vault.open(r, key), key: key, keys: keys, root: r);
  }

  static Future<Directory> appRoot() async {
    final d = Directory(p.join((await getApplicationSupportDirectory()).path, 'dc'));
    await d.create(recursive: true);
    return d;
  }

  /// Decrypted scratch space for the share sheet and audio player. Emptied at
  /// every launch, lock and after use.
  static Future<Directory> scratch() async {
    final d = Directory(p.join((await getTemporaryDirectory()).path, 'dc_scratch'));
    await d.create(recursive: true);
    return d;
  }

  static Future<void> clearScratch() async {
    try {
      final d = await scratch();
      if (await d.exists()) await d.delete(recursive: true);
    } on FileSystemException {
      // In use or already gone; the next launch clears it.
    }
  }

  void close() => db.close();

  static Session of(BuildContext context) => context.getInheritedWidgetOfExactType<SessionScope>()!.session;
}

class SessionScope extends InheritedWidget {
  const SessionScope({super.key, required this.session, required super.child});
  final Session session;
  @override
  bool updateShouldNotify(SessionScope old) => old.session != session;
}

extension SessionContext on BuildContext {
  Session get session => Session.of(this);
  Db get db => Session.of(this).db;
}

/// Preferences, stored in the encrypted database.
class Settings extends ChangeNotifier {
  Settings(this._db);
  final Db _db;

  String _s(String k, [String d = '']) => _db.kv('set.$k') ?? d;
  void _w(String k, Object? v) {
    _db.setKv('set.$k', v?.toString());
    notifyListeners();
  }

  String get name => _s('name');
  set name(String v) => _w('name', v);
  String get grade => _s('grade');
  set grade(String v) => _w('grade', v);
  String get hospital => _s('hospital');
  set hospital(String v) => _w('hospital', v);
  String get registration => _s('registration');
  set registration(String v) => _w('registration', v);

  ThemeMode get theme => ThemeMode.values.byName(_s('theme', 'system'));
  set theme(ThemeMode v) => _w('theme', v.name);

  /// Seconds away before the vault locks.
  int get lockAfter => int.parse(_s('lockAfter', '60'));
  set lockAfter(int v) => _w('lockAfter', v);

  bool get blockScreenshots => _s('secure', '1') == '1';
  set blockScreenshots(bool v) => _w('secure', v ? '1' : '0');

  /// SI (mmol/L, μmol/L, g/L) or conventional (mg/dL, g/dL) units.
  bool get si => _s('si', '0') == '1';
  set si(bool v) => _w('si', v ? '1' : '0');

  bool get reminderDetail => _s('reminderDetail', '0') == '1';
  set reminderDetail(bool v) => _w('reminderDetail', v ? '1' : '0');

  double get cmeTarget => double.parse(_s('cmeTarget', '50'));
  set cmeTarget(double v) => _w('cmeTarget', v);

  DateTime? get lastBackup {
    final v = int.tryParse(_s('lastBackup'));
    return v == null ? null : DateTime.fromMillisecondsSinceEpoch(v);
  }

  set lastBackup(DateTime? v) => _w('lastBackup', v?.millisecondsSinceEpoch);

  /// Hours after which a plan or severity counts as out of date at handover.
  int get staleHours => int.parse(_s('staleHours', '24'));
  set staleHours(int v) => _w('staleHours', v);
  Duration get stale => Duration(hours: staleHours);

  /// Your name on a job. Without one, "Me".
  String get me => name.trim().isEmpty ? 'Me' : name.trim();

  /// "Me" was written before a name was set, and still means you.
  bool isMe(String? owner) => owner != null && (owner == me || owner == 'Me');

  String get speechPack => _s('speechPack', 'base.en');
  set speechPack(String v) => _w('speechPack', v);

  List<String> list(String k) => ((jsonDecode(_s(k, '[]'))) as List).cast<String>();
  void setList(String k, List<String> v) => _w(k, jsonEncode(v));

  bool isFavourite(String id) => list('favourites').contains(id);
  void toggleFavourite(String id) {
    final l = list('favourites');
    l.contains(id) ? l.remove(id) : l.insert(0, id);
    setList('favourites', l);
  }

  void touchRecent(String id) {
    final l = list('recents')..remove(id);
    setList('recents', [id, ...l].take(8).toList());
  }
}
