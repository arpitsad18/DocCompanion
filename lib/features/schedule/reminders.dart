import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:home_widget/home_widget.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/session.dart';
import '../../data/db.dart';
import '../../data/models.dart';

/// What leaves the encrypted store: scheduled notifications and the home
/// screen widget. Both are readable outside the app, so by default they carry
/// a kind, a time and a count, and never a name or free text.
abstract final class Reminders {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static StreamSubscription<String>? _sub;
  static Timer? _debounce;

  /// Syncs now and after every change to the diary or job list.
  static Future<void> start(Session s) async {
    await stop();
    _sub = s.db.changes.where(const {'events', 'tasks', 'kv'}.contains).listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 700), () => sync(s));
    });
    await sync(s);
  }

  static Future<void> stop() async {
    _debounce?.cancel();
    await _sub?.cancel();
    _sub = null;
  }

  static bool get _supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS) && !Platform.environment.containsKey('FLUTTER_TEST');

  static Future<void> _init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier));
    } catch (_) {
      // Unknown zone name: fall back to an offset match so times stay right.
      final off = DateTime.now().timeZoneOffset;
      final m = tz.timeZoneDatabase.locations.values.where((l) => l.currentTimeZone.offset == off);
      if (m.isNotEmpty) tz.setLocalLocation(m.first);
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ),
    );
    _ready = true;
  }

  /// Asks for permission the first time a reminder is set, not at launch.
  static Future<bool> askPermission() async {
    if (!_supported) return false;
    await _init();
    if (Platform.isAndroid) {
      final a = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()!;
      final ok = await a.requestNotificationsPermission() ?? false;
      if (ok && !(await a.canScheduleExactNotifications() ?? true)) await a.requestExactAlarmsPermission();
      return ok;
    }
    return await _plugin
            .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, badge: true, sound: true) ??
        false;
  }

  /// Everything due from now on, soonest first. Pure, so it can be tested.
  static List<({DateTime at, String title, String body})> plan(Db db, {required bool detail, required DateTime now}) {
    final out = <({DateTime at, String title, String body})>[];
    for (final r in db.all('SELECT * FROM events WHERE remind_min IS NOT NULL AND starts > ?', [now])) {
      final e = Event(r);
      final at = e.starts.subtract(Duration(minutes: e.remindMin!));
      if (at.isBefore(now)) continue;
      out.add((
        at: at,
        title: detail ? e.title : e.kind.label,
        body: ['${fmtDay(e.starts, now: at)} at ${fmtTime(e.starts)}', if (detail && e.location != null) e.location!].join(', '),
      ));
    }
    for (final r in db.all('SELECT * FROM tasks WHERE done IS NULL AND due > ?', [now])) {
      final t = Task(r);
      out.add((at: t.due!, title: detail ? t.title : 'Job due', body: t.urgent ? 'Marked urgent' : 'Open DocCompanion to see it'));
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out.take(60).toList(); // iOS keeps at most 64
  }

  static Future<void> sync(Session s) async {
    if (!_supported) return;
    try {
      await _init();
      final now = DateTime.now();
      final items = plan(s.db, detail: s.settings.reminderDetail, now: now);
      await _plugin.cancelAllPendingNotifications();
      if (items.isNotEmpty) {
        final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        final exact = await android?.canScheduleExactNotifications() ?? true;
        for (final (i, n) in items.indexed) {
          await _plugin.zonedSchedule(
            id: i + 1,
            title: n.title,
            body: n.body,
            scheduledDate: tz.TZDateTime.from(n.at, tz.local),
            androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails('reminders', 'Reminders',
                  channelDescription: 'Diary events and jobs', importance: Importance.high, priority: Priority.high, visibility: NotificationVisibility.private),
              iOS: DarwinNotificationDetails(),
            ),
          );
        }
      }
      await _widget(s, now);
    } on PlatformException catch (e) {
      debugPrint('Reminders not scheduled: ${e.code}');
    }
  }

  static Future<void> _widget(Session s, DateTime now) async {
    final next = s.db.one('SELECT * FROM events WHERE starts > ? ORDER BY starts LIMIT 1', [now]);
    final jobs = s.db.count('SELECT count(*) FROM tasks WHERE done IS NULL');
    final e = next == null ? null : Event(next);
    await HomeWidget.saveWidgetData('next_at', e?.starts.millisecondsSinceEpoch.toString());
    await HomeWidget.saveWidgetData('next_kind', e?.kind.label);
    await HomeWidget.saveWidgetData('jobs', jobs.toString());
    await HomeWidget.updateWidget(qualifiedAndroidName: 'com.doccompanion.app.QuickWidget');
  }

  /// After "Erase everything".
  static Future<void> clear() async {
    await stop();
    if (!_supported) return;
    await _init();
    await _plugin.cancelAll();
    for (final k in ['next_at', 'next_kind', 'jobs']) {
      await HomeWidget.saveWidgetData<String>(k, null);
    }
    await HomeWidget.updateWidget(qualifiedAndroidName: 'com.doccompanion.app.QuickWidget');
  }
}
