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
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import androidx.core.content.ContextCompat
import com.clothpath.typeball.R
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.LayoutRect
import com.clothpath.typeball.core.SelectricLayout
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Corner radii in dp of the bay opening, shared by the housing and the glass pane. */
internal fun openingCornerX(bay: LayoutRect): Float = 9.3f * bay.width / 368

/**
 * Source corner radius 9.3: its first 6 points scale with the bar, the rest with the bore wall.
 * R49 横屏开口等比画（SelectricChassis.drawLandscapeRow），圆角横竖同一个比例。
 */
internal fun openingCornerY(bay: LayoutRect, barHeight: Float, compactLandscape: Boolean): Float {
    val sy = barHeight / 38
    return if (compactLandscape) 9.3f * bay.height / 56 else 6 * sy + 3.3f * (bay.height - 12 * sy) / 44
}

/** The fixed sockets, cast shadows and formed badge share one Cycles pass. */
internal class SelectricChassis(private val context: Context) {
    private val paint = bitmapPaint()
    private val gradient = Paint()
    private val rect = RectF()
    private var housing = "housing"
    var colors = KeyboardColors.LIGHT
        set(value) {
            field = value
            rimHeight = 0f
            wellKey = ""
            seamKey = ""
            well = null
            seam = null
        }
    private var rimHeight = 0f
    private var rimBottom = 0f
    private var well: Bitmap? = null
    private var wellKey = ""
    var coversDividers = false
    /** Empty where the housing is drawn whole (landscape, tablets, tall phones). */
    private var bands = emptyList<Band>()
    private var barHeight = 0f
    private var compactLandscape = false
    private var spanLeftDp = 0f
    private var spanRightDp = 0f
    /** R49 横屏：机芯开口与候选条凹槽，容器坐标（dp）。 */
    private var bay = LayoutRect.zero
    private var slot = LayoutRect.zero
    private var bedTop = 0f
    /** R50: the trimmed bay's opening and its top shade, rebuilt after [setGeometry]. */
    private var trimmed = false
    private var recessBuilt = false
    private val recess = RectF()
    private val recessPath = Path()
    private val recessShade = Paint()
    private val bandTarget = RectF()
    private val srcSlice = Rect()
    private val dstSlice = RectF()
    private var seam: Bitmap? = null
    private var seamKey = ""

    fun setHousing(showsSideKey: Boolean) {
        housing = if (showsSideKey) "housing" else "housing-wide"
    }

    /** Slot numbers and band edges do not depend on the side key. */
    fun setGeometry(metrics: SelectricLayout, keybed: SelectricLayout.Keybed) {
        barHeight = metrics.bar.height
        compactLandscape = keybed.compactLandscape
        spanLeftDp = keybed.bay.minX
        spanRightDp = keybed.bay.maxX
        bands = if (keybed.usesVerticalBands && !compactLandscape) {
            housingBands(keybed, barHeight, metrics.casting.height)
        } else emptyList()
        bedTop = metrics.bed.minY
        bay = keybed.bay
        slot = keybed.candidateSlot
        trimmed = keybed.trimmed
        recessBuilt = false
    }

    /** Source [s0]..[s1] drawn at [d0]..[d1]; [cross] is a second source strip blended in from top to bottom. */
    private class Band(
        val s0: Float, val s1: Float, val d0: Float, val d1: Float,
        val cross: Pair<Float, Float>? = null, val badgePatch: Boolean = false
    )

    // Source bands are in 390x420 reference points (the 1170x1260 render at 3x).
    // Caps holding bore corners and rims keep their sy scale; only straight bore
    // walls and plain enamel strips stretch, so adjacent bands meet continuously.
    private fun housingBands(kb: SelectricLayout.Keybed, barHeight: Float, castingHeight: Float): List<Band> {
        val sy = barHeight / 38
        val bands = ArrayList<Band>()
        fun add(s0: Float, s1: Float, d0: Float, d1: Float) {
            if (s1 > s0 + 0.001f && d1 > d0 + 0.001f) bands.add(Band(s0, s1, d0, d1))
        }
        add(0f, 38f, 0f, barHeight)
        val bayBottom = barHeight + kb.bay.height
        add(38f, 44f, barHeight, barHeight + 6 * sy)
        add(44f, 88f, barHeight + 6 * sy, bayBottom - 6 * sy)
        add(88f, 94f, bayBottom - 6 * sy, bayBottom)
        val rowStart = intArrayOf(0, 10, 19, 28)
        val row0TopCut = barHeight + kb.keys[0].minY - 1.6f * sy
        if (row0TopCut > bayBottom + 0.001f) {
            // Clean enamel strips cross-faded across the whole gap. Source 94 and
            // 113.05 meet the bay bottom cap and row-0 top cap without a tone step.
            bands.add(Band(95.2f, 96.9f, bayBottom, row0TopCut, 111.6f to 112.95f, badgePatch = kb.showsBadge))
        }
        for (r in 0 until 4) {
            // 10 键页的第二排没有源图：借第一排的插座带，目标位置仍用第二排自己的几何。
            val sourceRow = if (r == 1 && kb.secondRowTen) 0 else r
            val topSource = 114.65f + sourceRow * 51
            val bottomSource = topSource + 43.9f
            val key = kb.keys[rowStart[r]]
            val top = barHeight + key.minY
            val bottom = barHeight + key.maxY
            add(topSource - 1.6f, topSource + 8, top - 1.6f * sy, top + 8 * sy)
            add(topSource + 8, bottomSource - 8, top + 8 * sy, bottom - 8 * sy)
            add(bottomSource - 8, bottomSource + 2.8f, bottom - 8 * sy, bottom + 2.8f * sy)
            if (r < 3) {
                val nextTop = barHeight + kb.keys[rowStart[r + 1]].minY
                add(bottomSource + 2.8f, topSource + 51 - 1.6f, bottom + 2.8f * sy, nextTop - 1.6f * sy)
            }
        }
        add(314.35f, 420f, barHeight + kb.keys[31].maxY + 2.8f * sy, castingHeight)
        return bands
    }

    /**
     * The badge at its original sy scale in a small source patch; only the outer margin
     * (outside the badge box) is feathered into the cross-faded background.
     */
    private fun drawBadgePatch(canvas: Canvas, image: Bitmap, d0: Float, d1: Float, barHeight: Float, density: Float) {
        val sx = rect.width() / 390 // pixels per source point
        val sy = barHeight / 38 * density
        val w = 61f * sx
        val h = 10.5f * sy
        if (h > (d1 - d0 + 0.001f) * density) return
        val x = rect.left + 164.35f * sx
        val y = (d0 * density + d1 * density - h) / 2
        canvas.save()
        canvas.clipRect(x, y, x + w, y + h)
        canvas.saveLayer(x, y, x + w, y + h, null)
        bandTarget.set(rect.left, y - 99f * sy, rect.right, y - 99f * sy + 420 * sy)
        canvas.drawArt(image, bandTarget, paint)
        val mask = Paint().apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN) }
        /** Alpha 0 at the outer edge (x0, y0), 1 at the inner one. */
        fun fade(x0: Float, y0: Float, x1: Float, y1: Float, left: Float, top: Float, right: Float, bottom: Float) {
            mask.shader = LinearGradient(x0, y0, x1, y1, 0, -0x1000000, Shader.TileMode.CLAMP)
            canvas.drawRect(left, top, right, bottom, mask)
        }
        val fx = 3.5f * sx
        val fy = 0.45f * sy
        fade(x, 0f, x + fx, 0f, x, y, x + fx, y + h)
        fade(x + w, 0f, x + w - fx, 0f, x + w - fx, y, x + w, y + h)
        fade(0f, y, 0f, y + fy, x, y, x + w, y + fy)
        fade(0f, y + h, 0f, y + h - fy, x, y + h - fy, x + w, y + h)
        canvas.restore()
        canvas.restore()
    }

    /**
     * [rect] is the casting, in pixels. Horizontally split at source x = 11 and 379 (the bay/key
     * socket span): outer margins stretch into the side wings without moving socket edges, and
     * the middle maps linearly to [spanLeftDp, spanRightDp] so sockets always align with keys.
     */
    private fun drawBand(
        canvas: Canvas, image: Bitmap, s0: Float, s1: Float, d0: Float, d1: Float, density: Float, overlap: Float = 0.4f
    ) {
        val a = (d1 - d0) / (s1 - s0)
        val b = d0 - a * s0
        val top = max(0f, d0 - overlap) * density
        val bottom = min(rect.bottom, (d1 + overlap) * density)
        if (bottom <= top) return
        val dstTop = b * density
        val dstBottom = (b + a * 420) * density
        val x0 = rect.left
        val x1 = spanLeftDp * density
        val x2 = spanRightDp * density
        val x3 = rect.right
        canvas.save()
        canvas.clipRect(x0, top, x3, bottom)
        fun slice(sl: Float, sr: Float, dl: Float, dr: Float) {
            if (dr <= dl + 0.1f) return
            val slPx = (sl * image.width).roundToInt()
            val srPx = (sr * image.width).roundToInt()
            if (srPx <= slPx) return
            srcSlice.set(slPx, 0, srPx, image.height)
            dstSlice.set(dl, dstTop, dr, dstBottom)
            canvas.drawBitmap(image, srcSlice, dstSlice, paint)
        }
        paint.isAntiAlias = false // R49 同键帽：接缝不各自抗锯齿
        slice(0f, 11f / 390f, x0, x1)
        slice(11f / 390f, 379f / 390f, x1, x2)
        slice(379f / 390f, 1f, x2, x3)
        paint.isAntiAlias = true
        canvas.restore()
    }

    /** The blended gap is composed once per size, like the well: no layer per frame. */
    private fun drawSeam(canvas: Canvas, image: Bitmap, band: Band, barHeight: Float, density: Float) {
        val cross = band.cross ?: return
        val top = floor(band.d0 * density)
        val width = rect.width().roundToInt()
        val height = (ceil(band.d1 * density) - top).toInt()
        if (width <= 0 || height <= 0) return
        val key = "$housing,$width,$height,${band.s0},${band.d0},${band.d1}"
        if (key != seamKey) {
            seamKey = key
            seam = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also {
                val layer = Canvas(it)
                layer.translate(0f, -top)
                drawBand(layer, image, band.s0, band.s1, band.d0, band.d1, density, overlap = 0f)
                layer.saveLayer(null, null)
                drawBand(layer, image, cross.first, cross.second, band.d0, band.d1, density, overlap = 0f)
                val ramp = Paint().apply {
                    xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN)
                    shader = LinearGradient(
                        0f, band.d0 * density, 0f, band.d1 * density, 0, -0x1000000, Shader.TileMode.CLAMP
                    )
                }
                layer.drawRect(rect.left, top, rect.right, top + height, ramp)
                layer.restore()
                if (band.badgePatch) drawBadgePatch(layer, image, band.d0, band.d1, barHeight, density)
            }
        }
        canvas.drawBitmap(seam!!, rect.left, top, null)
    }

    /**
     * Feather the ends of the metal into the lighter ivory rim, outside the switch
     * openings and candidate strip. The app has a continuous lower deck.
     */
    private fun finishEdges(width: Float, height: Float, extendsBelowKeys: Boolean) {
        val edge = colors.edge
        val bottom = if (extendsBelowKeys) edge and 0xffffff else edge
        if (height == rimHeight && bottom.toFloat() == rimBottom) return
        rimHeight = height
        rimBottom = bottom.toFloat()
        val clear = edge and 0xffffff
        gradient.shader = LinearGradient(
            0f, 0f, 0f, height, intArrayOf(edge, clear, clear, bottom),
            floatArrayOf(0f, 4.5f / 324, 314f / 324, 1f), Shader.TileMode.CLAMP
        )
    }

    /** [casting] and [bedMaxY] are in points; [width] is the container's, in points. */
    fun draw(canvas: Canvas, casting: LayoutRect, bedMaxY: Float, extendsBelowKeys: Boolean, density: Float) {
        rect.set(casting, density)
        if (rect.isEmpty) return
        val image = Art.load(context, housing, colors.dark)
        if (compactLandscape) {
            // R49 素机壳面：只取图底部没有插座的一段铺满。
            srcSlice.set(0, image.height * 337 / 420, image.width, image.height * 413 / 420)
            canvas.drawBitmap(image, srcSlice, rect, paint)
        } else if (bands.isEmpty()) canvas.drawArt(image, rect, paint)
        for (band in bands) {
            if (band.cross != null) drawSeam(canvas, image, band, barHeight, density)
            else drawBand(canvas, image, band.s0, band.s1, band.d0, band.d1, density)
        }
        val height = bedMaxY * density
        if (height <= 0) return
        finishEdges(rect.width(), height, extendsBelowKeys)
        canvas.drawRect(0f, 0f, rect.width(), height, gradient)
        if (compactLandscape) {
            drawLandscapeRow(canvas, image, density)
            return
        }
        if (trimmed) drawTrimmedBay(canvas, image, density)
        val w = rect.width().roundToInt()
        val h = (barHeight * density).roundToInt()
        if (w <= 0 || h <= 0) return
        val key = "$w,$h,$coversDividers,${colors.paper}"
        if (key != wellKey) {
            wellKey = key
            well = drawWell(w, h, rect.width(), barHeight * density)
        }
        canvas.drawBitmap(well!!, 0f, 0f, null)
    }

    /**
     * R50: repaint the recess inside the shorter opening. A slice of the source bay centred on
     * the ball (38 + 29.94 down the art) keeps the frame's proportions; a shade sits under the lip.
     */
    private fun drawTrimmedBay(canvas: Canvas, image: Bitmap, density: Float) {
        if (!recessBuilt) {
            recessBuilt = true
            recess.set(bay, density)
            // 键区 View 按整像素摆放，开口跟它对齐。
            recess.offset(0f, (bedTop * density).roundToInt().toFloat())
            recessPath.rewind()
            recessPath.addRoundRect(
                recess, openingCornerX(bay) * density,
                openingCornerY(bay, barHeight, false) * density, Path.Direction.CW,
            )
            recessShade.shader = LinearGradient(
                0f, recess.top, 0f, recess.top + 7 * density, 0xB0000000.toInt(), 0, Shader.TileMode.CLAMP,
            )
        }
        val half = 56 * SelectricLayout.Keybed.trimmedBay / 2
        val unit = image.height / 420f
        srcSlice.set(
            image.width * 11 / 390, ((38 + 29.94f - half) * unit).roundToInt(),
            image.width * 379 / 390, ((38 + 29.94f + half) * unit).roundToInt(),
        )
        canvas.save()
        canvas.clipPath(recessPath)
        canvas.drawBitmap(image, srcSlice, recess, paint)
        canvas.drawRect(recess, recessShade)
        canvas.restore()
    }

    /** R49 横屏并排的一行：左边候选条凹槽，右边机芯开口（源图 368×56 的开口等比画入）。 */
    private fun drawLandscapeRow(canvas: Canvas, image: Bitmap, density: Float) {
        // 键区 View 按整像素摆放，开口跟它对齐。
        val top = (bedTop * density).roundToInt().toFloat()
        val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        fun recess(rect: LayoutRect, radius: Float): RectF {
            val r = RectF().apply { set(rect, density) }.apply { offset(0f, top) }
            val round = radius * density
            fill.color = rgb(colors.wellShade, 0.36f)
            canvas.drawRoundRect(r.left - 0.7f * density, r.top - density, r.right + 0.7f * density, r.bottom + density,
                round + density, round + density, fill)
            fill.color = colors.wellLip
            canvas.drawRoundRect(r.left, r.top + density, r.right + 0.3f * density, r.bottom + 1.4f * density,
                round, round, fill)
            return r
        }
        val radius = 6.7f
        val paper = recess(slot, radius)
        fill.color = colors.paper
        canvas.drawRoundRect(paper, radius * density, radius * density, fill)
        val corner = openingCornerY(bay, barHeight, true)
        val opening = recess(bay, corner)
        canvas.save()
        canvas.clipPath(Path().apply { addRoundRect(opening, corner * density, corner * density, Path.Direction.CW) })
        srcSlice.set(
            image.width * 11 / 390, image.height * 38 / 420, image.width * 379 / 390, image.height * 94 / 420,
        )
        canvas.drawBitmap(image, srcSlice, opening, paint)
        canvas.restore()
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
        // Paint the four menu studs over with the strip's paper colour, always.
        fill.color = colors.paper
        canvas.drawRect(21f, 9f, 41f, 29f, fill)
        if (coversDividers) {
            // Paint the strip's paper over its two printed slot dividers, under the shade.
            for (x in listOf(154f, 257f)) canvas.drawRect(x - 2, 9f, x + 2, 29f, fill)
        }
        val aperture = RectF(12.7f, 4.5f, 377.3f, 33.5f)
        val edge = Path().apply { addRoundRect(aperture, 6f, 6f, Path.Direction.CW) }
        // A narrow illuminated lower lip and an occluded upper wall.
        fill.style = Paint.Style.STROKE
        fill.strokeWidth = 0.72f
        fill.color = colors.wellLip
        canvas.save()
        canvas.translate(0f, 0.52f)
        canvas.drawPath(edge, fill)
        canvas.restore()

        // The inner shadows: a ring around the aperture, blurred into it.
        val outside = Path(edge).apply {
            addRect(RectF(aperture).apply { inset(-12f, -12f) }, Path.Direction.CW)
            fillType = Path.FillType.EVEN_ODD
        }
        val shade = colors.wellShade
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
}

/** One key cap: the ten rendered travel frames with its legend, symbol and latch lamp. */
internal class SelectricKeycap(private val context: Context, private var shape: Shape) {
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

    /** Sliced on the first draw, so only the set of the mode in use is ever decoded. */
    private var strip: List<Bitmap>? = null
    private val frames get() = strip ?: frames(context, shape, colors.dark).also { strip = it }
    var colors = KeyboardColors.LIGHT
        set(value) {
            field = value
            strip = null
        }
    var isHidden = false
    /** Read by the R26 test. */
    var legend: String? = null
        private set
    /** 1 unless the last drawn legend had to shrink to fit (read by the R12 test). */
    var legendScale = 1f
        private set
    private var symbol: Symbol? = null
    /** R26: the language on the space bar, smaller and quieter than a letter. */
    private var quiet = false
    private var latchVisible = false
    private var latched = false
    private var hint: String? = null
    private var id = ""
    private var depth = 0f
    private val ink get() = if (shape == Shape.IVORY || shape == Shape.HOME) colors.letterInk else colors.functionInk
    private val paint = bitmapPaint()
    private val rect = RectF()

    fun setSpaceWidth(wide: Boolean) {
        shape = if (wide) Shape.WIDE_SPACE else Shape.SPACE
        strip = null
    }

    fun setLatch(active: Boolean): Boolean {
        if (latched == active) return false
        latched = active
        return true
    }

    fun configure(id: String, legend: String, hint: String? = null) {
        this.id = id
        this.hint = hint
        latchVisible = id == FunctionKeyID.shift
        symbol = when (id) {
            FunctionKeyID.shift -> if (legend == "⇪") CAPSLOCK else SHIFT
            FunctionKeyID.delete -> DELETE
            FunctionKeyID.nextKeyboard -> GLOBE
            FunctionKeyID.`return` -> if (legend == "⏎") RETURN else null
            else -> null
        }
        this.legend = if (symbol == null) legend else null
        quiet = id == FunctionKeyID.space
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
        drawCapArt(canvas, frames[frame], rect)
        paint.alpha = ((phase - frame) * 255).roundToInt()
        if (paint.alpha > 0) drawCapArt(canvas, frames[min(9, frame + 1)], rect)
        paint.alpha = 255

        // Project the pitched stem and the height of the inlay into camera space.
        val travel = (0.55f + 1.36f * shown) * h / 43.9f
        val side = min(w, h)
        val centerX = face.midX * density
        val centerY = (face.midY + travel) * density
        legend?.let { drawLegend(canvas, it, side, w, h, centerX, centerY, density) }
        symbol?.let { drawSymbol(canvas, it, side, w, h, centerX, centerY, density) }
        if (h >= 34) hint?.let { drawHint(canvas, it, face, travel, density) }
        if (latchVisible) {
            paint.color = if (latched) colors.latchOn else colors.latchOff
            canvas.drawCircle(
                (face.minX + 0.214f * w) * density, (face.minY + h * 0.25f + travel) * density, 1.6f * density, paint
            )
            paint.color = -0x1000000
        }
    }

    private val capSrc = Rect()
    private val capDst = RectF()

    /** Horizontal 3-slice draw: left/right corners keep the height's scale, only the flat middle stretches. */
    private fun drawCapArt(canvas: Canvas, bitmap: Bitmap, into: RectF) {
        val edgeDst = min(into.width() * 0.3f, bitmap.width * 0.25f * (into.height() / bitmap.height))
        if (into.width() <= edgeDst * 2f || edgeDst <= 0f) {
            canvas.drawArt(bitmap, into, paint)
            return
        }
        val cut = (bitmap.width * 0.25f).roundToInt()
        val h = bitmap.height
        fun part(sl: Int, sr: Int, dl: Float, dr: Float) {
            capSrc.set(sl, 0, sr, h)
            capDst.set(dl, into.top, dr, into.bottom)
            canvas.drawBitmap(bitmap, capSrc, capDst, paint)
        }
        // R49 切片接缝落在分数像素上，各自抗锯齿会漏出背景成竖线；帽的外轮廓在图的 alpha 里。
        paint.isAntiAlias = false
        part(0, cut, into.left, into.left + edgeDst)
        part(cut, bitmap.width - cut, into.left + edgeDst, into.right - edgeDst)
        part(bitmap.width - cut, bitmap.width, into.right - edgeDst, into.right)
        paint.isAntiAlias = true
    }

    private fun drawLegend(canvas: Canvas, text: String, side: Float, w: Float, h: Float, x: Float, y: Float, density: Float) {
        if (text.isEmpty()) return
        val multi = text.codePointCount(0, text.length) > 1
        val lower = !multi && text[0] in 'a'..'z'
        val compact = isCompact(w, h)
        val size = if (compact) min(15f, h * 0.54f) else
            minOf(23f, side * 0.46f, h * 0.34f) * (if (lower) 0.92f else 1f)
        val font = IosFont.semibold
        var points = if (quiet) min(14f, size * 0.8f) else if (multi) min(15f, size * 0.86f) else size
        val cjk = text[0].code >= 0x2e80
        fun apply() {
            font.apply(paint, points * density)
            // The width calibration is for Latin; CJK is already 1 em wide, as in PingFang.
            paint.textScaleX = if (cjk) 1f else paint.textScaleX
        }
        apply()
        // adjustsFontSizeToFitWidth, minimumScaleFactor 0.6
        val room = max(1f, w * (if (!multi) 0.8f else if (quiet) 0.88f else 0.66f)) * density
        val width = paint.measureText(text)
        legendScale = min(1f, room / width)
        if (width > room) {
            points *= max(0.6f, room / width)
            apply()
        }
        paint.color = if (quiet) colors.spaceLegend else ink
        val baseline = font.baseline(y, points * density) + if (cjk) 0.8f * density else if (lower) 0.5f * density else 0f
        if (!multi && !Character.isLetter(text[0]) && !Character.isDigit(text[0])) {
            // 全角标点等单字墨偏离全角框中心：按 getTextBounds 的实际字墨水平居中（角标不动）。
            val bounds = Rect()
            paint.getTextBounds(text, 0, text.length, bounds)
            if (bounds.width() > 0) {
                paint.textAlign = Paint.Align.LEFT
                val left = x - (bounds.left + bounds.width() / 2f) * paint.textScaleX
                canvas.drawText(text, left, baseline, paint)
                paint.color = -0x1000000
                return
            }
        }
        paint.textAlign = Paint.Align.CENTER
        canvas.drawText(text, x, baseline, paint)
        paint.color = -0x1000000
    }

    /** A short, wide landscape key: its legend and icon follow the height. */
    private fun isCompact(w: Float, h: Float) = h < 34f && w > h

    /** R28: small and fainter than the letter, in the upper right corner, moving with the cap. */
    private fun drawHint(canvas: Canvas, text: String, face: LayoutRect, travel: Float, density: Float) {
        val points = minOf(11f, face.height * 0.24f, face.width * 0.32f)
        IosFont.semibold.apply(paint, points * density)
        paint.color = colors.holdHint
        paint.textAlign = Paint.Align.RIGHT
        canvas.drawText(
            text, (face.maxX - face.width * 0.17f) * density, (face.minY + face.height * 0.12f + points * 0.8f + travel) * density, paint
        )
        paint.color = -0x1000000
    }

    private fun drawSymbol(canvas: Canvas, symbol: Symbol, side: Float, w: Float, h: Float, x: Float, y: Float, density: Float) {
        val iconSize = min(26f, if (isCompact(w, h)) h * 0.5f else side * (if (symbol === RETURN) 0.42f else 0.38f))
        val scale = min(min(w - 9, iconSize * 1.32f) / symbol.width, iconSize / symbol.height) * density
        // Where the ink lands inside the aspect-fitted symbol image.
        val left = x + (symbol.ink.left - symbol.width / 2) * scale
        val top = y + (symbol.ink.top - symbol.height / 2) * scale
        val sx = symbol.ink.width() * scale / symbol.art.width()
        val sy = symbol.ink.height() * scale / symbol.art.height()
        val art = if (symbol === SHIFT && latched) R.drawable.ic_shift_fill else symbol.drawable
        val drawable = ContextCompat.getDrawable(context, art)!!.mutate()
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

        /** See [Art.keep]. */
        fun keep(dark: Boolean): Unit = synchronized(cache) {
            for (path in Art.otherSet(cache.keys, dark)) cache.remove(path)
        }

        val cached: Set<String> get() = synchronized(cache) { cache.keys.toSet() }

        private fun frames(context: Context, shape: Shape, dark: Boolean): List<Bitmap> = synchronized(cache) {
            cache.getOrPut(Art.path("key-" + shape.art, dark)) {
                val strip = Art.load(context, "key-" + shape.art, dark)
                check(strip.height % 10 == 0) { "Missing key strip ${shape.art}" }
                val h = strip.height / 10
                List(10) { Bitmap.createBitmap(strip, 0, h * it, strip.width, h) }
            }
        }

        fun keybed(context: Context) = List(SelectricLayout.Keybed.slotCount) { SelectricKeycap(context, Shape(it)) }

        private val SHIFT = Symbol(R.drawable.ic_shift, 21.67f, 18.33f, RectF(1.7f, 1.3f, 20.1f, 16.9f), RectF(2.1f, 2.6f, 21.9f, 20.9f))
        private val CAPSLOCK = Symbol(R.drawable.ic_capslock_fill, 21.33f, 20.67f, RectF(1.7f, 1.3f, 19.7f, 19.3f), RectF(2.6f, 1.9f, 21.4f, 21.9f))
        private val DELETE = Symbol(R.drawable.ic_delete_left, 22f, 18.33f, RectF(1.7f, 1.3f, 20f, 16.9f), RectF(1.1f, 4.1f, 22.9f, 19.9f))
        private val RETURN = Symbol(R.drawable.ic_return, 22f, 18.33f, RectF(2f, 1.3f, 20f, 16.9f), RectF(3.6f, 4.6f, 20.9f, 19.4f))
        private val GLOBE = Symbol(R.drawable.ic_globe, 20f, 20f, RectF(1.4f, 1.3f, 18.7f, 18.6f), RectF(1.7f, 1.7f, 22.3f, 22.3f))
    }
}
