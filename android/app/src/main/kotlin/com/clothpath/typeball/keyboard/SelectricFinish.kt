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
internal fun openingCornerX(bay: LayoutRect, compactLandscape: Boolean): Float =
    if (compactLandscape) 9.3f * bay.height / 56 else 9.3f * bay.width / 368

/**
 * Source corner radius 9.3: its first 6 points scale with the bar, the rest with the bore wall.
 * R49 横屏圆角横竖同一个比例（按开口高）。
 */
internal fun openingCornerY(bay: LayoutRect, barHeight: Float, compactLandscape: Boolean): Float {
    val sy = barHeight / 38
    return if (compactLandscape) 9.3f * bay.height / 56 else 6 * sy + 3.3f * (bay.height - 12 * sy) / 44
}

/** The printed casting: candidate strip, type-ball bay and the plain deck. */
internal class SelectricChassis(private val context: Context) {
    private val paint = bitmapPaint()
    private val gradient = Paint()
    private val rect = RectF()
    var colors = KeyboardColors.LIGHT
        set(value) {
            field = value
            rimHeight = 0f
            wellKey = ""
            well = null
        }
    private var rimHeight = 0f
    private var rimBottom = 0f
    private var well: Bitmap? = null
    private var wellKey = ""
    /** Empty in landscape, which has its own layout. */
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
    private val srcSlice = Rect()
    private val dstSlice = RectF()
    fun setGeometry(metrics: SelectricLayout, keybed: SelectricLayout.Keybed) {
        barHeight = metrics.bar.height
        compactLandscape = keybed.compactLandscape
        spanLeftDp = keybed.bay.minX
        spanRightDp = keybed.bay.maxX
        bands = if (compactLandscape) emptyList() else housingBands(keybed, barHeight, metrics.casting.height)
        bedTop = metrics.bed.minY
        bay = keybed.bay
        slot = keybed.candidateSlot
        trimmed = keybed.trimmed
        recessBuilt = false
    }

    /** Source [s0]..[s1] drawn at [d0]..[d1]; top housing.png covers 0..96, housing-body.png covers 94..420. */
    private class Band(
        val s0: Float,
        val s1: Float,
        val d0: Float,
        val d1: Float,
        val sourceStart: Float = 0f,
        val sourceSpan: Float = 96f,
        val body: Boolean = false,
    )

    // 顶部 housing.png（0..96）分段画候选条与打字舱；下部 housing-body.png（94..420）画素机身。
    private fun housingBands(kb: SelectricLayout.Keybed, barHeight: Float, castingHeight: Float): List<Band> {
        val sy = barHeight / 38
        val bayBottom = barHeight + kb.bay.height
        return listOf(
            Band(0f, 38f, 0f, barHeight),
            Band(38f, 44f, barHeight, barHeight + 6 * sy),
            Band(44f, 88f, barHeight + 6 * sy, bayBottom - 6 * sy),
            Band(88f, 94f, bayBottom - 6 * sy, bayBottom),
            Band(94f, 420f, bayBottom, castingHeight, sourceStart = 94f, sourceSpan = 326f, body = true),
        ).filter { it.s1 > it.s0 + 0.001f && it.d1 > it.d0 + 0.001f }
    }

    /**
     * [rect] is the casting, in pixels. Horizontally split at source x = 11 and 379 (the bay's
     * edges): outer margins stretch into the side wings, and the middle maps linearly to
     * [spanLeftDp, spanRightDp] so the bay keeps its frame.
     */
    private fun drawBand(
        canvas: Canvas,
        image: Bitmap,
        band: Band,
        density: Float,
    ) {
        val overlap = 0.4f
        val a = (band.d1 - band.d0) / (band.s1 - band.s0)
        val b = band.d0 - a * band.s0
        val top = max(0f, band.d0 - overlap) * density
        val bottom = min(rect.bottom, (band.d1 + overlap) * density)
        if (bottom <= top) return
        val dstTop = (b + a * band.sourceStart) * density
        val dstBottom = (b + a * (band.sourceStart + band.sourceSpan)) * density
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
        val topImage = Art.load(context, "housing", colors.dark)
        val bodyImage = Art.load(context, "housing-body", colors.dark)
        if (compactLandscape) {
            // R49 素机身：从 housing-body.png（94..420 / 420）中取 337..413 铺满。
            val sy0 = (bodyImage.height * (337f - 94f) / 326f).roundToInt()
            val sy1 = (bodyImage.height * (413f - 94f) / 326f).roundToInt().coerceAtLeast(sy0 + 1)
            srcSlice.set(0, sy0, bodyImage.width, sy1)
            canvas.drawBitmap(bodyImage, srcSlice, rect, paint)
        }
        for (band in bands) drawBand(canvas, if (band.body) bodyImage else topImage, band, density)
        val height = bedMaxY * density
        if (height <= 0) return
        finishEdges(rect.width(), height, extendsBelowKeys)
        canvas.drawRect(0f, 0f, rect.width(), height, gradient)
        if (compactLandscape) {
            drawLandscapeRow(canvas, topImage, density)
            return
        }
        if (trimmed) drawTrimmedBay(canvas, topImage, density)
        val w = rect.width().roundToInt()
        val h = (barHeight * density).roundToInt()
        if (w <= 0 || h <= 0) return
        val key = "$w,$h,${colors.paper}"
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
                recess, openingCornerX(bay, false) * density,
                openingCornerY(bay, barHeight, false) * density, Path.Direction.CW,
            )
            recessShade.shader = LinearGradient(
                0f, recess.top, 0f, recess.top + 7 * density, 0xB0000000.toInt(), 0, Shader.TileMode.CLAMP,
            )
        }
        val half = 56 * SelectricLayout.Keybed.trimmedBay / 2
        // 顶部 housing.png 对应设计坐标 0..96。
        val unit = image.height / 96f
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

    /**
     * R49 横屏并排的一行：左边候选条凹槽，右边机芯开口。
     * R64 开口比 368:56 宽：源图两端各 80（立柱、滚轮）按高等比，中段横向拉伸。
     */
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
        // 段界取整像素；每段画整张图再裁，接缝两侧取样连续。
        val k = opening.height() / 56
        val x = floatArrayOf(
            opening.left, (opening.left + 80 * k).roundToInt().toFloat(),
            (opening.right - 80 * k).roundToInt().toFloat(), opening.right,
        )
        val src = floatArrayOf(11f, 91f, 299f, 379f)
        for (i in 0..2) {
            val a = (x[i + 1] - x[i]) / (src[i + 1] - src[i])
            val left = x[i] - a * src[i]
            val high = opening.top - 38 * k
            dstSlice.set(left, high, left + 390 * a, high + 96 * k)
            canvas.save()
            canvas.clipRect(x[i], opening.top, x[i + 1], opening.bottom)
            canvas.drawBitmap(image, null, dstSlice, paint)
            canvas.restore()
        }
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
internal class SelectricKeycap(private val context: Context, shape: Shape) {
    internal enum class Shape(val art: String) {
        IVORY("ivory"), NAVY("navy"), ENTER("return");

        companion object {
            /** R69：九宫格的功能键在 3、7、12、13、15，回车在 16。 */
            operator fun invoke(slot: Int, nineKey: Boolean = false) = when (slot) {
                in (if (nineKey) setOf(3, 7, 12, 13, 15) else setOf(19, 27, 28, 29)) -> NAVY
                if (nineKey) 16 else 31 -> ENTER
                else -> IVORY
            }
        }
    }

    /** R69：同一个槽在九宫格里可能是功能键，帽随版式换。 */
    var shape: Shape = shape
        set(value) {
            field = value
            strip = null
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
    /** R69.3: a reading of the left column other than the one in use. */
    var secondary = false
    /** R69.3: a legend set as a word whatever its length. */
    var word = false
    private var latchVisible = false
    private var latched = false
    private var hint: String? = null
    private var id = ""
    private var depth = 0f
    private val ink get() = if (shape == Shape.IVORY) colors.letterInk else colors.functionInk
    private val paint = bitmapPaint()
    private val rect = RectF()

    fun setLatch(active: Boolean): Boolean {
        if (latched == active) return false
        latched = active
        return true
    }

    fun configure(id: String, legend: String, hint: String? = null) {
        this.id = id
        isHidden = false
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
    fun draw(
        canvas: Canvas, face: LayoutRect, density: Float, unit: Float = 1f,
        compact: Boolean = face.height < 34f && face.width > face.height,
    ) {
        if (isHidden || face.isEmpty || frames.size != 10) return
        val w = face.width
        val h = face.height
        // R52：帽条四周的余量（投影）固定 dp 数。
        rect.set(
            (face.minX - 3) * density, (face.minY - 2) * density,
            (face.maxX + 3) * density, (face.maxY + 6) * density
        )
        val shown = max(depth, if (latched && latchVisible) 0.65f else -0.065f)
        val phase = min(9f, max(0f, shown * 9))
        val frame = phase.toInt()
        paint.alpha = 255
        drawCapArt(canvas, frames[frame], rect, density)
        paint.alpha = ((phase - frame) * 255).roundToInt()
        if (paint.alpha > 0) drawCapArt(canvas, frames[min(9, frame + 1)], rect, density)
        paint.alpha = 255

        // 键面比外轮廓偏上（顶 2.6、底 5.6），按下时随帽条下移 1.9。
        val travel = 1.9f * shown.coerceIn(0f, 1f)
        val centerX = face.midX * density
        val centerY = (face.midY - 1.5f + travel) * density
        val hinted = !compact && h >= 34
        legend?.let { drawLegend(canvas, it, w, centerX, centerY, hinted && hint != null, unit, compact, density) }
        symbol?.let { drawSymbol(canvas, it, w, centerX, centerY, unit, compact, density) }
        if (hinted) hint?.let { drawHint(canvas, it, face, travel, unit, density) }
        if (hinted && legend?.lowercase() in listOf("f", "j")) drawBump(canvas, face, travel, density)
        if (latchVisible) {
            paint.color = if (latched) colors.latchOn else colors.latchOff
            canvas.drawCircle(
                (face.minX + 0.214f * w) * density, (face.minY + h * 0.25f + 0.55f + travel) * density, 1.6f * density, paint
            )
            paint.color = -0x1000000
        }
    }

    private val capSrc = Rect()
    private val capDst = RectF()

    /** 九宫格：左右 14、上 14、下 18 pt 的角不缩放（帽条每 pt 3 像素）。 */
    private fun drawCapArt(canvas: Canvas, bitmap: Bitmap, into: RectF, density: Float) {
        val side = 14 * density
        val xs = intArrayOf(0, 42, bitmap.width - 42, bitmap.width)
        val ys = intArrayOf(0, 42, bitmap.height - 54, bitmap.height)
        val dx = floatArrayOf(into.left, into.left + side, into.right - side, into.right)
        val dy = floatArrayOf(into.top, into.top + side, into.bottom - 18 * density, into.bottom)
        // R49 切片接缝落在分数像素上，各自抗锯齿会漏出背景成细线；帽的外轮廓在图的 alpha 里。
        paint.isAntiAlias = false
        for (i in 0 until 3) for (j in 0 until 3) {
            capSrc.set(xs[i], ys[j], xs[i + 1], ys[j + 1])
            capDst.set(dx[i], dy[j], dx[i + 1], dy[j + 1])
            canvas.drawBitmap(bitmap, capSrc, capDst, paint)
        }
        paint.isAntiAlias = true
    }

    /** f、j 的定位凸条和它下面的发丝阴影，随键面移动。 */
    private fun drawBump(canvas: Canvas, face: LayoutRect, travel: Float, density: Float) {
        val x = face.midX * density
        val y = (face.maxY - 5.6f - 5.4f + travel) * density
        paint.color = rgb(0xffffff, if (colors.dark) 0.28f else 0.95f)
        canvas.drawRoundRect(x - 4 * density, y, x + 4 * density, y + 1.3f * density, 0.65f * density, 0.65f * density, paint)
        paint.color = rgb(0, 0.16f)
        canvas.drawRect(x - 3.6f * density, y + 1.3f * density, x + 3.6f * density, y + 1.8f * density, paint)
        paint.color = -0x1000000
    }

    /** R53: sizes in points of the 390 pt keyboard; [unit] shrinks them on a narrower one. */
    private fun drawLegend(
        canvas: Canvas, text: String, w: Float, x: Float, y: Float, hinted: Boolean, unit: Float, compact: Boolean, density: Float,
    ) {
        if (text.isEmpty()) return
        val multi = word || text.codePointCount(0, text.length) > 1
        val letter = if (compact) 15f else 19.5f
        val punctuation = !multi && text[0] in ",.\uFF0C\u3002\u3001"
        var points = unit * when {
            quiet -> if (compact) 11.5f else 13f
            multi -> if (compact) 12.5f else 15f
            punctuation -> letter + 2
            text[0] in 'a'..'z' -> letter
            else -> letter - 0.5f
        }
        val font = IosFont.semibold
        val cjk = text[0].code >= 0x2e80
        fun apply() {
            font.apply(paint, points * density)
            // The width calibration is for Latin; CJK is already 1 em wide, as in PingFang.
            paint.textScaleX = if (cjk) 1f else paint.textScaleX
        }
        apply()
        // adjustsFontSizeToFitWidth, minimumScaleFactor 0.6
        val room = max(1f, if (multi) min(0.72f * w, w - if (quiet) 12 else 10) else 0.8f * w) * density
        val width = paint.measureText(text)
        legendScale = min(1f, room / width)
        if (width > room) {
            points *= max(0.6f, room / width)
            apply()
        }
        paint.color = if (quiet) colors.spaceLegend else if (secondary) colors.holdHint else ink
        val drop = if (hinted) 3.2f * density else 0f
        when {
            multi -> {
                paint.textAlign = Paint.Align.CENTER
                canvas.drawText(text, x, font.baseline(y, points * density) + if (cjk) 0.8f * density else 0f, paint)
            }
            // Lower case shares one baseline, with the x-height centred.
            text[0] in 'a'..'z' -> {
                paint.textAlign = Paint.Align.CENTER
                canvas.drawText(text, x, y + drop + 0.262f * points * density, paint)
            }
            // 其余单字按实际字墨居中。
            else -> drawInk(canvas, text, x, y + drop + if (punctuation) 3 * unit * density else 0f)
        }
        paint.color = -0x1000000
    }

    private val bounds = Rect()

    /** Centres the glyph's real box, not its advance and line, on [x], [y]. */
    private fun drawInk(canvas: Canvas, text: String, x: Float, y: Float) {
        paint.getTextBounds(text, 0, text.length, bounds)
        paint.textAlign = Paint.Align.LEFT
        canvas.drawText(text, x - (bounds.left + bounds.right) / 2f, y - (bounds.top + bounds.bottom) / 2f, paint)
    }

    /** R53: the hold symbol's glyph is centred 6.6 inside the face's right edge and 8 below its top. */
    private fun drawHint(canvas: Canvas, text: String, face: LayoutRect, travel: Float, unit: Float, density: Float) {
        val points = unit * if (text[0].isDigit() || text[0] in "@#$&") 9.6f else 11.5f
        IosFont.semibold.apply(paint, points * density)
        paint.color = colors.holdHint
        // 键面内缩：左右 3.3、上 2.6。
        drawInk(canvas, text, (face.maxX - 3.3f - 6.6f * unit) * density, (face.minY + 2.6f + 8 * unit + travel) * density)
        paint.color = -0x1000000
    }

    private fun drawSymbol(
        canvas: Canvas, symbol: Symbol, w: Float, x: Float, y: Float, unit: Float, compact: Boolean, density: Float,
    ) {
        // Height of the box the symbol is aspect-fitted into, as the iOS image view does.
        val box = unit * when {
            compact -> 13f
            symbol === RETURN -> 18.5f
            symbol === GLOBE -> 17.5f
            else -> 18f
        }
        val scale = min(min(w - 9, box * 1.32f) / symbol.width, box / symbol.height) * density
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
