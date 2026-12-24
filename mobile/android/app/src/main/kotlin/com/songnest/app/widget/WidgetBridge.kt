package com.songnest.app.widget

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter <-> Android AppWidget bridge.
 * Handles state sync, one-tap widget pinning (requestPinAppWidget), placed count
 * inspection, and forwarding home screen button taps back into Flutter.
 */
class WidgetBridge(private val context: Context) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    companion object {
        private val mainHandler = Handler(Looper.getMainLooper())
        @Volatile
        private var eventSink: EventChannel.EventSink? = null

        fun dispatchAction(action: String): Boolean {
            val sink = eventSink ?: return false
            mainHandler.post {
                try {
                    sink.success(action)
                } catch (_: Throwable) {
                    // Ignore if engine detached between check and post.
                }
            }
            return true
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "syncState" -> {
                @Suppress("UNCHECKED_CAST")
                val config = call.argument<Map<String, Any?>>("config") ?: emptyMap()
                @Suppress("UNCHECKED_CAST")
                val playback = call.argument<Map<String, Any?>>("playback") ?: emptyMap()

                val rawUpNext = (playback["upNextCovers"] as? List<*>)
                    ?.mapNotNull { it as? String }
                    ?.map { it.trim() }
                    ?.filter { it.isNotEmpty() }
                    ?.take(3)
                    ?: emptyList()

                val next = SongnestWidgetState(
                    selectedStyle = (config["selectedStyle"] as? String) ?: "aurora",
                    theme = (config["theme"] as? String) ?: "dynamic_art",
                    cornerRadiusDp = ((config["cornerRadiusDp"] as? Number)?.toFloat() ?: 22f),
                    accentColorArgb = (config["accentColorArgb"] as? Number)?.toInt(),
                    fontStyle = (config["fontStyle"] as? String) ?: "modern",
                    progressStyle = (config["progressStyle"] as? String) ?: "wavy",
                    opacity = ((config["opacity"] as? Number)?.toFloat() ?: 0.92f),
                    showArtwork = (config["showArtwork"] as? Boolean) ?: true,
                    showArtist = (config["showArtist"] as? Boolean) ?: true,
                    showProgress = (config["showProgress"] as? Boolean) ?: true,
                    showLikeButton = (config["showLikeButton"] as? Boolean) ?: true,
                    showUpNext = (config["showUpNext"] as? Boolean) ?: true,
                    showTimestamps = (config["showTimestamps"] as? Boolean) ?: true,
                    hasTrack = (playback["hasTrack"] as? Boolean) ?: false,
                    title = (playback["title"] as? String) ?: "Songnest",
                    artist = (playback["artist"] as? String) ?: "Tap to play music",
                    album = (playback["album"] as? String) ?: "",
                    coverUrl = (playback["coverUrl"] as? String) ?: "",
                    upNextCovers = rawUpNext,
                    playing = (playback["playing"] as? Boolean) ?: false,
                    liked = (playback["liked"] as? Boolean) ?: false,
                    positionMs = ((playback["positionMs"] as? Number)?.toLong() ?: 0L),
                    durationMs = ((playback["durationMs"] as? Number)?.toLong() ?: 0L),
                    primaryColorArgb = ((playback["primaryColorArgb"] as? Number)?.toInt() ?: 0xFFFF6B4A.toInt()),
                    secondaryColorArgb = ((playback["secondaryColorArgb"] as? Number)?.toInt() ?: 0xFFFFB84D.toInt()),
                )

                SongnestWidgetStore.save(context.applicationContext, next)
                SongnestWidgetRenderer.updateAllWidgets(context.applicationContext)
                result.success(true)
            }

            "requestPinWidget" -> {
                val styleId = call.argument<String>("style")
                val variant = WidgetVariant.fromId(styleId)
                val manager = AppWidgetManager.getInstance(context)
                if (!manager.isRequestPinAppWidgetSupported) {
                    result.success("unsupported")
                    return
                }
                val provider = ComponentName(context, variant.providerClass)
                val ok = try {
                    manager.requestPinAppWidget(provider, null, null)
                } catch (_: Throwable) {
                    false
                }
                result.success(if (ok) "requested" else "failed")
            }

            "getPlacedWidgetCounts" -> {
                val manager = AppWidgetManager.getInstance(context)
                val counts = mutableMapOf<String, Int>()
                var total = 0
                for (variant in WidgetVariant.entries) {
                    val count = manager.getAppWidgetIds(
                        ComponentName(context, variant.providerClass),
                    ).size
                    counts[variant.id] = count
                    total += count
                }
                counts["total"] = total
                result.success(counts)
            }

            else -> result.notImplemented()
        }
    }
}
