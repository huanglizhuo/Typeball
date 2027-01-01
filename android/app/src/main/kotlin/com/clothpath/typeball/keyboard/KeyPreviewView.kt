package com.clothpath.typeball.keyboard

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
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
    /** [frame] is in points, in this view. R69: [group] is the nine-key's letters, small under the character. */
    data class Plate(val frame: LayoutRect, val text: String, val group: String? = null)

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
    /** R69.6: the ink of the plate's two lines, to centre them. */
    private val bounds = Rect()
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

            val font = IosFont.semibold // sans-serif-medium
            val letter = plate.text.length == 1 && plate.text[0] in 'a'..'z'
            var size = (if (letter) 30f else 28f) * density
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
            val group = plate.group
            val middle = top + height / 2f
            if (group == null) {
                val baseline = if (letter) middle + 7.4f * density else font.baseline(middle - 1.5f * density, size)
                canvas.drawText(plate.text, left + width / 2f, baseline, paint)
                continue
            }
            // R69.6: a nine-key's capital centred on its ink and the group under it, each clear of the skirt
            // (the face ends 5.4 above the plate's bottom), whatever the keyboard's orientation.
            val centre = left + width / 2f
            paint.getTextBounds(plate.text, 0, plate.text.length, bounds)
            canvas.drawText(plate.text, centre, top + height * 0.37f - (bounds.top + bounds.bottom) / 2f, paint)
            size = 10.5f * density
            apply()
            val wide = paint.measureText(group)
            if (wide > room) {
                size *= room / wide
                apply()
            }
            paint.color = rgb(colors.plateInk and 0xffffff, 0.64f)
            paint.getTextBounds(group, 0, group.length, bounds)
            canvas.drawText(group, centre, top + height * 0.74f - (bounds.top + bounds.bottom) / 2f, paint)
        }
    }

    /**
     * A keycap with one soft shadow: skirt, face and a highlight on the face's top edge.
     * Software bitmap: setShadowLayer on shapes needs it before API 28.
     */
    private fun drawBack(width: Int, height: Int): Bitmap {
        val bitmap = Bitmap.createBitmap(width + 2 * margin, height + 2 * margin, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val left = margin.toFloat()
        val top = margin.toFloat()
        rect.set(left, top, left + width, top + height)
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = colors.plateSkirtTop
            // Blur 9 pt is a sigma of 4.5 pt; Android: sigma = 0.57735 * radius + 0.5 px.
            setShadowLayer(max(0.01f, (4.5f * density - 0.5f) / 0.57735f), 0f, 3.5f * density, colors.plateShadow)
        }
        canvas.drawRoundRect(rect, 8.5f * density, 8.5f * density, fill)
        fill.clearShadowLayer()
        fill.color = Color.BLACK
        fill.shader = LinearGradient(
            0f, top, 0f, top + height,
            intArrayOf(colors.plateSkirtTop, colors.plateFaceBottom, colors.plateFaceTop, colors.plateSkirtBottom),
            floatArrayOf(0f, 0.2f, 0.75f, 1f), Shader.TileMode.CLAMP,
        )
        canvas.drawRoundRect(rect, 8.5f * density, 8.5f * density, fill)
        rect.set(left + 3.2f * density, top + 2.6f * density, left + width - 3.2f * density, top + height - 5.4f * density)
        fill.shader = LinearGradient(
            0f, top, 0f, top + height, colors.plateFaceTop, colors.plateFaceBottom, Shader.TileMode.CLAMP,
        )
        canvas.drawRoundRect(rect, 6.3f * density, 6.3f * density, fill)
        val highlight = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 0.7f * density
            color = Color.BLACK
            shader = LinearGradient(
                0f, top, 0f, top + height * 0.5f, colors.plateHighlight, colors.plateHighlight and 0xffffff,
                Shader.TileMode.CLAMP,
            )
        }
        canvas.drawRoundRect(rect, 6.3f * density, 6.3f * density, highlight)
        return bitmap
    }

    private companion object {
        /** Points around the plate that hold its shadow. */
        const val SHADOW_ROOM = 14f
    }
}
