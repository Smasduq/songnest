package com.songnest.app.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Combined customization & playback state persisted for all Songnest home screen widgets.
 */
data class SongnestWidgetState(
    val selectedStyle: String = "aurora",
    val theme: String = "dynamic_art",
    val cornerRadiusDp: Float = 22f,
    val accentColorArgb: Int? = null,
    val fontStyle: String = "modern",
    val progressStyle: String = "wavy",
    val opacity: Float = 0.92f,
    val showArtwork: Boolean = true,
    val showArtist: Boolean = true,
    val showProgress: Boolean = true,
    val showLikeButton: Boolean = true,
    val showUpNext: Boolean = true,
    val showTimestamps: Boolean = true,
    val hasTrack: Boolean = false,
    val title: String = "Songnest",
    val artist: String = "Tap to play music",
    val album: String = "",
    val coverUrl: String = "",
    val upNextCovers: List<String> = emptyList(),
    val playing: Boolean = false,
    val liked: Boolean = false,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val primaryColorArgb: Int = 0xFFFF6B4A.toInt(),
    val secondaryColorArgb: Int = 0xFFFFB84D.toInt(),
) {
    val progress: Float
        get() = if (durationMs > 0L) {
            (positionMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f)
        } else {
            0f
        }
}

object SongnestWidgetStore {
    private const val PREFS_NAME = "songnest_home_widget_prefs"

    private val artworkCache = object : LruCache<String, Bitmap>(6) {}
    private val ioExecutor = Executors.newSingleThreadExecutor()

    fun save(context: Context, state: SongnestWidgetState) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().apply {
            putString("selectedStyle", state.selectedStyle)
            putString("theme", state.theme)
            putFloat("cornerRadiusDp", state.cornerRadiusDp)
            if (state.accentColorArgb != null) {
                putInt("accentColorArgb", state.accentColorArgb)
                putBoolean("hasAccentOverride", true)
            } else {
                remove("accentColorArgb")
                putBoolean("hasAccentOverride", false)
            }
            putString("fontStyle", state.fontStyle)
            putString("progressStyle", state.progressStyle)
            putFloat("opacity", state.opacity)
            putBoolean("showArtwork", state.showArtwork)
            putBoolean("showArtist", state.showArtist)
            putBoolean("showProgress", state.showProgress)
            putBoolean("showLikeButton", state.showLikeButton)
            putBoolean("showUpNext", state.showUpNext)
            putBoolean("showTimestamps", state.showTimestamps)
            putBoolean("hasTrack", state.hasTrack)
            putString("title", state.title)
            putString("artist", state.artist)
            putString("album", state.album)
            putString("coverUrl", state.coverUrl)
            putString("upNextCovers", state.upNextCovers.joinToString("\n"))
            putBoolean("playing", state.playing)
            putBoolean("liked", state.liked)
            putLong("positionMs", state.positionMs)
            putLong("durationMs", state.durationMs)
            putInt("primaryColorArgb", state.primaryColorArgb)
            putInt("secondaryColorArgb", state.secondaryColorArgb)
        }.apply()
    }

    fun load(context: Context): SongnestWidgetState {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val hasAccent = prefs.getBoolean("hasAccentOverride", false)
        return SongnestWidgetState(
            selectedStyle = prefs.getString("selectedStyle", "aurora") ?: "aurora",
            theme = prefs.getString("theme", "dynamic_art") ?: "dynamic_art",
            cornerRadiusDp = prefs.getFloat("cornerRadiusDp", 22f).coerceIn(8f, 36f),
            accentColorArgb = if (hasAccent) prefs.getInt("accentColorArgb", 0xFFFF6B4A.toInt()) else null,
            fontStyle = prefs.getString("fontStyle", "modern") ?: "modern",
            progressStyle = prefs.getString("progressStyle", "wavy") ?: "wavy",
            opacity = prefs.getFloat("opacity", 0.92f).coerceIn(0.35f, 1.0f),
            showArtwork = prefs.getBoolean("showArtwork", true),
            showArtist = prefs.getBoolean("showArtist", true),
            showProgress = prefs.getBoolean("showProgress", true),
            showLikeButton = prefs.getBoolean("showLikeButton", true),
            showUpNext = prefs.getBoolean("showUpNext", true),
            showTimestamps = prefs.getBoolean("showTimestamps", true),
            hasTrack = prefs.getBoolean("hasTrack", false),
            title = prefs.getString("title", "Songnest") ?: "Songnest",
            artist = prefs.getString("artist", "Tap to play music") ?: "Tap to play music",
            album = prefs.getString("album", "") ?: "",
            coverUrl = prefs.getString("coverUrl", "") ?: "",
            upNextCovers = (prefs.getString("upNextCovers", "") ?: "")
                .split("\n")
                .map { it.trim() }
                .filter { it.isNotEmpty() }
                .take(3),
            playing = prefs.getBoolean("playing", false),
            liked = prefs.getBoolean("liked", false),
            positionMs = prefs.getLong("positionMs", 0L),
            durationMs = prefs.getLong("durationMs", 0L),
            primaryColorArgb = prefs.getInt("primaryColorArgb", 0xFFFF6B4A.toInt()),
            secondaryColorArgb = prefs.getInt("secondaryColorArgb", 0xFFFFB84D.toInt()),
        )
    }

    fun getCachedArtwork(coverUrl: String): Bitmap? {
        if (coverUrl.isBlank()) return null
        return artworkCache.get(coverUrl)
    }

    fun fetchArtworkAsync(coverUrl: String, onLoaded: (Bitmap?) -> Unit) {
        if (coverUrl.isBlank()) {
            onLoaded(null)
            return
        }
        val cached = artworkCache.get(coverUrl)
        if (cached != null) {
            onLoaded(cached)
            return
        }
        ioExecutor.execute {
            val decoded = decodeCoverBitmap(coverUrl)
            if (decoded != null) {
                artworkCache.put(coverUrl, decoded)
            }
            onLoaded(decoded)
        }
    }

    private fun decodeCoverBitmap(coverUrl: String): Bitmap? {
        return try {
            val rawBytes: ByteArray? = when {
                coverUrl.startsWith("file://") -> {
                    val file = File(coverUrl.removePrefix("file://"))
                    if (file.exists()) file.readBytes() else null
                }
                coverUrl.startsWith("http://") || coverUrl.startsWith("https://") -> {
                    val conn = (URL(coverUrl).openConnection() as HttpURLConnection).apply {
                        connectTimeout = 6000
                        readTimeout = 6000
                        instanceFollowRedirects = true
                    }
                    try {
                        if (conn.responseCode in 200..299) {
                            conn.inputStream.use { it.readBytes() }
                        } else {
                            null
                        }
                    } finally {
                        conn.disconnect()
                    }
                }
                else -> {
                    val file = File(coverUrl)
                    if (file.exists()) file.readBytes() else null
                }
            }
            if (rawBytes == null || rawBytes.isEmpty()) return null

            // Decode downsampled to ~220px for crisp, memory-safe RemoteViews bitmaps.
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, bounds)
            val maxDim = maxOf(bounds.outWidth, bounds.outHeight).coerceAtLeast(1)
            var sample = 1
            while (maxDim / (sample * 2) >= 220) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            val bmp = BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, opts)
                ?: return null
            if (bmp.width > 240 || bmp.height > 240) {
                val scaled = Bitmap.createScaledBitmap(bmp, 220, 220, true)
                if (scaled != bmp) bmp.recycle()
                scaled
            } else {
                bmp
            }
        } catch (_: Throwable) {
            null
        }
    }
}
