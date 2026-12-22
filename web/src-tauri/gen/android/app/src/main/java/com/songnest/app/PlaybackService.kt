package com.songnest.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import org.json.JSONObject

class PlaybackService : MediaSessionService() {
    private var player: ExoPlayer? = null
    private var mediaSession: MediaSession? = null
    private var isForeground = false

    companion object {
        private const val TAG = "SongnestPlayback"
        private const val CHANNEL_ID = "songnest_playback"
        private const val NOTIFICATION_ID = 7642
    }

    override fun onCreate() {
        super.onCreate()
        ensureNotificationChannel()
        val audioAttributes = AudioAttributes.Builder()
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .setUsage(C.USAGE_MEDIA)
            .build()
        val dataSourceFactory = ResolvingDataSource.Factory(
            DefaultDataSource.Factory(this),
        ) { dataSpec ->
            val uri = dataSpec.uri
            if (uri.scheme != "songnest") {
                dataSpec
            } else {
                val deezerId = uri.lastPathSegment?.toLongOrNull()
                    ?: throw IOException("Invalid Songnest track identifier")
                val server = uri.getQueryParameter("server")?.trimEnd('/')
                    ?: throw IOException("Missing Songnest server URL")
                val serverUri = Uri.parse(server)
                if (serverUri.scheme != "http" && serverUri.scheme != "https") {
                    throw IOException("Unsupported Songnest server URL")
                }
                val connection = URL("$server/api/resolve?dz=$deezerId")
                    .openConnection() as HttpURLConnection
                try {
                    connection.requestMethod = "GET"
                    connection.connectTimeout = 15_000
                    connection.readTimeout = 120_000
                    if (connection.responseCode !in 200..299) {
                        throw IOException("Track resolution failed (${connection.responseCode})")
                    }
                    val stream = connection.inputStream.bufferedReader().use {
                        JSONObject(it.readText()).getString("stream")
                    }
                    val resolvedUri = Uri.parse(URL(URL(server), stream).toString())
                    if (resolvedUri.scheme != "http" && resolvedUri.scheme != "https") {
                        throw IOException("Track resolver returned an unsupported URL")
                    }
                    dataSpec.withUri(resolvedUri)
                } finally {
                    connection.disconnect()
                }
            }
        }
        player = ExoPlayer.Builder(this)
            .setMediaSourceFactory(
                DefaultMediaSourceFactory(this).setDataSourceFactory(dataSourceFactory),
            )
            .build()
            .apply {
                setAudioAttributes(audioAttributes, true)
                setHandleAudioBecomingNoisy(true)
                setWakeMode(C.WAKE_MODE_NETWORK)
            }
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val sessionActivity = launchIntent?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        mediaSession = MediaSession.Builder(this, requireNotNull(player))
            .apply { if (sessionActivity != null) setSessionActivity(sessionActivity) }
            .build()

        // Explicitly manage foreground lifecycle: when ExoPlayer starts
        // playing, promote to foreground with a notification so the system
        // keeps the process (and the in-process Rust server) alive.
        // Media3's auto-promotion fails silently on SDK 34+ when the
        // service was only bound (not started).
        player?.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (isPlaying && !isForeground) {
                    promoteToForeground()
                } else if (!isPlaying && isForeground) {
                    demoteFromForeground()
                }
            }
        })
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // The PlayerPlugin explicitly starts us via startForegroundService()
        // before sending play commands. Post an immediate placeholder
        // notification so Android doesn't kill us for violating the
        // 5-second startForeground deadline, then let Media3's
        // onUpdateNotification replace it with the real media notification.
        if (!isForeground && player?.isPlaying != true) {
            promoteToForeground()
        }
        return super.onStartCommand(intent, flags, startId)
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? =
        mediaSession

    override fun onTaskRemoved(rootIntent: Intent?) {
        val currentPlayer = player
        if (currentPlayer == null || !currentPlayer.isPlaying || currentPlayer.mediaItemCount == 0) {
            stopSelf()
        }
    }

    override fun onDestroy() {
        mediaSession?.release()
        mediaSession = null
        player?.release()
        player = null
        isForeground = false
        super.onDestroy()
    }

    /**
     * Create the notification channel (required on Android 8+). Called early
     * in onCreate so both our placeholder notification and Media3's media
     * notification can use it.
     */
    private fun ensureNotificationChannel() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Music playback",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Keeps music playing when the screen is off"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    /**
     * Promote to foreground with a minimal notification. Media3's
     * DefaultMediaNotificationProvider will replace this with the full
     * media-style notification once it processes the state change.
     */
    private fun promoteToForeground() {
        try {
            val notification = NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_media_play)
                .setContentTitle("Songnest")
                .setContentText("Playing…")
                .setSilent(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setCategory(NotificationCompat.CATEGORY_SERVICE)
                .build()
            ServiceCompat.startForeground(
                this,
                NOTIFICATION_ID,
                notification,
                if (Build.VERSION.SDK_INT >= 29)
                    android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                else 0,
            )
            isForeground = true
            Log.d(TAG, "promoted to foreground")
        } catch (e: Exception) {
            Log.e(TAG, "startForeground failed", e)
        }
    }

    private fun demoteFromForeground() {
        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_DETACH)
            isForeground = false
            Log.d(TAG, "demoted from foreground")
        } catch (e: Exception) {
            Log.e(TAG, "stopForeground failed", e)
        }
    }
}
