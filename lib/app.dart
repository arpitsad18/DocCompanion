import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/keys.dart';
import 'core/platform.dart';
import 'core/session.dart';
import 'core/ui.dart';
import 'features/home/shell.dart';
import 'features/lock/lock_screen.dart';
import 'features/lock/onboarding.dart';
import 'features/lock/pin_pages.dart';
import 'features/schedule/reminders.dart';
import 'features/voice/recorder.dart';

/// Owns the open/locked state of the vault. The session outlives a lock (so a
/// running recording and half-typed notes survive) but the UI is covered by an
/// opaque lock screen until the PIN, recovery code or biometrics check out.
class DocCompanionApp extends StatefulWidget {
  const DocCompanionApp({super.key, required this.keys, this.root, this.initialSession});
  final KeyManager keys;

  /// Overridden in tests.
  final Directory? root;
  final Session? initialSession;

  static DocCompanionAppState of(BuildContext context) => context.findAncestorStateOfType<DocCompanionAppState>()!;

  @override
  State<DocCompanionApp> createState() => DocCompanionAppState();
}

class DocCompanionAppState extends State<DocCompanionApp> with WidgetsBindingObserver {
  final navigator = GlobalKey<NavigatorState>();
  Session? _session;
  bool? _setUp;
  bool _locked = false;
  bool _shield = false;
  DateTime? _leftAt;
  DateTime _lastTouch = DateTime.now();
  Timer? _idle;
  String? _error;

  Session? get session => _session;
  bool get isLocked => _locked || _session == null;

  /// Flips whenever the vault opens or locks. Work that arrives from outside
  /// (widget taps) waits for it.
  final vaultOpen = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Native.secureScreen(true);
    _idle = Timer.periodic(const Duration(seconds: 10), (_) => _checkIdle());
    if (widget.initialSession != null) {
      _attach(widget.initialSession!);
      _setUp = true;
      vaultOpen.value = true;
    } else {
      _start();
    }
  }

  Future<void> _start() async {
    try {
      final v = await widget.keys.isSetUp;
      if (mounted) setState(() => _setUp = v);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _attach(Session s) {
    _session = s;
    s.settings.addListener(_settingsChanged);
    Native.secureScreen(s.settings.blockScreenshots);
  }

  void _settingsChanged() {
    Native.secureScreen(_session!.settings.blockScreenshots);
    setState(() {});
  }

  /// Called with the vault key after onboarding or any successful unlock.
  Future<void> open(Uint8List key, {bool recovered = false}) async {
    if (_session == null) {
      final s = await Session.open(widget.keys, key, root: widget.root);
      _attach(s);
      unawaited(VoiceRecorder.rescue(s));
      unawaited(Reminders.start(s));
    }
    _lastTouch = DateTime.now();
    _leftAt = null;
    setState(() {
      _setUp = true;
      _locked = false;
    });
    vaultOpen.value = true;
    if (recovered) {
      await WidgetsBinding.instance.endOfFrame;
      final c = navigator.currentContext;
      if (c != null && c.mounted) await setNewPin(c, title: 'Set a new PIN');
    }
  }

  void lock() {
    if (_session == null || _locked) return;
    FocusManager.instance.primaryFocus?.unfocus();
    Session.clearScratch();
    PaintingBinding.instance.imageCache.clear();
    vaultOpen.value = false;
    setState(() => _locked = true);
  }

  /// Destroys the keys first, so even a half-finished delete leaves nothing readable.
  Future<void> eraseEverything() async {
    final s = _session!;
    await widget.keys.destroy();
    await Reminders.stop();
    await Reminders.clear();
    await Session.clearScratch();
    s.settings.removeListener(_settingsChanged);
    navigator.currentState?.popUntil((r) => r.isFirst);
    vaultOpen.value = false;
    setState(() {
      _session = null;
      _setUp = null;
      _locked = false;
    });
    await WidgetsBinding.instance.endOfFrame;
    s.close();
    if (await s.root.exists()) await s.root.delete(recursive: true);
    await s.root.create(recursive: true);
    if (mounted) setState(() => _setUp = false);
  }

  void _checkIdle() {
    final s = _session;
    if (s == null || _locked || VoiceRecorder.instance.active) return;
    final limit = s.settings.lockAfter;
    if (DateTime.now().difference(_lastTouch).inSeconds > (limit < 120 ? 120 : limit)) lock();
  }

  /// Back on the lock screen leaves the app. It must not pop pages underneath.
  @override
  Future<bool> didPopRoute() async {
    if (!_locked) return false;
    await SystemNavigator.pop();
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final away = _leftAt == null ? Duration.zero : DateTime.now().difference(_leftAt!);
      if (_session != null && _leftAt != null && away.inSeconds >= _session!.settings.lockAfter) lock();
      _leftAt = null;
      _lastTouch = DateTime.now();
      if (_shield) setState(() => _shield = false);
    } else {
      if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) _leftAt ??= DateTime.now();
      // Hide patient data from the iOS app-switcher snapshot.
      if (!_shield && Platform.isIOS) setState(() => _shield = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session?.settings.removeListener(_settingsChanged);
    _idle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _session;
    return MaterialApp(
      title: 'DocCompanion',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigator,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: s?.settings.theme ?? ThemeMode.system,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en', 'GB'), Locale('en', 'US'), Locale('en', 'IN')],
      builder: (context, child) {
        final dark = context.isDark;
        Widget body = child!;
        if (s != null) body = SessionScope(session: s, child: body);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: context.dc.surface),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _lastTouch = DateTime.now(),
            child: Stack(children: [
              // Off-stage while locked: not painted, not focusable, not in the semantics tree.
              Offstage(offstage: _locked, child: TickerMode(enabled: !_locked, child: ExcludeFocus(excluding: _locked, child: body))),
              if (_locked) Overlay.wrap(child: LockScreen(keys: widget.keys, onKey: open)),
              if (_shield) const Positioned.fill(child: _Shield()),
            ]),
          ),
        );
      },
      home: switch ((_error, _setUp, s)) {
        (String e, _, _) => _KeystoreError(message: e, onRetry: () {
            setState(() => _error = null);
            _start();
          }),
        (_, null, _) => const _Shield(),
        (_, false, _) => Onboarding(keys: widget.keys, onDone: open),
        (_, true, null) => LockScreen(keys: widget.keys, onKey: open),
        (_, true, Session _) => const Shell(),
      },
    );
  }
}

class _Shield extends StatelessWidget {
  const _Shield();
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: context.dc.hero,
        child: Center(child: Icon(Icons.lock_outline, color: context.dc.onHero2, size: 40)),
      );
}

class _KeystoreError extends StatelessWidget {
  const _KeystoreError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: EmptyState(
            icon: Icons.key_off_outlined,
            title: 'Can’t reach this phone’s secure storage',
            body: 'Your data hasn’t been touched. Restart the phone and try again.\n\n$message',
            action: 'Try again',
            onAction: onRetry,
          ),
        ),
      );
}
