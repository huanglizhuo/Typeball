package com.clothpath.typeball.host

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Shader
import android.view.View
import kotlin.math.asin
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.min
import kotlin.math.roundToInt

private const val PAPER_INK = 0xFF29221D.toInt() // WorkbenchStyle.paperInk, light: the sheet always is.

/**
 * The editable part stays in the text view. Only the portion wrapping behind the platen is
 * projected, using glyphs from that same view. [stock] is the flat sheet behind the text.
 */
class TrialPaperRoll(context: Context) : View(context) {
    private val density = resources.displayMetrics.density
    private val period = TrialTextView.LINE * 5 * density
    private val patchHeight = (320 * density).roundToInt()
    private val tilePaint = Paint()
    private val bandPaint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val shade = Paint()
    private val shift = Matrix()
    private var tile: Bitmap? = null
    private var patch: Bitmap? = null
    private var patchStart = 0f
    private var offset = 0f
    private var source: TrialTextView? = null
    private var phase = 0f
    /** Height of the curl, pixels. */
    var radius = 0
        private set
    /** Source top and height of every destination strip. */
    private var bands = emptyList<FloatArray>()

    val stock: View = object : View(context) {
        override fun onDraw(canvas: Canvas) {
            val shader = tilePaint.shader ?: return
            shift.setTranslate(0f, -phase)
            shader.setLocalMatrix(shift)
            canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), tilePaint)
        }
    }

    fun configure(width: Int, height: Int) {
        if (width <= 0 || height <= 0) return
        radius = min(30 * density, height * 0.18f).toInt()
        visibility = if (radius < 4 * density) INVISIBLE else VISIBLE
        // Move the ruling with the stock, including the strip rolled over the platen.
        val pitch = TrialTextView.LINE * density
        tile = makeTile(width, pitch, (height - 16 * density).mod(pitch), density).also {
            tilePaint.shader = BitmapShader(it, Shader.TileMode.CLAMP, Shader.TileMode.REPEAT)
        }
        patch = null
        stock.invalidate()
        if (radius <= 0) return
        val count = radius
        fun projected(y: Float) = radius - radius * asin((1 - y / radius).coerceIn(0f, 1f))
        bands = List(count) {
            val top = projected(radius * it / count.toFloat())
            floatArrayOf(top, projected(radius * (it + 1) / count.toFloat()) - top)
        }
        shade.shader = LinearGradient(
            0f, 0f, 0f, radius.toFloat(),
            intArrayOf(0x5E695D4B, 0x26695D4B, 0x00695D4B), floatArrayOf(0f, 0.29f, 1f), Shader.TileMode.CLAMP,
        )
    }

    /** [offset] is how far the sheet has moved past the platen, pixels. */
    fun update(text: TrialTextView, offset: Float, inkChanged: Boolean) {
        val tile = tile ?: return
        this.offset = offset
        phase = offset.mod(period.roundToInt().toFloat())
        stock.invalidate()
        if (visibility != VISIBLE || bands.isEmpty()) return
        val top = bands[0][0]
        if (patch == null || source !== text || inkChanged ||
            offset + top < patchStart || offset + radius > patchStart + patchHeight
        ) {
            source = text
            val step = 128 * density
            patchStart = floor((offset + top - 32 * density) / step) * step
            val bitmap = patch?.takeIf { it.width == tile.width }
                ?: Bitmap.createBitmap(tile.width, patchHeight, Bitmap.Config.ARGB_8888)
            patch = bitmap
            val canvas = Canvas(bitmap)
            canvas.translate(0f, -patchStart)
            val tall = tile.height.toFloat()
            var y = floor(patchStart / tall) * tall
            while (y < patchStart + patchHeight) {
                canvas.drawBitmap(tile, 0f, y, null)
                y += tall
            }
            text.drawGlyphs(canvas, PAPER_INK, floor(patchStart).toInt(), ceil(patchStart).toInt() + patchHeight)
        }
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        val bitmap = patch ?: return
        var index = 0
        for ((top, height) in bands) {
            val y = index.toFloat()
            index++
            if (height <= 0) continue
            canvas.save()
            canvas.clipRect(0f, y, width.toFloat(), y + 1)
            canvas.translate(0f, y)
            canvas.scale(1f, 1 / height)
            canvas.translate(0f, -(offset + top - patchStart))
            canvas.drawBitmap(bitmap, 0f, 0f, bandPaint)
            canvas.restore()
        }
        canvas.drawRect(0f, 0f, width.toFloat(), radius.toFloat(), shade)
    }

    companion object {
        /** Five ruled lines of paper, [pitch] pixels apart; [first] is the offset of the first rule. */
        fun makeTile(width: Int, pitch: Float, first: Float, density: Float): Bitmap {
            val period = pitch * 5
            val tall = period.roundToInt()
            val bitmap = Bitmap.createBitmap(width, tall, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            canvas.drawColor(WorkbenchStyle.Trial.paper)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            paint.color = 0x30737A80
            for (line in 0 until 5) {
                val y = first + line * pitch
                canvas.drawRect(0f, y, width.toFloat(), y + 0.43f * density, paint)
            }
            paint.color = 0x5CB76446
            val margin = min(34 * density, width * 0.093f)
            for ((x, w) in listOf(0f to 0.74f, 2f to 0.29f)) {
                canvas.drawRect(margin + x * density, 0f, margin + (x + w) * density, tall.toFloat(), paint)
            }
            var seed = 137u
            fun sample(): Float {
                seed = seed * 1664525u + 1013904223u
                return seed.toFloat() / UInt.MAX_VALUE.toFloat()
            }
            paint.color = 0x08000000
            repeat((width / density * TrialTextView.LINE * 5 / 5).toInt()) {
                val x = sample() * width
                val y = sample() * period
                canvas.drawRect(x, y, x + 0.7f * density, y + 0.5f * density, paint)
            }
            return bitmap
        }
    }
}
