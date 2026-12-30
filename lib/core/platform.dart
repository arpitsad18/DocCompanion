import 'dart:io';

import 'package:flutter/services.dart';

/// The few things Flutter plugins don't cover, implemented in
/// MainActivity.kt / AppDelegate.swift.
abstract final class Native {
  static const _ch = MethodChannel('doccompanion/native');

  /// Blocks screenshots, screen recording and the recent-apps preview.
  static Future<void> secureScreen(bool on) => _call('secureScreen', {'on': on});

  /// Android: a microphone foreground service so a consultation keeps
  /// recording with the phone locked. iOS uses the audio background mode.
  static Future<void> recordingService(bool on) => _call('recordingService', {'on': on});

  static Future<void> _call(String m, Map<String, Object?> args) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await _ch.invokeMethod(m, args);
    } on MissingPluginException {
      // Not implemented on this platform.
    }
  }
}
