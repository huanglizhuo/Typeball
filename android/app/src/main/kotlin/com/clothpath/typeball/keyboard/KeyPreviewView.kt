package com.clothpath.typeball.keyboard

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.view.View
import com.clothpath.typeball.core.LayoutRect
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * R20: every visible key preview, drawn on one view that covers the container. It takes
 * no touches, is silent for TalkBack, and showing a plate is a redraw, never a layout.
 */
internal class KeyPreviewView(context: Context) : View(context) {
    /** [frame] is in points, in this view. */
    data class Plate(val frame: LayoutRect, val text: String)

    var plates: List<Plate> = emptyList()
        set(value) {
            if (field == value) return
            field = value
            invalidate()
        }

    var colors = KeyboardColors.LIGHT
        set(value) {
            field = value
            backs.clear()
            invalidate()
        }

    private val density = resources.displayMetrics.density
    private val paint = bitmapPaint()
    private val rect = RectF()
    /** The plate with its border and shadow, drawn once per size in pixels. */
    private val backs = HashMap<Pair<Int, Int>, Bitmap>()
    private val margin = ceil(SHADOW_ROOM * density).toInt()

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) = backs.clear()

    override fun onDraw(canvas: Canvas) {
        for (plate in plates) {
            val frame = plate.frame
            val left = (frame.minX * density).roundToInt()
            val top = (frame.minY * density).roundToInt()
            val width = (frame.width * density).roundToInt()
            val height = (frame.height * density).roundToInt()
            if (width <= 0 || height <= 0) continue
            val back = backs.getOrPut(width to height) { drawBack(width, height) }
            canvas.drawBitmap(back, (left - margin).toFloat(), (top - margin).toFloat(), null)

            val font = IosFont.legend(context)
            var size = 0.58f * height
            // CJK is already 1 em wide; the width calibration is for Latin, as on the key face.
            val cjk = plate.text[0].code >= 0x2e80
            fun apply() {
                font.apply(paint, size)
                if (cjk) paint.textScaleX = 1f
            }
            apply()
            val room = width * 0.8f
            val measured = paint.measureText(plate.text)
            if (measured > room) {
                size *= room / measured
                apply()
            }
            paint.color = colors.plateInk
            paint.textAlign = Paint.Align.CENTER
            canvas.drawText(plate.text, left + width / 2f, font.baseline(top + height / 2f, size), paint)
        }
    }

    /** Software bitmap: setShadowLayer on shapes needs it before API 28. */
    private fun drawBack(width: Int, height: Int): Bitmap {
        val bitmap = Bitmap.createBitmap(width + 2 * margin, height + 2 * margin, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        rect.set(margin.toFloat(), margin.toFloat(), (margin + width).toFloat(), (margin + height).toFloat())
        val radius = min(8 * density, min(width, height) / 2f)
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = colors.plate
            // Blur 4 pt is a sigma of 2 pt; Android: sigma = 0.57735 * radius + 0.5 px.
            setShadowLayer(max(0.01f, (2 * density - 0.5f) / 0.57735f), 0f, 1.5f * density, rgb(0, 0.28f))
        }
        canvas.drawRoundRect(rect, radius, radius, fill)
        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 0.75f * density
            color = colors.plateBorder
        }
        rect.inset(border.strokeWidth / 2, border.strokeWidth / 2)
        canvas.drawRoundRect(rect, radius, radius, border)
        return bitmap
    }

    private companion object {
        /** Points around the plate that hold its shadow. */
        const val SHADOW_ROOM = 8f
    }
}
