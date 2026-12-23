package com.clothpath.typeball.keyboard

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.graphics.Shader
import androidx.core.content.ContextCompat
import com.clothpath.typeball.R
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.LayoutRect
import com.clothpath.typeball.data.TypewriterSkin
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** The fixed sockets, cast shadows and formed badge share one Cycles pass. */
internal class SelectricChassis(private val context: Context) {
    private val paint = bitmapPaint()
    private val gradient = Paint()
    private val rect = RectF()
    private var housing = "housing"
    private var rimHeight = 0f
    private var rimBottom = 0f
    private var well: Bitmap? = null
    private var wellKey = ""
    var coversDividers = false

    fun setHousing(showsSideKey: Boolean) {
        housing = if (showsSideKey) "housing" else "housing-wide"
    }

    /**
     * Feather the ends of the metal into the lighter ivory rim, outside the switch
     * openings and candidate strip. The app has a continuous lower deck.
     */
    private fun finishEdges(width: Float, height: Float, extendsBelowKeys: Boolean) {
        val bottom = if (extendsBelowKeys) EDGE and 0xffffff else EDGE
        if (height == rimHeight && bottom.toFloat() == rimBottom) return
        rimHeight = height
        rimBottom = bottom.toFloat()
        val clear = EDGE and 0xffffff
        gradient.shader = LinearGradient(
            0f, 0f, 0f, height, intArrayOf(EDGE, clear, clear, bottom),
            floatArrayOf(0f, 4.5f / 324, 314f / 324, 1f), Shader.TileMode.CLAMP
        )
    }

    /** [casting] and [bedMaxY] are in points; [width] is the container's, in points. */
    fun draw(canvas: Canvas, skin: TypewriterSkin, casting: LayoutRect, bedMaxY: Float, extendsBelowKeys: Boolean, density: Float) {
        rect.set(casting, density)
        if (rect.isEmpty) return
        canvas.drawArt(Art.load(context, skin, housing), rect, paint)
        val height = bedMaxY * density
        if (height <= 0) return
        finishEdges(rect.width(), height, extendsBelowKeys)
        canvas.drawRect(0f, 0f, rect.width(), height, gradient)
        val w = rect.width().roundToInt()
        val h = (height * 38 / 324).roundToInt()
        if (w <= 0 || h <= 0) return
        val key = "$w,$h,$coversDividers"
        if (key != wellKey) {
            wellKey = key
            well = drawWell(w, h, rect.width(), height * 38 / 324)
        }
        canvas.drawBitmap(well!!, 0f, 0f, null)
    }

    /**
     * Match the aperture in the 1170 × 1260 housing pass. Draw the recess below the labels
     * and only when the size changes, never per keystroke. Software bitmap: the blur needs it.
     */
    private fun drawWell(width: Int, height: Int, exactWidth: Float, exactHeight: Float): Bitmap {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val sx = exactWidth / 390
        val sy = exactHeight / 38
        canvas.scale(sx, sy)
        val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        if (coversDividers) {
            // Paint the strip's paper over its two printed slot dividers, under the shade.
            fill.color = rgb(0xe1dcd2)
            for (x in listOf(154f, 257f)) canvas.drawRect(x - 2, 9f, x + 2, 29f, fill)
        }
        val aperture = RectF(12.7f, 4.5f, 377.3f, 33.5f)
        val edge = Path().apply { addRoundRect(aperture, 6f, 6f, Path.Direction.CW) }
        // A narrow illuminated lower lip and an occluded upper wall.
        fill.style = Paint.Style.STROKE
        fill.strokeWidth = 0.72f
        fill.color = rgb(0xfffae8, 0.62f)
        canvas.save()
        canvas.translate(0f, 0.52f)
        canvas.drawPath(edge, fill)
        canvas.restore()

        // The inner shadows: a ring around the aperture, blurred into it.
        val outside = Path(edge).apply {
            addRect(RectF(aperture).apply { inset(-12f, -12f) }, Path.Direction.CW)
            fillType = Path.FillType.EVEN_ODD
        }
        val shade = 0x3b2917
        val layer = canvas.saveLayer(null, null)
        val shadow = Paint(Paint.ANTI_ALIAS_FLAG)
        // CGContext offsets and blurs are in points (not scaled with the CTM);
        // its blur is twice the Gaussian sigma.
        val dp = context.resources.displayMetrics.density
        for ((offset, blur, alpha) in listOf(Triple(2.1f, 3.5f, 0.43f), Triple(0.65f, 0.9f, 0.36f))) {
            shadow.color = rgb(shade, alpha)
            val sigma = blur * dp / 2 / sx // the mask filter is scaled by the matrix
            // BlurMaskFilter: sigma = 0.57735 * radius + 0.5, in device pixels.
            shadow.maskFilter = BlurMaskFilter(max(0.01f, (sigma - 0.5f) / 0.57735f), BlurMaskFilter.Blur.NORMAL)
            canvas.save()
            canvas.translate(0f, offset * dp / sy)
            canvas.drawPath(outside, shadow)
            canvas.restore()
        }
        // Keep only what falls inside the aperture, with an antialiased edge.
        val mask = Paint(Paint.ANTI_ALIAS_FLAG).apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_OUT) }
        val surround = Path(edge).apply { toggleInverseFillType() }
        canvas.drawPath(surround, mask)
        canvas.restoreToCount(layer)
        return bitmap
    }

    companion object {
        val ENAMEL = rgb(0xc0b8ac)
        val EDGE = rgb(0xd9cdbf)
        const val DOCK_RADIUS = 27f
    }
}

/** One key cap: the ten rendered travel frames with its legend, symbol and latch lamp. */
internal class SelectricKeycap(private val context: Context, private var shape: Shape, private val skin: TypewriterSkin) {
    internal enum class Shape(val art: String) {
        IVORY("ivory"), HOME("home"), SHIFT("shift"), MODE("mode"), GLOBE("globe"), SPACE("space"),
        ENTER("return"), WIDE_SPACE("space-wide");

        companion object {
            operator fun invoke(slot: Int) = when (slot) {
                13, 16 -> HOME
                19, 27 -> SHIFT
                28 -> MODE
                29 -> GLOBE
                30 -> SPACE
                31 -> ENTER
                else -> IVORY
            }
        }
    }

    /** An SF Symbol's image size and ink box (points, medium 17pt) and our vector's ink box (24-unit viewport). */
    internal class Symbol(val drawable: Int, val width: Float, val height: Float, val ink: RectF, val art: RectF)

    private var frames = frames(context, skin, shape)
    var isHidden = false
    private var legend: String? = null
    private var symbol: Symbol? = null
    private var latchVisible = false
    private var latched = false
    private var latchColor = rgb(0x172832)
    private var depth = 0f
    private val ink get() = rgb(if (shape == Shape.IVORY || shape == Shape.HOME) 0x19292e else 0xf7f3eb)
    private val paint = bitmapPaint()
    private val rect = RectF()

    fun setSpaceWidth(wide: Boolean) {
        frames = frames(context, skin, if (wide) Shape.WIDE_SPACE else Shape.SPACE)
    }

    fun setLatch(active: Boolean): Boolean {
        val color = rgb(if (active) 0xff833d else 0x172832)
        if (latched == active && latchColor == color) return false
        latched = active
        latchColor = color
        return true
    }

    fun configure(id: String, legend: String) {
        latchVisible = id == FunctionKeyID.shift
        symbol = when (id) {
            FunctionKeyID.shift -> if (legend == "⇪") CAPSLOCK else SHIFT
            FunctionKeyID.delete -> DELETE
            FunctionKeyID.nextKeyboard -> GLOBE
            FunctionKeyID.`return` -> if (legend == "⏎") RETURN else null
            else -> null
        }
        this.legend = if (symbol == null && id != FunctionKeyID.space) legend else null
    }

    fun press(depth: Float): Boolean {
        if (depth == this.depth) return false
        this.depth = depth
        return true
    }

    /** [face] is the key's layout rectangle in points. */
    fun draw(canvas: Canvas, face: LayoutRect, density: Float) {
        if (isHidden || face.isEmpty || frames.size != 10) return
        val w = face.width
        val h = face.height
        val gutter = frames[0].width / 3f - 2
        val outsetX = w / gutter
        val outsetY = 2.05f * h / 43.9f
        rect.set(
            (face.minX - outsetX) * density, (face.minY - outsetY) * density,
            (face.maxX + outsetX) * density, (face.maxY + outsetY) * density
        )
        val shown = max(depth, if (latched && latchVisible) 0.65f else -0.065f)
        val phase = min(9f, max(0f, 1 + if (shown < 0) shown / 0.065f else shown * 8))
        val frame = phase.toInt()
        paint.alpha = 255
        canvas.drawArt(frames[frame], rect, paint)
        paint.alpha = ((phase - frame) * 255).roundToInt()
        if (paint.alpha > 0) canvas.drawArt(frames[min(9, frame + 1)], rect, paint)
        paint.alpha = 255

        // Project the pitched stem and the height of the inlay into camera space.
        val travel = (0.55f + 1.36f * shown) * h / 43.9f
        val side = min(w, h)
        val centerX = face.midX * density
        val centerY = (face.midY + travel) * density
        legend?.let { drawLegend(canvas, it, side, w, h, centerX, centerY, density) }
        symbol?.let { drawSymbol(canvas, it, side, w, centerX, centerY, density) }
        if (latchVisible) {
            paint.color = latchColor
            canvas.drawCircle(
                (face.minX + 0.214f * w) * density, (face.minY + h * 0.25f + travel) * density, 1.6f * density, paint
            )
            paint.color = -0x1000000
        }
    }

    private fun drawLegend(canvas: Canvas, text: String, side: Float, w: Float, h: Float, x: Float, y: Float, density: Float) {
        val multi = text.codePointCount(0, text.length) > 1
        val size = minOf(23f, side * 0.46f, h * 0.34f)
        val font = if (multi) IosFont.bold else IosFont.legend(context)
        var points = if (multi) min(19f, size * 1.17f) else size
        font.apply(paint, points * density)
        // adjustsFontSizeToFitWidth, minimumScaleFactor 0.6
        val room = max(1f, w * 0.8f) * density
        val width = paint.measureText(text)
        if (width > room) {
            points *= max(0.6f, room / width)
            font.apply(paint, points * density)
        }
        paint.color = ink
        paint.textAlign = Paint.Align.CENTER
        // 中/英: Noto CJK sits higher than PingFang.
        val drop = if (text[0].code >= 0x2e80) 0.8f * density else 0f
        canvas.drawText(text, x, font.baseline(y, points * density) + drop, paint)
        paint.color = -0x1000000
    }

    private fun drawSymbol(canvas: Canvas, symbol: Symbol, side: Float, w: Float, x: Float, y: Float, density: Float) {
        val iconSize = min(26f, side * 0.49f)
        val scale = min(min(w - 9, iconSize * 1.32f) / symbol.width, iconSize / symbol.height) * density
        // Where the ink lands inside the aspect-fitted symbol image.
        val left = x + (symbol.ink.left - symbol.width / 2) * scale
        val top = y + (symbol.ink.top - symbol.height / 2) * scale
        val sx = symbol.ink.width() * scale / symbol.art.width()
        val sy = symbol.ink.height() * scale / symbol.art.height()
        val drawable = ContextCompat.getDrawable(context, symbol.drawable)!!.mutate()
        drawable.setTint(ink)
        drawable.setBounds(0, 0, 240, 240)
        canvas.save()
        canvas.translate(left - symbol.art.left * sx, top - symbol.art.top * sy)
        canvas.scale(sx / 10, sy / 10)
        drawable.draw(canvas)
        if (symbol === RETURN) canvas.drawPath(returnHook, hookPaint.apply { color = ink })
        canvas.restore()
    }

    companion object {
        private val cache = HashMap<String, List<Bitmap>>()

        // SF "return" turns back left at the top of its stem; ic_return lacks that stroke.
        // Coordinates are the vector's 24-unit viewport times ten.
        private val returnHook = Path().apply { moveTo(135f, 55f); lineTo(185f, 55f); quadTo(200f, 55f, 200f, 70f) }
        private val hookPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 18f
            strokeCap = Paint.Cap.ROUND
        }

        private fun frames(context: Context, skin: TypewriterSkin, shape: Shape): List<Bitmap> = synchronized(cache) {
            cache.getOrPut(skin.artwork("key-" + shape.art, "png")) {
                val strip = Art.load(context, skin, "key-" + shape.art)
                check(strip.height % 10 == 0) { "Missing Selectric key strip ${shape.art}" }
                val h = strip.height / 10
                List(10) { Bitmap.createBitmap(strip, 0, h * it, strip.width, h) }
            }
        }

        fun keybed(context: Context, skin: TypewriterSkin) = List(32) { SelectricKeycap(context, Shape(it), skin) }

        private val SHIFT = Symbol(R.drawable.ic_shift, 21.67f, 18.33f, RectF(1.7f, 1.3f, 20.1f, 16.9f), RectF(2.1f, 2.6f, 21.9f, 20.9f))
        private val CAPSLOCK = Symbol(R.drawable.ic_capslock_fill, 21.33f, 20.67f, RectF(1.7f, 1.3f, 19.7f, 19.3f), RectF(2.6f, 1.9f, 21.4f, 21.9f))
        private val DELETE = Symbol(R.drawable.ic_delete_left, 22f, 18.33f, RectF(1.7f, 1.3f, 20f, 16.9f), RectF(1.1f, 4.1f, 22.9f, 19.9f))
        private val RETURN = Symbol(R.drawable.ic_return, 22f, 18.33f, RectF(2f, 1.3f, 20f, 16.9f), RectF(3.6f, 4.6f, 20.9f, 19.4f))
        private val GLOBE = Symbol(R.drawable.ic_globe, 20f, 20f, RectF(1.4f, 1.3f, 18.7f, 18.6f), RectF(1.7f, 1.7f, 22.3f, 22.3f))
    }
}
