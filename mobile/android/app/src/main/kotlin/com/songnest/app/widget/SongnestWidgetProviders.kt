package com.songnest.app.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.KeyEvent
import com.songnest.app.MainActivity

abstract class BaseSongnestWidgetProvider(
    private val variant: WidgetVariant,
) : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        SongnestWidgetRenderer.updateVariant(context, variant, appWidgetIds)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle?,
    ) {
        SongnestWidgetRenderer.updateVariant(context, variant, intArrayOf(appWidgetId))
    }
}

class SongnestCompactWidgetProvider : BaseSongnestWidgetProvider(WidgetVariant.COMPACT)

class SongnestAuroraWidgetProvider : BaseSongnestWidgetProvider(WidgetVariant.AURORA)

class SongnestVinylWidgetProvider : BaseSongnestWidgetProvider(WidgetVariant.VINYL)

class SongnestGlassWidgetProvider : BaseSongnestWidgetProvider(WidgetVariant.GLASS)

/**
 * Receives button taps from any placed Songnest home screen widget.
 * Dispatches directly to Flutter when active, or falls back to AudioService's
 * MediaButtonReceiver / launching MainActivity when the app is backgrounded.
 */
class SongnestWidgetActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val actionName = when (intent.action) {
            SongnestWidgetRenderer.ACTION_PLAY_PAUSE -> "play_pause"
            SongnestWidgetRenderer.ACTION_NEXT -> "next"
            SongnestWidgetRenderer.ACTION_PREVIOUS -> "previous"
            SongnestWidgetRenderer.ACTION_TOGGLE_LIKE -> "toggle_like"
            else -> return
        }

        // 1. If Flutter's EventChannel listener is active, dispatch straight to Dart.
        if (WidgetBridge.dispatchAction(actionName)) {
            return
        }

        // 2. Fallback for background playback: send a standard media key event
        //    to AudioService's MediaButtonReceiver for transport controls.
        val keyCode = when (actionName) {
            "play_pause" -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
            "next" -> KeyEvent.KEYCODE_MEDIA_NEXT
            "previous" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
            else -> null
        }

        if (keyCode != null) {
            val mediaIntent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                component = ComponentName(
                    context,
                    "com.ryanheise.audioservice.MediaButtonReceiver",
                )
                putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
            }
            try {
                context.sendBroadcast(mediaIntent)
                return
            } catch (_: Throwable) {
                // Fall through to launching app
            }
        }

        // 3. Otherwise bring Songnest to the foreground.
        val launch = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("widget_action", actionName)
        }
        try {
            context.startActivity(launch)
        } catch (_: Throwable) {
            // Ignore if background activity launch is restricted.
        }
    }
}
