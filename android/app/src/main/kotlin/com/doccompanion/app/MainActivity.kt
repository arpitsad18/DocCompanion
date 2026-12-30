package com.doccompanion.app

import android.content.Intent
import android.os.Build
import android.view.WindowManager
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** A FragmentActivity because the biometric prompt needs one. */
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "doccompanion/native").setMethodCallHandler { call, result ->
            val on = call.argument<Boolean>("on") ?: false
            when (call.method) {
                "secureScreen" -> {
                    if (on) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(null)
                }
                "recordingService" -> {
                    val intent = Intent(this, RecordingService::class.java)
                    try {
                        if (on) ContextCompat.startForegroundService(this, intent) else stopService(intent)
                        result.success(null)
                    } catch (e: RuntimeException) {
                        // Android 12+ refuses a start from the background. Recording still works while the app is open.
                        result.error("service", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        // On from the very first frame; Dart turns it off later if the user asked for that.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(false)
        super.onCreate(savedInstanceState)
    }
}
