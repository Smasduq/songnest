package com.songnest.app

import android.os.Bundle
import androidx.activity.enableEdgeToEdge
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        // Boot embedded Chaquopy + Rust songnest-server when bundled.
        NativeBackend.ensureStarted(this, 8787)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.songnest.app/backend",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(NativeBackend.report().toMap())
                "restart" -> {
                    val port = call.argument<Int>("port") ?: 8787
                    result.success(NativeBackend.ensureStarted(this, port).toMap())
                }
                else -> result.notImplemented()
            }
        }
    }
}
