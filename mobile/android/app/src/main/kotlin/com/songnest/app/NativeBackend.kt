package com.songnest.app

import android.content.Context
import android.util.Log

data class NativeBackendReport(
    val embeddedAvailable: Boolean,
    val serverStarted: Boolean,
    val pythonReady: Boolean,
    val pythonReport: String?,
    val lastError: String?,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "embeddedAvailable" to embeddedAvailable,
        "serverStarted" to serverStarted,
        "pythonReady" to pythonReady,
        "pythonReport" to pythonReport,
        "lastError" to lastError,
    )
}

/**
 * Boots the embedded Chaquopy interpreter (`songnestpy.py`) and the in-process
 * Rust `songnest-server` (`libsongnest_mobile.so`) when bundled in the APK.
 *
 * When running a UI-only dev build (without Chaquopy or `libsongnest_mobile.so`),
 * this degrades gracefully so the app can still talk to a LAN `songnest serve`
 * backend configured in Settings.
 */
object NativeBackend {
    private const val TAG = "SongnestBackend"

    @Volatile
    private var lastReport = NativeBackendReport(
        embeddedAvailable = false,
        serverStarted = false,
        pythonReady = false,
        pythonReport = null,
        lastError = null,
    )

    private external fun startServer(context: Context, dataDir: String, port: Int): Boolean

    fun report(): NativeBackendReport = lastReport

    @Synchronized
    fun ensureStarted(context: Context, port: Int = 8787): NativeBackendReport {
        if (lastReport.serverStarted) return lastReport

        val (pythonReady, pythonReport, pythonError) = startChaquopyIfPresent(context)

        val nativeLoaded = try {
            System.loadLibrary("songnest_mobile")
            true
        } catch (e: UnsatisfiedLinkError) {
            Log.w(TAG, "libsongnest_mobile.so not bundled (LAN server mode): ${e.message}")
            false
        }

        if (!nativeLoaded) {
            lastReport = NativeBackendReport(
                embeddedAvailable = false,
                serverStarted = false,
                pythonReady = pythonReady,
                pythonReport = pythonReport,
                lastError = pythonError ?: "Embedded Rust backend not bundled in this build",
            )
            return lastReport
        }

        val dataDir = context.filesDir.absolutePath
        val started = try {
            startServer(context.applicationContext ?: context, dataDir, port)
        } catch (e: Throwable) {
            Log.e(TAG, "Native startServer threw", e)
            lastReport = NativeBackendReport(
                embeddedAvailable = true,
                serverStarted = false,
                pythonReady = pythonReady,
                pythonReport = pythonReport,
                lastError = e.message ?: "Native server startup failed",
            )
            return lastReport
        }

        lastReport = NativeBackendReport(
            embeddedAvailable = true,
            serverStarted = started,
            pythonReady = pythonReady,
            pythonReport = pythonReport,
            lastError = if (started) pythonError else "Native server failed to bind port $port",
        )
        return lastReport
    }

    /**
     * Reflectively boots Chaquopy (`com.chaquo.python.Python`) when bundled so
     * Kotlin compiles cleanly both with and without the Chaquopy Gradle plugin.
     */
    private fun startChaquopyIfPresent(context: Context): Triple<Boolean, String?, String?> {
        return try {
            val pythonClass = Class.forName("com.chaquo.python.Python")
            val platformClass = Class.forName("com.chaquo.python.android.AndroidPlatform")
            val isStarted = pythonClass.getMethod("isStarted").invoke(null) as? Boolean ?: false
            if (!isStarted) {
                val platformCtor = platformClass.getConstructor(Context::class.java)
                val platformInstance = platformCtor.newInstance(context)
                val platformInterface = Class.forName("com.chaquo.python.Python\$Platform")
                pythonClass.getMethod("start", platformInterface).invoke(null, platformInstance)
            }
            val pyInstance = pythonClass.getMethod("getInstance").invoke(null)
            val module = pythonClass.getMethod("getModule", String::class.java)
                .invoke(pyInstance, "songnestpy")
            val pyObjClass = Class.forName("com.chaquo.python.PyObject")
            val probeResult = pyObjClass
                .getMethod("callAttr", String::class.java, Array<Any>::class.java)
                .invoke(module, "probe", emptyArray<Any>())
                ?.toString()
            Log.i(TAG, "SongnestPy ready: $probeResult")
            Triple(true, probeResult, null)
        } catch (e: ClassNotFoundException) {
            Log.w(TAG, "Chaquopy not bundled in this APK (dev/LAN mode)")
            Triple(false, null, null)
        } catch (e: Throwable) {
            Log.e(TAG, "SongnestPy init failed", e)
            Triple(false, null, e.message ?: "SongnestPy init failed")
        }
    }
}
