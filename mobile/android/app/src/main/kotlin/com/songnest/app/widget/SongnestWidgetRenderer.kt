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
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import android.view.View
import android.widget.RemoteViews
import androidx.core.graphics.ColorUtils
import com.songnest.app.MainActivity
import com.songnest.app.R
import kotlin.math.PI
import kotlin.math.sin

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

    private val typefaceCache = mutableMapOf<String, Typeface>()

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

        // Prefetch up-next queue covers for Bento Deck
        for (upUrl in state.upNextCovers) {
            if (upUrl.isNotBlank() && SongnestWidgetStore.getCachedArtwork(upUrl) == null) {
                SongnestWidgetStore.fetchArtworkAsync(upUrl) { bmp ->
                    if (bmp != null) {
                        val latestState = SongnestWidgetStore.load(context)
                        renderAllVariants(context, latestState, SongnestWidgetStore.getCachedArtwork(latestState.coverUrl))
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

        // 2. Track title & artist (supports Modern Sans + Nothing Dots / Retro Pixel / Mono)
        val titleText = state.title.ifBlank { "Songnest" }
        val showArtist = state.showArtist && state.artist.isNotBlank()
        val centeredText = variant == WidgetVariant.VINYL

        bindStyledText(
            context = context,
            views = views,
            textViewId = R.id.widget_title,
            bitmapViewId = R.id.widget_title_bmp,
            text = titleText,
            color = titleColor,
            fontStyle = state.fontStyle,
            textSizePx = if (variant == WidgetVariant.VINYL) 34f else 40f,
            bold = true,
            centered = centeredText,
            visible = true,
        )

        bindStyledText(
            context = context,
            views = views,
            textViewId = R.id.widget_artist,
            bitmapViewId = R.id.widget_artist_bmp,
            text = state.artist,
            color = artistColor,
            fontStyle = state.fontStyle,
            textSizePx = if (variant == WidgetVariant.VINYL) 28f else 31f,
            bold = false,
            centered = centeredText,
            visible = showArtist,
        )

        // 3. Artwork (rounded square or Vinyl Disc) + Bento Up-Next strip
        if (state.showArtwork) {
            views.setViewVisibility(R.id.widget_artwork, View.VISIBLE)
            val artBmp = if (variant == WidgetVariant.VINYL) {
                createVinylDiscBitmap(artwork, effectiveAccent, 200)
            } else {
                createRoundedArtworkBitmap(
                    source = artwork,
                    sizePx = 180,
                    radiusPx = if (variant == WidgetVariant.AURORA) 24f else 28f,
                    accentStart = effectiveAccent,
                    accentEnd = state.secondaryColorArgb,
                )
            }
            views.setImageViewBitmap(R.id.widget_artwork, artBmp)
        } else {
            views.setViewVisibility(R.id.widget_artwork, View.GONE)
        }

        if (variant == WidgetVariant.AURORA) {
            val innerRadius = ((state.cornerRadiusDp - 6f).coerceAtLeast(10f)) * 2.2f
            val innerBg = if (isLight) 0x0D000000 else 0x12FFFFFF
            val innerBorder = if (isLight) 0x18000000 else 0x24FFFFFF
            views.setImageViewBitmap(
                R.id.widget_bento_card_bg,
                createBentoInnerCardBitmap(
                    width = 410,
                    height = 270,
                    radius = innerRadius,
                    baseColor = innerBg,
                    borderColor = innerBorder,
                    accentStart = ColorUtils.setAlphaComponent(effectiveAccent, if (isLight) 28 else 58),
                    accentEnd = ColorUtils.setAlphaComponent(state.secondaryColorArgb, if (isLight) 12 else 26),
                ),
            )

            // Up-next queue covers
            val upNextIds = intArrayOf(R.id.widget_up_next_1, R.id.widget_up_next_2, R.id.widget_up_next_3)
            if (state.showArtwork && state.showUpNext) {
                views.setViewVisibility(R.id.widget_up_next_row, View.VISIBLE)
                for (i in upNextIds.indices) {
                    val upUrl = state.upNextCovers.getOrNull(i) ?: ""
                    val upBmp = if (upUrl.isNotBlank()) SongnestWidgetStore.getCachedArtwork(upUrl) else null
                    val alpha = (0.58f - i * 0.14f).coerceIn(0.22f, 0.7f)
                    views.setImageViewBitmap(
                        upNextIds[i],
                        createUpNextThumbBitmap(
                            source = upBmp,
                            sizePx = 96,
                            radiusPx = 18f,
                            alphaFactor = alpha,
                            accentStart = if (i % 2 == 0) state.secondaryColorArgb else effectiveAccent,
                            accentEnd = effectiveAccent,
                        ),
                    )
                }
            } else {
                views.setViewVisibility(R.id.widget_up_next_row, View.GONE)
            }

            // 2x2 Bento tactile button tiles
            val tileBg = if (isLight) 0x10000000 else 0x16FFFFFF
            val tileBorder = if (isLight) 0x1A000000 else 0x22FFFFFF
            val tileRadius = innerRadius * 0.82f
            val tileShape = createRoundedTileBitmap(110, 110, tileRadius, tileBg, tileBorder)
            views.setImageViewBitmap(R.id.widget_tile_like_bg, tileShape)
            views.setImageViewBitmap(R.id.widget_tile_prev_bg, tileShape)
            views.setImageViewBitmap(R.id.widget_tile_next_bg, tileShape)
            views.setImageViewBitmap(
                R.id.widget_play_bg,
                createRoundedTileBitmap(
                    110,
                    110,
                    tileRadius,
                    effectiveAccent,
                    ColorUtils.setAlphaComponent(0xFFFFFFFF.toInt(), 64),
                ),
            )
        } else {
            // 4. Play button accent circle for Compact, Vinyl, Glass
            views.setImageViewBitmap(
                R.id.widget_play_bg,
                createCircleBitmap(96, effectiveAccent),
            )
        }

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
            if (variant == WidgetVariant.AURORA) {
                views.setViewVisibility(R.id.widget_btn_like, View.VISIBLE)
                if (state.showLikeButton && state.liked) {
                    views.setImageViewResource(R.id.widget_btn_like, R.drawable.ic_widget_heart_filled)
                    views.setInt(R.id.widget_btn_like, "setColorFilter", 0xFFFF4D7D.toInt())
                } else {
                    views.setImageViewResource(R.id.widget_btn_like, R.drawable.ic_widget_heart_outline)
                    views.setInt(R.id.widget_btn_like, "setColorFilter", controlIconColor)
                }
            } else {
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
        }

        // 6. Progress bar (Wavy / Dotted / Pill) + Timestamps (Aurora & Glass)
        if (variant == WidgetVariant.AURORA || variant == WidgetVariant.GLASS) {
            if (state.showProgress) {
                views.setViewVisibility(R.id.widget_progress_bar, View.VISIBLE)
                views.setImageViewBitmap(
                    R.id.widget_progress_bar,
                    createProgressBitmap(
                        width = 480,
                        height = 28,
                        progress = state.progress,
                        progressStyle = state.progressStyle,
                        fillColor = effectiveAccent,
                        trackColor = if (isLight) 0x24000000 else 0x38FFFFFF,
                    ),
                )
                if (state.showTimestamps) {
                    views.setViewVisibility(R.id.widget_time_row, View.VISIBLE)
                    views.setTextViewText(R.id.widget_time_elapsed, formatDurationMs(state.positionMs))
                    views.setTextViewText(R.id.widget_time_total, formatDurationMs(state.durationMs))
                    views.setTextColor(R.id.widget_time_elapsed, artistColor)
                    views.setTextColor(R.id.widget_time_total, artistColor)
                } else {
                    views.setViewVisibility(R.id.widget_time_row, View.GONE)
                }
            } else {
                views.setViewVisibility(R.id.widget_progress_bar, View.GONE)
                views.setViewVisibility(R.id.widget_time_row, View.GONE)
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

    private fun createRoundedTileBitmap(
        width: Int,
        height: Int,
        radius: Float,
        fillColor: Int,
        borderColor: Int,
    ): Bitmap {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(1.5f, 1.5f, width - 1.5f, height - 1.5f)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = fillColor }
        canvas.drawRoundRect(rect, radius, radius, paint)
        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2f
            color = borderColor
        }
        canvas.drawRoundRect(rect, radius, radius, border)
        return bmp
    }

    private fun createBentoInnerCardBitmap(
        width: Int,
        height: Int,
        radius: Float,
        baseColor: Int,
        borderColor: Int,
        accentStart: Int,
        accentEnd: Int,
    ): Bitmap {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(1.5f, 1.5f, width - 1.5f, height - 1.5f)
        canvas.drawRoundRect(rect, radius, radius, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = baseColor })
        val gradPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(0f, 0f, width.toFloat(), height.toFloat(), accentStart, accentEnd, Shader.TileMode.CLAMP)
        }
        canvas.drawRoundRect(rect, radius, radius, gradPaint)
        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2f
            color = borderColor
        }
        canvas.drawRoundRect(rect, radius, radius, border)
        return bmp
    }

    private fun createUpNextThumbBitmap(
        source: Bitmap?,
        sizePx: Int,
        radiusPx: Float,
        alphaFactor: Float,
        accentStart: Int,
        accentEnd: Int,
    ): Bitmap {
        val base = createRoundedArtworkBitmap(source, sizePx, radiusPx, accentStart, accentEnd)
        val out = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            alpha = (alphaFactor * 255f).toInt().coerceIn(40, 220)
        }
        canvas.drawBitmap(base, 0f, 0f, paint)
        base.recycle()

        // Subtle play circle overlay
        val cx = sizePx / 2f
        val cy = sizePx / 2f
        canvas.drawCircle(cx, cy, sizePx * 0.22f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x77000000 })
        val tri = Path().apply {
            val r = sizePx * 0.11f
            moveTo(cx - r * 0.45f, cy - r * 0.85f)
            lineTo(cx + r * 0.95f, cy)
            lineTo(cx - r * 0.45f, cy + r * 0.85f)
            close()
        }
        canvas.drawPath(tri, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xE6FFFFFF.toInt() })
        return out
    }

    private fun bindStyledText(
        context: Context,
        views: RemoteViews,
        textViewId: Int,
        bitmapViewId: Int,
        text: String,
        color: Int,
        fontStyle: String,
        textSizePx: Float,
        bold: Boolean,
        centered: Boolean,
        visible: Boolean,
    ) {
        if (!visible) {
            views.setViewVisibility(textViewId, View.GONE)
            views.setViewVisibility(bitmapViewId, View.GONE)
            return
        }
        if (fontStyle == "modern") {
            views.setViewVisibility(textViewId, View.VISIBLE)
            views.setViewVisibility(bitmapViewId, View.GONE)
            views.setTextViewText(textViewId, text)
            views.setTextColor(textViewId, color)
            return
        }

        views.setViewVisibility(textViewId, View.GONE)
        views.setViewVisibility(bitmapViewId, View.VISIBLE)
        val typeface = loadWidgetTypeface(context, fontStyle, bold)
        val bmp = renderTextBitmap(
            text = text,
            typeface = typeface,
            textSizePx = textSizePx,
            color = color,
            widthPx = 560,
            centered = centered,
        )
        views.setImageViewBitmap(bitmapViewId, bmp)
    }

    private fun loadWidgetTypeface(context: Context, fontStyle: String, bold: Boolean): Typeface {
        val key = "$fontStyle:$bold"
        typefaceCache[key]?.let { return it }
        val loaded = try {
            when (fontStyle) {
                "nothing_dots" -> Typeface.createFromAsset(context.assets, "fonts/DotGothic16-Regular.ttf")
                "retro_pixel" -> Typeface.createFromAsset(
                    context.assets,
                    if (bold) "fonts/Silkscreen-Bold.ttf" else "fonts/Silkscreen-Regular.ttf",
                )
                "mono" -> Typeface.create(Typeface.MONOSPACE, if (bold) Typeface.BOLD else Typeface.NORMAL)
                else -> Typeface.create(Typeface.SANS_SERIF, if (bold) Typeface.BOLD else Typeface.NORMAL)
            }
        } catch (_: Throwable) {
            Typeface.create(Typeface.MONOSPACE, if (bold) Typeface.BOLD else Typeface.NORMAL)
        }
        typefaceCache[key] = loaded
        return loaded
    }

    private fun renderTextBitmap(
        text: String,
        typeface: Typeface,
        textSizePx: Float,
        color: Int,
        widthPx: Int,
        centered: Boolean,
    ): Bitmap {
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            this.typeface = typeface
            this.textSize = textSizePx
            this.color = color
        }
        val fm = paint.fontMetrics
        val heightPx = ((fm.descent - fm.ascent) + 8f).toInt().coerceAtLeast(24)
        val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val ellipsized = TextUtils.ellipsize(text, paint, widthPx.toFloat(), TextUtils.TruncateAt.END).toString()
        val x = if (centered) {
            ((widthPx - paint.measureText(ellipsized)) / 2f).coerceAtLeast(0f)
        } else {
            0f
        }
        canvas.drawText(ellipsized, x, -fm.ascent + 2f, paint)
        return bmp
    }

    private fun formatDurationMs(ms: Long): String {
        val totalSec = (ms / 1000L).coerceIn(0L, 359999L)
        val min = totalSec / 60L
        val sec = totalSec % 60L
        return "$min:${sec.toString().padLeft(2, '0')}"
    }

    private fun String.padLeft(length: Int, padChar: Char): String {
        if (this.length >= length) return this
        return padChar.toString().repeat(length - this.length) + this
    }

    private fun createProgressBitmap(
        width: Int,
        height: Int,
        progress: Float,
        progressStyle: String,
        fillColor: Int,
        trackColor: Int,
    ): Bitmap {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val cy = height / 2f
        val clamped = progress.coerceIn(0.03f, 1f)
        val splitX = (width * clamped).coerceIn(10f, width - 8f)

        when (progressStyle) {
            "pill" -> {
                val barH = 10f
                val top = cy - barH / 2f
                val r = barH / 2f
                canvas.drawRoundRect(RectF(0f, top, width.toFloat(), top + barH), r, r, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = trackColor })
                canvas.drawRoundRect(RectF(0f, top, splitX, top + barH), r, r, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = fillColor })
            }
            "dotted" -> {
                val dotR = 4.4f
                val step = 16f
                val activePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = fillColor }
                val inactivePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = trackColor }
                var x = dotR + 2f
                while (x <= width - dotR - 2f) {
                    val active = x <= splitX
                    canvas.drawCircle(x, cy, if (active) dotR * 1.15f else dotR * 0.85f, if (active) activePaint else inactivePaint)
                    x += step
                }
            }
            else -> {
                // Wavy Material Expressive squiggly progress bar
                val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = trackColor
                    strokeWidth = 5.5f
                    strokeCap = Paint.Cap.ROUND
                    style = Paint.Style.STROKE
                }
                canvas.drawLine(splitX, cy, width - 4f, cy, trackPaint)

                val wavePath = Path()
                val amplitude = height * 0.25f
                val wavelength = 28f
                var x = 2f
                while (x <= splitX) {
                    val y = cy + sin((x / wavelength) * 2.0 * PI).toFloat() * amplitude
                    if (x == 2f) wavePath.moveTo(x, y) else wavePath.lineTo(x, y)
                    x += 2.5f
                }
                val wavePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = fillColor
                    strokeWidth = 6f
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                    style = Paint.Style.STROKE
                }
                canvas.drawPath(wavePath, wavePaint)

                val tipY = cy + sin((splitX / wavelength) * 2.0 * PI).toFloat() * amplitude
                canvas.drawCircle(splitX, tipY, 8.2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = fillColor })
            }
        }
        return bmp
    }
}
