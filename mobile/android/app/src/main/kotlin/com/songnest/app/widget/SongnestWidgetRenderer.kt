package com.songnest.app.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.view.View
import android.widget.RemoteViews
import androidx.core.graphics.ColorUtils
import com.songnest.app.MainActivity
import com.songnest.app.R

enum class WidgetVariant(
    val id: String,
    val layoutRes: Int,
    val providerClass: Class<*>,
    val bgWidthPx: Int,
    val bgHeightPx: Int,
) {
    COMPACT(
        id = "compact",
        layoutRes = R.layout.widget_songnest_compact,
        providerClass = SongnestCompactWidgetProvider::class.java,
        bgWidthPx = 640,
        bgHeightPx = 148,
    ),
    AURORA(
        id = "aurora",
        layoutRes = R.layout.widget_songnest_aurora,
        providerClass = SongnestAuroraWidgetProvider::class.java,
        bgWidthPx = 640,
        bgHeightPx = 310,
    ),
    VINYL(
        id = "vinyl",
        layoutRes = R.layout.widget_songnest_vinyl,
        providerClass = SongnestVinylWidgetProvider::class.java,
        bgWidthPx = 340,
        bgHeightPx = 340,
    ),
    GLASS(
        id = "glass",
        layoutRes = R.layout.widget_songnest_glass,
        providerClass = SongnestGlassWidgetProvider::class.java,
        bgWidthPx = 640,
        bgHeightPx = 280,
    );

    companion object {
        fun fromId(id: String?): WidgetVariant {
            return entries.firstOrNull { it.id == id } ?: AURORA
        }
    }
}

object SongnestWidgetRenderer {
    const val ACTION_PLAY_PAUSE = "com.songnest.app.widget.ACTION_PLAY_PAUSE"
    const val ACTION_NEXT = "com.songnest.app.widget.ACTION_NEXT"
    const val ACTION_PREVIOUS = "com.songnest.app.widget.ACTION_PREVIOUS"
    const val ACTION_TOGGLE_LIKE = "com.songnest.app.widget.ACTION_TOGGLE_LIKE"

    fun updateAllWidgets(context: Context) {
        val state = SongnestWidgetStore.load(context)
        val cachedArt = SongnestWidgetStore.getCachedArtwork(state.coverUrl)

        renderAllVariants(context, state, cachedArt)

        if (state.coverUrl.isNotBlank() && cachedArt == null) {
            SongnestWidgetStore.fetchArtworkAsync(state.coverUrl) { bmp ->
                if (bmp != null) {
                    val latestState = SongnestWidgetStore.load(context)
                    if (latestState.coverUrl == state.coverUrl) {
                        renderAllVariants(context, latestState, bmp)
                    }
                }
            }
        }
    }

    fun updateVariant(context: Context, variant: WidgetVariant, appWidgetIds: IntArray) {
        if (appWidgetIds.isEmpty()) return
        val state = SongnestWidgetStore.load(context)
        val cachedArt = SongnestWidgetStore.getCachedArtwork(state.coverUrl)
        val manager = AppWidgetManager.getInstance(context)

        val views = buildRemoteViews(context, variant, state, cachedArt)
        for (id in appWidgetIds) {
            manager.updateAppWidget(id, views)
        }

        if (state.coverUrl.isNotBlank() && cachedArt == null) {
            SongnestWidgetStore.fetchArtworkAsync(state.coverUrl) { bmp ->
                if (bmp != null) {
                    val latestState = SongnestWidgetStore.load(context)
                    val refreshed = buildRemoteViews(context, variant, latestState, bmp)
                    for (id in appWidgetIds) {
                        manager.updateAppWidget(id, refreshed)
                    }
                }
            }
        }
    }

    private fun renderAllVariants(
        context: Context,
        state: SongnestWidgetState,
        artwork: Bitmap?,
    ) {
        val manager = AppWidgetManager.getInstance(context)
        for (variant in WidgetVariant.entries) {
            val ids = manager.getAppWidgetIds(ComponentName(context, variant.providerClass))
            if (ids.isEmpty()) continue
            val views = buildRemoteViews(context, variant, state, artwork)
            for (id in ids) {
                manager.updateAppWidget(id, views)
            }
        }
    }

    private fun buildRemoteViews(
        context: Context,
        variant: WidgetVariant,
        state: SongnestWidgetState,
        artwork: Bitmap?,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, variant.layoutRes)
        val isLight = state.theme == "pure_light"
        val effectiveAccent = state.accentColorArgb ?: state.primaryColorArgb

        val titleColor = if (isLight) 0xFF1B1A20.toInt() else 0xFFFFF7F2.toInt()
        val artistColor = if (isLight) 0xFF5F5D6B.toInt() else 0xCCDED5E4.toInt()
        val badgeColor = if (isLight) 0x881B1A20.toInt() else 0x99FFFFFF.toInt()
        val controlIconColor = if (isLight) 0xFF1B1A20.toInt() else 0xFFF4F3F0.toInt()
        val playIconColor = if (ColorUtils.calculateLuminance(effectiveAccent) > 0.52) {
            0xFF17161C.toInt()
        } else {
            0xFFFFFFFF.toInt()
        }

        // 1. Dynamic background bitmap (theme, opacity, gradient, frosted sheen, corner radius)
        val bgBitmap = createBackgroundBitmap(
            width = variant.bgWidthPx,
            height = variant.bgHeightPx,
            variant = variant,
            state = state,
        )
        views.setImageViewBitmap(R.id.widget_bg, bgBitmap)

        // 2. Track title & artist
        views.setTextViewText(R.id.widget_title, state.title.ifBlank { "Songnest" })
        views.setTextColor(R.id.widget_title, titleColor)

        val showArtist = state.showArtist && state.artist.isNotBlank()
        views.setViewVisibility(R.id.widget_artist, if (showArtist) View.VISIBLE else View.GONE)
        views.setTextViewText(R.id.widget_artist, state.artist)
        views.setTextColor(R.id.widget_artist, artistColor)

        if (variant == WidgetVariant.AURORA) {
            views.setTextColor(R.id.widget_badge, badgeColor)
        }

        // 3. Artwork (rounded square or Vinyl Disc)
        if (state.showArtwork) {
            views.setViewVisibility(R.id.widget_artwork, View.VISIBLE)
            val artBmp = if (variant == WidgetVariant.VINYL) {
                createVinylDiscBitmap(artwork, effectiveAccent, 200)
            } else {
                createRoundedArtworkBitmap(
                    source = artwork,
                    sizePx = 180,
                    radiusPx = 28f,
                    accentStart = effectiveAccent,
                    accentEnd = state.secondaryColorArgb,
                )
            }
            views.setImageViewBitmap(R.id.widget_artwork, artBmp)
        } else {
            views.setViewVisibility(R.id.widget_artwork, View.GONE)
        }

        // 4. Play button accent circle & icon
        views.setImageViewBitmap(
            R.id.widget_play_bg,
            createCircleBitmap(96, effectiveAccent),
        )
        views.setImageViewResource(
            R.id.widget_btn_play,
            if (state.playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
        )
        views.setInt(R.id.widget_btn_play, "setColorFilter", playIconColor)

        // Prev / Next icon tinting
        views.setInt(R.id.widget_btn_prev, "setColorFilter", controlIconColor)
        views.setInt(R.id.widget_btn_next, "setColorFilter", controlIconColor)

        // 5. Favorite (heart) button (Aurora, Vinyl, Glass)
        if (variant != WidgetVariant.COMPACT) {
            views.setViewVisibility(
                R.id.widget_btn_like,
                if (state.showLikeButton) View.VISIBLE else View.GONE,
            )
            if (state.liked) {
                views.setImageViewResource(R.id.widget_btn_like, R.drawable.ic_widget_heart_filled)
                views.setInt(R.id.widget_btn_like, "setColorFilter", 0xFFFF4D7D.toInt())
            } else {
                views.setImageViewResource(R.id.widget_btn_like, R.drawable.ic_widget_heart_outline)
                views.setInt(R.id.widget_btn_like, "setColorFilter", controlIconColor)
            }
        }

        // 6. Progress bar (Aurora & Glass)
        if (variant == WidgetVariant.AURORA || variant == WidgetVariant.GLASS) {
            if (state.showProgress) {
                views.setViewVisibility(R.id.widget_progress_bar, View.VISIBLE)
                views.setImageViewBitmap(
                    R.id.widget_progress_bar,
                    createProgressBitmap(
                        width = 480,
                        height = 14,
                        progress = state.progress,
                        fillColor = effectiveAccent,
                        trackColor = if (isLight) 0x22000000 else 0x33FFFFFF,
                    ),
                )
            } else {
                views.setViewVisibility(R.id.widget_progress_bar, View.GONE)
            }
        }

        // 7. Click intents
        val openAppIntent = openAppPendingIntent(context)
        views.setOnClickPendingIntent(R.id.widget_root, openAppIntent)
        views.setOnClickPendingIntent(R.id.widget_artwork, openAppIntent)
        views.setOnClickPendingIntent(R.id.widget_btn_play, actionPendingIntent(context, ACTION_PLAY_PAUSE, 101))
        views.setOnClickPendingIntent(R.id.widget_btn_next, actionPendingIntent(context, ACTION_NEXT, 102))
        views.setOnClickPendingIntent(R.id.widget_btn_prev, actionPendingIntent(context, ACTION_PREVIOUS, 103))
        if (variant != WidgetVariant.COMPACT) {
            views.setOnClickPendingIntent(R.id.widget_btn_like, actionPendingIntent(context, ACTION_TOGGLE_LIKE, 104))
        }

        return views
    }

    private fun openAppPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context,
            100,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun actionPendingIntent(context: Context, action: String, reqCode: Int): PendingIntent {
        val intent = Intent(context, SongnestWidgetActionReceiver::class.java).apply {
            this.action = action
        }
        return PendingIntent.getBroadcast(
            context,
            reqCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun createBackgroundBitmap(
        width: Int,
        height: Int,
        variant: WidgetVariant,
        state: SongnestWidgetState,
    ): Bitmap {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(2f, 2f, width - 2f, height - 2f)
        val radius = (state.cornerRadiusDp * 2.4f).coerceAtMost(minOf(width, height) / 2f)
        val alpha = (state.opacity.coerceIn(0.35f, 1.0f) * 255f).toInt()

        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2.5f
        }

        val effectiveTheme = if (variant == WidgetVariant.GLASS && state.theme == "dynamic_art") {
            "frosted_glass"
        } else {
            state.theme
        }

        when (effectiveTheme) {
            "pure_light" -> {
                val start = ColorUtils.setAlphaComponent(0xFFFDFBF9.toInt(), alpha)
                val end = ColorUtils.setAlphaComponent(0xFFF2EFEA.toInt(), alpha)
                paint.shader = LinearGradient(0f, 0f, width.toFloat(), height.toFloat(), start, end, Shader.TileMode.CLAMP)
                borderPaint.color = ColorUtils.setAlphaComponent(0xFF000000.toInt(), 26)
            }
            "amoled" -> {
                paint.color = ColorUtils.setAlphaComponent(0xFF000000.toInt(), alpha)
                borderPaint.color = ColorUtils.setAlphaComponent(0xFFFFFFFF.toInt(), 36)
            }
            "midnight_dark" -> {
                val start = ColorUtils.setAlphaComponent(0xFF1E1B28.toInt(), alpha)
                val end = ColorUtils.setAlphaComponent(0xFF100E16.toInt(), alpha)
                paint.shader = LinearGradient(0f, 0f, width.toFloat(), height.toFloat(), start, end, Shader.TileMode.CLAMP)
                borderPaint.color = ColorUtils.setAlphaComponent(0xFFFFFFFF.toInt(), 34)
            }
            "frosted_glass" -> {
                val tintStart = ColorUtils.blendARGB(0xFF1B1926.toInt(), state.primaryColorArgb, 0.22f)
                val tintEnd = ColorUtils.blendARGB(0xFF111019.toInt(), state.secondaryColorArgb, 0.16f)
                val glassAlpha = (alpha * 0.78f).toInt().coerceIn(72, 235)
                paint.shader = LinearGradient(
                    0f,
                    0f,
                    width.toFloat(),
                    height.toFloat(),
                    ColorUtils.setAlphaComponent(tintStart, glassAlpha),
                    ColorUtils.setAlphaComponent(tintEnd, glassAlpha),
                    Shader.TileMode.CLAMP,
                )
                borderPaint.color = ColorUtils.setAlphaComponent(0xFFFFFFFF.toInt(), 76)
            }
            else -> {
                // dynamic_art: rich deep gradient derived from extracted cover palette
                val darkStart = ColorUtils.blendARGB(0xFF140F1C.toInt(), state.primaryColorArgb, 0.44f)
                val darkEnd = ColorUtils.blendARGB(0xFF0D0A12.toInt(), state.secondaryColorArgb, 0.28f)
                paint.shader = LinearGradient(
                    0f,
                    0f,
                    width.toFloat(),
                    height.toFloat(),
                    ColorUtils.setAlphaComponent(darkStart, alpha),
                    ColorUtils.setAlphaComponent(darkEnd, alpha),
                    Shader.TileMode.CLAMP,
                )
                borderPaint.color = ColorUtils.setAlphaComponent(0xFFFFFFFF.toInt(), 46)
            }
        }

        canvas.drawRoundRect(rect, radius, radius, paint)

        // Subtle top glass specular highlight for frosted_glass & dynamic_art
        if (effectiveTheme == "frosted_glass" || effectiveTheme == "dynamic_art") {
            val sheenPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f,
                    0f,
                    0f,
                    height * 0.55f,
                    ColorUtils.setAlphaComponent(0xFFFFFFFF.toInt(), if (effectiveTheme == "frosted_glass") 40 else 22),
                    0x00FFFFFF,
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRoundRect(rect, radius, radius, sheenPaint)
        }

        canvas.drawRoundRect(rect, radius, radius, borderPaint)
        return bmp
    }

    private fun createRoundedArtworkBitmap(
        source: Bitmap?,
        sizePx: Int,
        radiusPx: Float,
        accentStart: Int,
        accentEnd: Int,
    ): Bitmap {
        val out = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val rect = RectF(0f, 0f, sizePx.toFloat(), sizePx.toFloat())
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)

        if (source != null) {
            val shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            val matrix = Matrix()
            val scale = maxOf(sizePx.toFloat() / source.width, sizePx.toFloat() / source.height)
            val dx = (sizePx - source.width * scale) * 0.5f
            val dy = (sizePx - source.height * scale) * 0.5f
            matrix.setScale(scale, scale)
            matrix.postTranslate(dx, dy)
            shader.setLocalMatrix(matrix)
            paint.shader = shader
            canvas.drawRoundRect(rect, radiusPx, radiusPx, paint)
        } else {
            paint.shader = LinearGradient(
                0f,
                0f,
                sizePx.toFloat(),
                sizePx.toFloat(),
                accentStart,
                accentEnd,
                Shader.TileMode.CLAMP,
            )
            canvas.drawRoundRect(rect, radiusPx, radiusPx, paint)

            // Draw minimalist note glyph inside placeholder
            val notePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = 0xE6FFFFFF.toInt()
                style = Paint.Style.FILL
            }
            val cx = sizePx * 0.45f
            val cy = sizePx * 0.62f
            canvas.drawCircle(cx, cy, sizePx * 0.11f, notePaint)
            canvas.drawRect(
                cx + sizePx * 0.06f,
                sizePx * 0.28f,
                cx + sizePx * 0.13f,
                cy,
                notePaint,
            )
            canvas.drawRect(
                cx + sizePx * 0.06f,
                sizePx * 0.26f,
                cx + sizePx * 0.28f,
                sizePx * 0.34f,
                notePaint,
            )
        }

        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2f
            color = 0x33FFFFFF
        }
        canvas.drawRoundRect(RectF(1f, 1f, sizePx - 1f, sizePx - 1f), radiusPx, radiusPx, border)
        return out
    }

    private fun createVinylDiscBitmap(
        source: Bitmap?,
        accentColor: Int,
        sizePx: Int,
    ): Bitmap {
        val out = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val cx = sizePx / 2f
        val cy = sizePx / 2f
        val outerR = sizePx * 0.48f

        // Outer vinyl record body
        val vinylPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(0f, 0f, sizePx.toFloat(), sizePx.toFloat(), 0xFF24222A.toInt(), 0xFF0C0B10.toInt(), Shader.TileMode.CLAMP)
        }
        canvas.drawCircle(cx, cy, outerR, vinylPaint)

        // Subtle vinyl grooves
        val groovePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1.6f
            color = 0x22FFFFFF
        }
        canvas.drawCircle(cx, cy, outerR * 0.88f, groovePaint)
        canvas.drawCircle(cx, cy, outerR * 0.76f, groovePaint)

        // Center cover art label
        val labelR = outerR * 0.64f
        val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        if (source != null) {
            val shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            val matrix = Matrix()
            val diameter = labelR * 2f
            val scale = maxOf(diameter / source.width, diameter / source.height)
            val dx = cx - source.width * scale * 0.5f
            val dy = cy - source.height * scale * 0.5f
            matrix.setScale(scale, scale)
            matrix.postTranslate(dx, dy)
            shader.setLocalMatrix(matrix)
            labelPaint.shader = shader
        } else {
            labelPaint.color = accentColor
        }
        canvas.drawCircle(cx, cy, labelR, labelPaint)

        // Center spindle ring & hole
        val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x66FFFFFF
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        canvas.drawCircle(cx, cy, outerR * 0.14f, ringPaint)

        val holePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF141219.toInt()
        }
        canvas.drawCircle(cx, cy, outerR * 0.11f, holePaint)

        return out
    }

    private fun createCircleBitmap(sizePx: Int, color: Int): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
        canvas.drawCircle(sizePx / 2f, sizePx / 2f, sizePx * 0.48f, paint)
        return bmp
    }

    private fun createProgressBitmap(
        width: Int,
        height: Int,
        progress: Float,
        fillColor: Int,
        trackColor: Int,
    ): Bitmap {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val r = height / 2f

        val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = trackColor }
        canvas.drawRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), r, r, trackPaint)

        val clamped = progress.coerceIn(0f, 1f)
        if (clamped > 0.01f) {
            val fillW = (width * clamped).coerceAtLeast(height.toFloat())
            val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = fillColor }
            canvas.drawRoundRect(RectF(0f, 0f, fillW, height.toFloat()), r, r, fillPaint)
        }
        return bmp
    }
}
