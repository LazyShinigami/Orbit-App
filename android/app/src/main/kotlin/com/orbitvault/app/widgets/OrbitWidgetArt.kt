package com.orbitvault.app.widgets

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import kotlin.math.max
import kotlin.math.min

/**
 * Draws the rich visualisations used by the redesigned widgets. RemoteViews has
 * no custom canvas, so each ring, chart, heatmap and photo collage is rendered
 * to a bitmap here and placed in an ImageView.
 */
object OrbitWidgetArt {
    enum class ChartMode { BARS, DOTS }

    private fun bold() = Typeface.create("sans-serif", Typeface.BOLD)
    private fun medium() = Typeface.create("sans-serif-medium", Typeface.NORMAL)

    fun ring(
        context: Context,
        progress: Float,
        accent: Int,
        track: Int,
        fill: Int,
        titleColor: Int,
        captionColor: Int,
        title: String,
        caption: String,
        segments: Int = 48,
    ): Bitmap {
        val size = 512
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val center = size / 2f
        val radius = size * 0.405f
        val stroke = size * 0.052f

        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
        }
        val count = segments.coerceIn(7, 72)
        val sweep = 360f / count
        val completed = (progress.coerceIn(0f, 1f) * count).toInt()
        for (index in 0 until count) {
            paint.color = if (index < completed) accent else track
            canvas.drawArc(
                RectF(center - radius, center - radius, center + radius, center + radius),
                -90f + index * sweep + sweep * 0.12f,
                sweep * 0.76f,
                false,
                paint,
            )
        }

        val inner = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            shader = LinearGradient(
                center - radius,
                center - radius,
                center + radius,
                center + radius,
                fill,
                adjustAlpha(fill, 0.55f),
                Shader.TileMode.CLAMP,
            )
        }
        canvas.drawCircle(center, center, radius - stroke * 1.35f, inner)

        val titlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = titleColor
            textAlign = Paint.Align.CENTER
            typeface = bold()
            textSize = if (title.length > 5) size * 0.17f else size * 0.22f
        }
        val captionPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = captionColor
            textAlign = Paint.Align.CENTER
            typeface = medium()
            textSize = size * 0.052f
            letterSpacing = 0.08f
        }
        val titleY = center + titlePaint.textSize * 0.32f
        canvas.drawText(title, center, titleY, titlePaint)
        if (caption.isNotBlank()) {
            canvas.drawText(caption.uppercase(), center, titleY + size * 0.085f, captionPaint)
        }
        return bitmap
    }

    fun bars(
        context: Context,
        values: List<Int>,
        labels: List<String>,
        accent: Int,
        track: Int,
        textColor: Int,
        mutedColor: Int,
        mode: ChartMode = ChartMode.BARS,
    ): Bitmap {
        val width = 960
        val height = 300
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val left = 12f
        val right = width - 12f
        val top = 26f
        val bottom = height - 46f
        val slot = (right - left) / max(values.size, 1)
        val maxValue = max(values.maxOrNull() ?: 0, 1)

        val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = adjustAlpha(mutedColor, 0.28f)
            strokeWidth = 2f
        }
        canvas.drawLine(left, bottom, right, bottom, line)

        val barPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        val valuePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = mutedColor
            textAlign = Paint.Align.CENTER
            typeface = medium()
            textSize = 20f
        }
        val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = mutedColor
            textAlign = Paint.Align.CENTER
            typeface = medium()
            textSize = 21f
        }
        val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = accent
        }
        val dotTrack = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = track
        }
        val dotLine = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = adjustAlpha(accent, 0.4f)
            strokeWidth = 4f
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }

        if (mode == ChartMode.DOTS) {
            val points = mutableListOf<Pair<Float, Float>>()
            for (index in values.indices) {
                val x = left + slot * index + slot / 2f
                val ratio = values[index].toFloat() / maxValue
                val y = bottom - ratio * (bottom - top)
                points += x to y
            }
            for (index in 1 until points.size) {
                canvas.drawLine(points[index - 1].first, points[index - 1].second, points[index].first, points[index].second, dotLine)
            }
            for (index in points.indices) {
                val (x, y) = points[index]
                canvas.drawCircle(x, y, 15f, dotTrack)
                canvas.drawCircle(x, y, 10f, dotPaint)
            }
        } else {
            for (index in values.indices) {
                val value = values[index]
                val ratio = value.toFloat() / maxValue
                val barHeight = max(10f, ratio * (bottom - top))
                val barWidth = slot * 0.48f
                val leftBar = left + slot * index + (slot - barWidth) / 2f
                val topBar = bottom - barHeight
                barPaint.shader = LinearGradient(
                    leftBar,
                    topBar,
                    leftBar,
                    bottom,
                    accent,
                    adjustAlpha(accent, 0.58f),
                    Shader.TileMode.CLAMP,
                )
                canvas.drawRoundRect(RectF(leftBar, topBar, leftBar + barWidth, bottom), 9f, 9f, barPaint)
                if (value > 0) {
                    canvas.drawText(compact(value), leftBar + barWidth / 2f, topBar - 7f, valuePaint)
                }
            }
        }

        for (index in labels.indices) {
            val x = left + slot * index + slot / 2f
            canvas.drawText(labels[index].uppercase(), x, height - 14f, labelPaint)
        }
        return bitmap
    }

    fun heatmap(
        context: Context,
        values: List<Int>,
        labels: List<String>,
        accent: Int,
        track: Int,
        textColor: Int,
        mutedColor: Int,
    ): Bitmap {
        val width = 960
        val height = 260
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val left = 18f
        val right = width - 18f
        val top = 18f
        val cellHeight = 150f
        val slot = (right - left) / max(values.size, 1)
        val maxValue = max(values.maxOrNull() ?: 0, 1)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = mutedColor
            textAlign = Paint.Align.CENTER
            typeface = medium()
            textSize = 22f
        }
        val valuePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = textColor
            textAlign = Paint.Align.CENTER
            typeface = bold()
            textSize = 24f
        }
        for (index in values.indices) {
            val intensity = 0.12f + 0.88f * (values[index].toFloat() / maxValue)
            val cell = RectF(
                left + slot * index + slot * 0.15f,
                top + cellHeight * (1f - intensity) * 0.55f,
                left + slot * index + slot * 0.85f,
                top + cellHeight,
            )
            paint.color = if (values[index] <= 0) track else blend(adjustAlpha(accent, 0.35f), accent, intensity)
            canvas.drawRoundRect(cell, 13f, 13f, paint)
            canvas.drawText(
                values[index].toString(),
                cell.centerX(),
                cell.centerY() + 8f,
                valuePaint,
            )
            canvas.drawText(
                labels.getOrElse(index) { "" }.uppercase(),
                cell.centerX(),
                top + cellHeight + 34f,
                labelPaint,
            )
        }
        return bitmap
    }

    fun collage(
        context: Context,
        bitmaps: List<Bitmap?>,
        accent: Int,
        track: Int,
    ): Bitmap {
        val width = 960
        val height = 360
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val gap = 10f
        val available = bitmaps.filterNotNull()
        if (available.isEmpty()) {
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            paint.shader = LinearGradient(0f, 0f, width.toFloat(), height.toFloat(), adjustAlpha(accent, 0.3f), track, Shader.TileMode.CLAMP)
            canvas.drawRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), 22f, 22f, paint)
            return bitmap
        }
        val clips = mutableListOf<RectF>()
        when (available.size) {
            1 -> clips += RectF(0f, 0f, width.toFloat(), height.toFloat())
            2 -> {
                val half = (width - gap) / 2f
                clips += RectF(0f, 0f, half, height.toFloat())
                clips += RectF(half + gap, 0f, width.toFloat(), height.toFloat())
            }
            3 -> {
                val big = width * 0.6f
                val small = width - big - gap
                clips += RectF(0f, 0f, big, height.toFloat())
                clips += RectF(big + gap, 0f, width.toFloat(), (height - gap) / 2f)
                clips += RectF(big + gap, (height + gap) / 2f, width.toFloat(), height.toFloat())
            }
            else -> {
                val halfW = (width - gap) / 2f
                val halfH = (height - gap) / 2f
                clips += RectF(0f, 0f, halfW, halfH)
                clips += RectF(halfW + gap, 0f, width.toFloat(), halfH)
                clips += RectF(0f, halfH + gap, halfW, height.toFloat())
                clips += RectF(halfW + gap, halfH + gap, width.toFloat(), height.toFloat())
            }
        }
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { isFilterBitmap = true }
        for (index in clips.indices) {
            val photo = available[index % available.size]
            val dst = clips[index]
            val path = Path().apply { addRoundRect(dst, 18f, 18f, Path.Direction.CW) }
            canvas.save()
            canvas.clipPath(path)
            val srcRatio = photo.width.toFloat() / photo.height
            val dstRatio = dst.width() / dst.height()
            val src: Rect = if (srcRatio > dstRatio) {
                val newWidth = (photo.height * dstRatio).toInt()
                val x = (photo.width - newWidth) / 2
                Rect(x, 0, x + newWidth, photo.height)
            } else {
                val newHeight = (photo.width / dstRatio).toInt()
                val y = (photo.height - newHeight) / 2
                Rect(0, y, photo.width, y + newHeight)
            }
            canvas.drawBitmap(photo, src, dst, paint)
            canvas.restore()
        }
        return bitmap
    }

    private fun compact(value: Int): String = when {
        value >= 10000 -> String.format(java.util.Locale.getDefault(), "%.0fk", value / 1000f)
        value >= 1000 -> String.format(java.util.Locale.getDefault(), "%.1fk", value / 1000f)
        else -> "$value"
    }

    private fun adjustAlpha(color: Int, factor: Float): Int {
        val alpha = (Color.alpha(color) * factor.coerceIn(0f, 1f)).toInt()
        return Color.argb(alpha, Color.red(color), Color.green(color), Color.blue(color))
    }

    private fun blend(from: Int, to: Int, ratio: Float): Int {
        val t = ratio.coerceIn(0f, 1f)
        return Color.argb(
            (Color.alpha(from) + (Color.alpha(to) - Color.alpha(from)) * t).toInt(),
            (Color.red(from) + (Color.red(to) - Color.red(from)) * t).toInt(),
            (Color.green(from) + (Color.green(to) - Color.green(from)) * t).toInt(),
            (Color.blue(from) + (Color.blue(to) - Color.blue(from)) * t).toInt(),
        )
    }
}
