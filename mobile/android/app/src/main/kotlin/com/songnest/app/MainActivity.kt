package com.songnest.app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.audiofx.AudioEffect
import android.os.Build
import android.os.Bundle
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import com.ryanheise.audioservice.AudioServiceActivity
import com.songnest.app.widget.WidgetBridge
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)
        requestNotificationPermissionIfNeeded()
        // Boot embedded Chaquopy + Rust songnest-server when bundled.
        NativeBackend.ensureStarted(this, 8787)
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                7641,
            )
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "com.songnest.app/backend")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(NativeBackend.report().toMap())
                    "restart" -> {
                        val port = call.argument<Int>("port") ?: 8787
                        result.success(NativeBackend.ensureStarted(this, port).toMap())
                    }
                    else -> result.notImplemented()
                }
            }

        val installerBridge = InstallerBridge(this)
        MethodChannel(messenger, "com.songnest.app/installer")
            .setMethodCallHandler(installerBridge)
        EventChannel(messenger, "com.songnest.app/installer_events")
            .setStreamHandler(installerBridge)

        MethodChannel(messenger, "com.songnest.app/equalizer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "open" -> {
                        val sessionId = call.argument<Int>("sessionId") ?: 0
                        val intent = Intent(AudioEffect.ACTION_DISPLAY_AUDIO_EFFECT_CONTROL_PANEL).apply {
                            if (sessionId > 0) {
                                putExtra(AudioEffect.EXTRA_AUDIO_SESSION, sessionId)
                            }
                            putExtra(AudioEffect.EXTRA_PACKAGE_NAME, packageName)
                            putExtra(AudioEffect.EXTRA_CONTENT_TYPE, AudioEffect.CONTENT_TYPE_MUSIC)
                        }
                        if (intent.resolveActivity(packageManager) != null) {
                            startActivityForResult(intent, 7642)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        val widgetBridge = WidgetBridge(this)
        MethodChannel(messenger, "com.songnest.app/widget")
            .setMethodCallHandler(widgetBridge)
        EventChannel(messenger, "com.songnest.app/widget_actions")
            .setStreamHandler(widgetBridge)
    }
}
