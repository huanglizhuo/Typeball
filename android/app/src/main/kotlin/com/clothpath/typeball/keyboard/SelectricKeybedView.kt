package com.clothpath.typeball.keyboard

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.view.View
import android.view.ViewGroup
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.KeyRow
import com.clothpath.typeball.core.KeyboardLayout
import com.clothpath.typeball.core.KeyboardPage
import com.clothpath.typeball.core.LayoutRect
import com.clothpath.typeball.core.LayoutSize
import com.clothpath.typeball.core.SelectricLayout
import com.clothpath.typeball.core.SelectricMotion
import com.clothpath.typeball.core.SelectricSound
import com.clothpath.typeball.core.ShiftState
import com.clothpath.typeball.typeball.SelectricElement
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round
import kotlin.math.roundToInt

/**
 * The bay (carrier, ribbon and type element riding the rail, clipped) and the 35 caps.
 * The art is drawn on the canvas; only the element is a child view.
 */
internal class SelectricKeybedView(context: Context) : ViewGroup(context) {
    private val density = resources.displayMetrics.density
    val element = SelectricElement(context)
    private val caps = SelectricKeycap.keybed(context)
    private val paint = bitmapPaint()
    private val rect = RectF()
    private val paneRect = RectF()
    private val pane = GlassPane()
    /** R63 删除模式：整块玻璃窗染红。 */
    var erasing = false
        set(value) {
            if (field == value) return
            field = value
            fade.cancel()
            val target = if (value) 1f else 0f
            if (reduceMotion || !isAttachedToWindow) {
                eraseStrength = target
                invalidate()
            } else {
                // From the current strength, so a reversal halfway does not jump.
                fade.setFloatValues(eraseStrength, target)
                fade.start()
            }
        }
    private var eraseStrength = 0f
    private val fade = ValueAnimator().apply {
        duration = 120
        addUpdateListener {
            eraseStrength = it.animatedValue as Float
            invalidate()
        }
    }

    override fun onDetachedFromWindow() {
        fade.cancel()
        eraseStrength = if (erasing) 1f else 0f
        super.onDetachedFromWindow()
    }
    /** R61: one picture for both modes. */
    private val nameplate by lazy { Art.load(context, "nameplate") }

    var colors = KeyboardColors.LIGHT
        set(value) {
            field = value
            for (cap in caps) cap.colors = value
            stripCap.colors = value
            invalidate()
        }

    /** 长按提示的显示字符，按字母键 id 查；由键面同一来源给出。 */
    var hints: Map<String, String> = emptyMap()
        set(value) {
            field = value
            applyLabels()
            invalidate()
        }

    private var labels: KeyRow = emptyList()
    private var tenInSecondRow = false
    /** R69：首行 4 个键的版式。 */
    private var nineKeyLayout = false
    /** 侧键（地球 / 中英）的槽；九宫格里是 15。 */
    private val sideSlot get() = if (nineKeyLayout) SelectricLayout.Keybed.nineKeyGlobe else SelectricLayout.Keybed.globe
    /** R69：左列下面那一整条象牙帽，永不按下。 */
    private val stripCap = SelectricKeycap(context, SelectricKeycap.Shape.IVORY)

    var showsSideKey = true
        set(value) {
            if (field == value) return
            field = value
            applyLabels()
            relayout()
        }
    var keybed = SelectricLayout.Keybed.forDisplay(LayoutSize(0f, 0f))
        private set
    private var fraction = 0f
    var compactLandscape: Boolean? = null
        set(value) {
            if (field == value) return
            field = value
            if (width > 0 && height > 0) relayout()
        }

    private class Move(val from: Float, val to: Float, val start: Double, var cue: SelectricSound?)

    private var move: Move? = null
    private var feed: Pair<SelectricSound, Double>? = null
    private var lift = 0f

    init {
        setWillNotDraw(false)
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        addView(element)
    }

    /**
     * Caret restoration and dragging can also move the carriage. Only a recent printing
     * or spacing key can arm its escapement.
     */
    fun prepareFeed(key: String) {
        feed = when {
            key == FunctionKeyID.`return` -> SelectricSound.PLATEN to mediaTime() + 0.25
            key.length == 1 || key == FunctionKeyID.space -> SelectricSound.FEED to mediaTime() + 0.25
            else -> null
        }
    }

    val isAnimating: Boolean get() = move != null || element.isAnimating

    fun setShiftState(state: ShiftState) {
        if (caps[19].setLatch(state != ShiftState.OFF)) invalidate()
    }

    fun legend(slot: Int) = caps[slot].legend
    fun legendScale(slot: Int) = caps[slot].legendScale

    fun configure(keys: KeyRow, secondRowTen: Boolean = tenInSecondRow, nineKey: Boolean = nineKeyLayout) {
        val next = keys.ifEmpty { KeyboardLayout.rows(KeyboardPage.LETTERS).flatten() }
        val changed = secondRowTen != tenInSecondRow || nineKey != nineKeyLayout
        tenInSecondRow = secondRowTen
        nineKeyLayout = nineKey
        labels = next
        applyLabels()
        if (changed) relayout() else invalidate()
    }

    /** 隐藏只在这里决定：换了版式，上次藏下的帽要回来。 */
    private fun applyLabels() {
        labels.zip(caps).forEachIndexed { slot, (key, cap) ->
            cap.shape = SelectricKeycap.Shape(slot, nineKeyLayout)
            cap.configure(key.id, key.label, hints[key.id])
        }
        for (slot in labels.size until caps.size) caps[slot].isHidden = true
        caps[SelectricLayout.Keybed.tenthKey].isHidden = !tenInSecondRow
        caps[sideSlot].isHidden = !showsSideKey
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) = relayout()

    private fun relayout() {
        keybed = SelectricLayout.Keybed.forDisplay(
            LayoutSize(width / density, height / density), showsSideKey, tenInSecondRow,
            compactLandscape = compactLandscape ?: (width > height * 2.2f && height < 195f * density),
            nineKey = nineKeyLayout,
        )
        caps[SelectricLayout.Keybed.tenthKey].isHidden = !tenInSecondRow
        val side = keybed.elementFrame
        element.place(0f, 0f, side.width * density, side.height * density)
        buildPane()
        moveElement()
        invalidate()
    }

    private fun moveElement() {
        val carriage = keybed.carriage(fraction)
        val frame = keybed.elementFrame
        // Fractional TextureView placement bilinearly filters the entire GL
        // surface a second time. Keep the pivot on a pixel at each stop.
        val x = (keybed.bay.minX + carriage.midX) * density - element.width / 2f
        element.translationX = if (move == null) round(x) else x
        element.translationY = round((keybed.bay.minY + carriage.minY + frame.minY) * density)
    }

    /** 球头拖拽跟手：[value] 在 0..1 内（端点硬停），并立即取消尚未播完的归位动画。 */
    fun followDragFraction(value: Float) {
        move = null
        feed = null
        fraction = value
        moveElement()
        invalidate()
    }

    /** The glass at the running move's destination, in points. */
    val paneAtRest: LayoutRect get() = keybed.pane(move?.to ?: fraction)

    fun followCaret(value: Float, animated: Boolean) {
        val target = min(1f, max(0f, value))
        if (animated && !reduceMotion && isAttachedToWindow) {
            if (target == (move?.to ?: fraction)) return
            val now = mediaTime()
            val cue = feed?.takeIf { now < it.second }?.first
            val earliest = if (cue == SelectricSound.FEED) element.escapementTime else null
            move = Move(fraction, target, max(now + 0.032, earliest ?: now), cue)
            feed = null
        } else {
            move = null
            feed = null
            fraction = target
            moveElement()
            invalidate()
        }
    }

    private fun advanceCarriage(now: Double) {
        val motion = move ?: return
        val duration = min(0.38, 0.105 + 0.275 * abs(motion.to - motion.from))
        val t = (now - motion.start) / duration
        val cue = motion.cue
        if (t >= 0 && cue != null) {
            motion.cue = null
            if (t < 1) element.onSound?.invoke(cue)
        }
        // The easing overshoots a little; the pane stops dead at the ends.
        fraction = (motion.from + (motion.to - motion.from) * SelectricMotion.carriage(t).toFloat()).coerceIn(0f, 1f)
        if (t >= 1) {
            fraction = motion.to
            move = null
        }
        moveElement()
        invalidate()
    }

    fun render(depths: Map<Int, Float>, now: Double) {
        element.advance(now)
        advanceCarriage(now)
        var changed = lift != element.ribbonLift
        lift = element.ribbonLift
        caps.forEachIndexed { index, cap -> if (cap.press(depths[index] ?: 0f)) changed = true }
        if (changed) invalidate()
    }

    private fun buildPane() {
        val bay = keybed.bay
        val heightDp = height / density
        // The candidate bar's height, which scales the opening painted into the housing.
        val barHeight = heightDp * 38 / 286
        rect.set(bay, density)
        pane.build(
            opening = rect, width = keybed.pane(0f).width * density, density = density,
            rx = openingCornerX(bay, keybed.compactLandscape) * density,
            ry = openingCornerY(bay, barHeight, keybed.compactLandscape) * density,
        )
    }

    /** In pixels. Centred on the ball, which rests on whole pixels; at the ends it meets the bay exactly. */
    internal val paneBounds: RectF
        get() {
            val bay = keybed.bay
            val width = keybed.pane(0f).width * density
            val first = bay.minX * density
            val last = bay.maxX * density - width
            var left = element.translationX + element.width / 2f - width / 2
            // Half a pixel of rounding must not leave a sliver at either end.
            if (left < first + 0.51f) left = first else if (left > last - 0.51f) left = last
            paneRect.set(left, bay.minY * density, left + width, bay.maxY * density)
            return paneRect
        }

    override fun onDraw(canvas: Canvas) {
        val bay = keybed.bay
        if (bay.isEmpty) return
        val carriage = keybed.carriage(fraction)
        canvas.save()
        // The same rounded opening as the pane, or the bracket's corners show past the housing at the ends.
        canvas.clipPath(pane.opening)
        val x = (bay.minX + carriage.minX) * density
        val y = (bay.minY + carriage.minY) * density
        rect.set(x, y, x + carriage.width * density, y + carriage.height * density)
        canvas.drawArt(Art.load(context, "window-carrier"), rect, paint)
        rect.offset(0f, -3.85f * carriage.height / 56 * lift * density)
        canvas.drawArt(Art.load(context, "window-ribbon"), rect, paint)
        canvas.restore()
    }

    override fun dispatchDraw(canvas: Canvas) {
        // R50: the trimmed opening cuts the ball, the only child, top and bottom.
        canvas.save()
        if (keybed.trimmed) canvas.clipPath(pane.opening)
        super.dispatchDraw(canvas)
        canvas.restore()
        if (element.showsLoupe && !keybed.bay.isEmpty) {
            val bounds = paneBounds
            pane.draw(canvas, bounds.left, bounds.top, colors.eraseGlass, eraseStrength)
        }
        val keys = keybed.keys
        keybed.nameplate?.let {
            rect.set(it, density)
            canvas.drawArt(nameplate, rect, paint)
        }
        // R53: text and icons follow the width, against the 390 pt reference.
        val unit = legendUnit(width / density, keybed.compactLandscape)
        // R69: the strip's own cap, under the keys beside it.
        if (keybed.nineKey) stripCap.draw(canvas, keybed.strip, density, unit)
        caps.forEachIndexed { index, cap -> cap.draw(canvas, keys[index], density, unit, keybed.compactLandscape) }
    }
}

/** R53: text and icons follow the width, against the 390 pt reference. */
internal fun legendUnit(widthDp: Float, compactLandscape: Boolean): Float =
    if (compactLandscape) 1f else min(1.2f, widthDp / 390)

/**
 * The window in front of the ball, drawn around its own centre in carrier units.
 * Everything is built once per size, so drawing allocates nothing.
 */
private class GlassPane {
    /** The housing's rounded opening in view pixels; empty, so clipping everything, until built. */
    val opening = Path()
    private val window = Path()
    private val rim = Path()
    private val tintPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val rimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val eraseRim = Path()
    private val eraseFillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val eraseRimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private var halfWidth = 0f
    private var halfHeight = 0f

    // R54.2 one 1.3 rim and a barely visible side tint; no glare (R49).
    fun build(opening: RectF, width: Float, density: Float, rx: Float, ry: Float) {
        val w = width / 2
        val h = opening.height() / 2
        halfWidth = w
        halfHeight = h
        val cornerX = min(rx, w)
        val cornerY = min(ry, h)
        this.opening.rewind()
        this.opening.addRoundRect(opening, cornerX, cornerY, Path.Direction.CW)
        window.rewind()
        window.addRoundRect(-w, -h, w, h, cornerX, cornerY, Path.Direction.CW)
        val inset = 0.7f * density
        rim.rewind()
        rim.addRoundRect(
            -w + inset, -h + inset, w - inset, h - inset,
            max(0f, cornerX - 0.6f * density), max(0f, cornerY - 0.6f * density), Path.Direction.CW,
        )
        eraseRim.rewind()
        eraseRim.addRoundRect(
            -w + density, -h + density, w - density, h - density,
            max(0f, cornerX - density), max(0f, cornerY - density), Path.Direction.CW,
        )
        eraseRimPaint.strokeWidth = 2 * density
        val edge = Color.argb(26, 255, 255, 255)
        val middle = Color.argb(4, 255, 255, 255)
        tintPaint.shader = LinearGradient(
            -w, 0f, w, 0f, intArrayOf(edge, middle, middle, edge), floatArrayOf(0f, 0.05f, 0.95f, 1f), Shader.TileMode.CLAMP,
        )
        rimPaint.strokeWidth = 1.3f * density
        rimPaint.shader = LinearGradient(
            0f, -h, 0f, h,
            intArrayOf(Color.argb(235, 226, 238, 246), Color.argb(107, 196, 212, 224), Color.argb(158, 214, 228, 238)),
            floatArrayOf(0f, 0.45f, 1f), Shader.TileMode.CLAMP,
        )
    }

    fun draw(canvas: Canvas, left: Float, top: Float, eraseColor: Int, eraseStrength: Float) {
        canvas.save()
        canvas.clipPath(opening)
        canvas.translate(left + halfWidth, top + halfHeight)
        canvas.drawPath(window, tintPaint)
        canvas.drawPath(rim, rimPaint)
        if (eraseStrength > 0) {
            eraseFillPaint.color = eraseColor
            eraseFillPaint.alpha = (0.3f * 255 * eraseStrength).roundToInt()
            canvas.drawPath(window, eraseFillPaint)
            eraseRimPaint.color = eraseColor
            eraseRimPaint.alpha = (255 * eraseStrength).roundToInt()
            canvas.drawPath(eraseRim, eraseRimPaint)
        }
        canvas.restore()
    }
}
