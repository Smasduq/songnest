package com.songnest.app

import android.app.Activity
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Port of `web/src-tauri/plugins/installer/android/.../InstallerPlugin.kt`
 * using `PackageInstaller.Session` + exact device ABI detection (`Build.SUPPORTED_ABIS`).
 */
class InstallerBridge(private val activity: Activity) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    private val executor = Executors.newSingleThreadExecutor()

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canInstall" -> {
                try {
                    val canRequest = activity.packageManager.canRequestPackageInstalls()
                    result.success(
                        mapOf(
                            "available" to true,
                            "needsPermission" to !canRequest,
                            "abis" to Build.SUPPORTED_ABIS.toList(),
                        ),
                    )
                } catch (e: Exception) {
                    result.error("CAPABILITY_ERROR", e.message, null)
                }
            }

            "openInstallSettings" -> {
                try {
                    val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES)
                        .setData(Uri.parse("package:${activity.packageName}"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    activity.startActivity(intent)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("SETTINGS_ERROR", e.message, null)
                }
            }

            "install" -> {
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "Missing APK URL", null)
                    return
                }
                if (!activity.packageManager.canRequestPackageInstalls()) {
                    result.error("NEEDS_PERMISSION", "Install unknown apps permission required", null)
                    return
                }
                result.success(null)
                executor.execute {
                    try {
                        val apk = downloadApk(url)
                        stageAndCommit(apk)
                    } catch (e: Exception) {
                        Log.e(TAG, "APK install failed", e)
                        emitResult("failed", e.message ?: "Install failed")
                    }
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun emitResult(status: String, message: String?) {
        activity.runOnUiThread {
            eventSink?.success(
                mapOf(
                    "status" to status,
                    "message" to message,
                ),
            )
        }
    }

    private fun downloadApk(url: String): File {
        val dir = File(activity.cacheDir, "updates").apply { mkdirs() }
        val target = File(dir, "songnest-update.apk")
        if (target.exists()) target.delete()

        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = 20_000
            readTimeout = 120_000
            instanceFollowRedirects = true
        }
        try {
            if (connection.responseCode !in 200..299) {
                throw IllegalStateException("Download failed (${connection.responseCode})")
            }
            connection.inputStream.use { input ->
                target.outputStream().use { output -> input.copyTo(output, 256 * 1024) }
            }
        } finally {
            connection.disconnect()
        }

        if (target.length() <= 0L) {
            throw IllegalStateException("Downloaded APK is empty")
        }
        return target
    }

    private fun stageAndCommit(apk: File) {
        InstallResultReceiver.listener = { status, message ->
            InstallResultReceiver.listener = null
            emitResult(status, message)
        }

        val installer = activity.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL,
        )
        val sessionId = installer.createSession(params)
        val session = installer.openSession(sessionId)
        try {
            apk.inputStream().use { input ->
                session.openWrite("songnest.apk", 0, apk.length()).use { output ->
                    input.copyTo(output, 256 * 1024)
                    session.fsync(output)
                }
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_MUTABLE
                } else {
                    0
                }
            val statusReceiver = PendingIntent.getBroadcast(
                activity,
                0,
                Intent(activity, InstallResultReceiver::class.java)
                    .setAction(InstallResultReceiver.ACTION_RESULT),
                flags,
            ).intentSender
            session.commit(statusReceiver)
        } catch (e: Exception) {
            InstallResultReceiver.listener = null
            session.abandon()
            throw e
        } finally {
            session.close()
        }
    }

    companion object {
        private const val TAG = "SongnestInstaller"
    }
}
