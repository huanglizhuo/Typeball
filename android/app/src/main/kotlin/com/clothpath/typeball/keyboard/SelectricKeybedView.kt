package com.clothpath.typeball.keyboard

import android.content.Context
import android.graphics.Canvas
import android.graphics.RectF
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

    var colors = KeyboardColors.LIGHT
        set(value) {
            field = value
            for (cap in caps) cap.colors = value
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

    var showsSideKey = true
        set(value) {
            if (field == value) return
            field = value
            caps[SelectricLayout.Keybed.globe].isHidden = !value
            caps[SelectricLayout.Keybed.space].setSpaceWidth(wide = !value)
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

    fun configure(keys: KeyRow, secondRowTen: Boolean = tenInSecondRow) {
        val next = keys.ifEmpty { KeyboardLayout.rows(KeyboardPage.LETTERS).flatten() }
        val changedTen = secondRowTen != tenInSecondRow
        tenInSecondRow = secondRowTen
        labels = next
        applyLabels()
        if (changedTen) relayout() else invalidate()
    }

    private fun applyLabels() {
        labels.zip(caps).forEach { (key, cap) -> cap.configure(key.id, key.label, hints[key.id]) }
        for (slot in labels.size until caps.size) caps[slot].isHidden = true
        caps[SelectricLayout.Keybed.tenthKey].isHidden = !tenInSecondRow
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) = relayout()

    private fun relayout() {
        keybed = SelectricLayout.Keybed.forDisplay(
            LayoutSize(width / density, height / density), showsSideKey, tenInSecondRow,
            compactLandscape = compactLandscape ?: (width > height * 2.2f && height < 195f * density),
        )
        caps[SelectricLayout.Keybed.tenthKey].isHidden = !tenInSecondRow
        val side = keybed.elementFrame
        // Extend only the transparent sides to fit the loupe's two bearings.
        val width = 62f * keybed.carriage(0f).height / 56f
        element.place(0f, 0f, width * density, side.height * density)
        moveElement()
        invalidate()
    }

    /** 与 carriage(at:) 在线段 [0,1] 上完全一致，但保留拖拽越界与归位插值时的线性位置。 */
    private fun carriageBounds(at: Float): LayoutRect {
        val left = keybed.carriage(0f)
        val span = keybed.carriage(1f).minX - left.minX
        return LayoutRect(left.minX + span * at, left.minY, left.width, left.height)
    }

    private fun moveElement() {
        val carriage = carriageBounds(fraction)
        val frame = keybed.elementFrame
        // Fractional TextureView placement bilinearly filters the entire GL
        // surface a second time. Keep the pivot on a pixel at each stop.
        val x = (keybed.bay.minX + carriage.midX) * density - element.width / 2f
        element.translationX = if (move == null) round(x) else x
        element.translationY = round((keybed.bay.minY + carriage.minY + frame.minY) * density)
    }

    /** 球头拖拽跟手：允许端点外的阻尼越界比例，并立即取消尚未播完的归位动画。 */
    fun followDragFraction(value: Float) {
        move = null
        feed = null
        fraction = value
        moveElement()
        invalidate()
    }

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
        fraction = motion.from + (motion.to - motion.from) * SelectricMotion.carriage(t).toFloat()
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

    override fun onDraw(canvas: Canvas) {
        val bay = keybed.bay
        if (bay.isEmpty) return
        val carriage = carriageBounds(fraction)
        canvas.save()
        rect.set(bay, density)
        canvas.clipRect(rect)
        val x = (bay.minX + carriage.minX) * density
        val y = (bay.minY + carriage.minY) * density
        rect.set(x, y, x + carriage.width * density, y + carriage.height * density)
        canvas.drawArt(Art.load(context, "window-carrier"), rect, paint)
        rect.offset(0f, -3.85f * carriage.height / 56 * lift * density)
        canvas.drawArt(Art.load(context, "window-ribbon"), rect, paint)
        canvas.restore()
    }

    override fun dispatchDraw(canvas: Canvas) {
        super.dispatchDraw(canvas)
        val keys = keybed.keys
        caps.forEachIndexed { index, cap -> cap.draw(canvas, keys[index], density) }
    }
}
