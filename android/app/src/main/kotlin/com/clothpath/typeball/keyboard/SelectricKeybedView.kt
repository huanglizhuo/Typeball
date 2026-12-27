package com.clothpath.typeball.keyboard

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.view.View
import android.view.ViewGroup
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.KeyRow
import com.clothpath.typeball.core.KeyboardLayout
import com.clothpath.typeball.core.KeyboardPage
import com.clothpath.typeball.core.LayoutSize
import com.clothpath.typeball.core.SelectricLayout
import com.clothpath.typeball.core.SelectricMotion
import com.clothpath.typeball.core.SelectricSound
import com.clothpath.typeball.core.ShiftState
import com.clothpath.typeball.typeball.SelectricElement
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * The bay (carrier, ribbon and type element riding the rail, clipped) and the 34 caps.
 * The art is drawn on the canvas; only the element is a child view.
 */
internal class SelectricKeybedView(context: Context) : ViewGroup(context) {
    private val density = resources.displayMetrics.density
    val element = SelectricElement(context)
    private val caps = SelectricKeycap.keybed(context)
    private val paint = bitmapPaint()
    private val hintPaint = bitmapPaint()
    private val rect = RectF()

    var colors = KeyboardColors.LIGHT
        set(value) {
            field = value
            for (cap in caps) cap.colors = value
            invalidate()
        }

    /** R28: the hold symbol in the corner of each letter cap. */
    var showsHints = true
        set(value) {
            if (field == value) return
            field = value
            invalidate()
        }

    /** 长按提示的显示字符，按字母键 id 查；由键面同一来源给出。 */
    var hints: Map<String, String> = emptyMap()
        set(value) {
            field = value
            invalidate()
        }

    private var keyIds: List<String> = emptyList()
    private var depths: Map<Int, Float> = emptyMap()

    var showsSideKey = true
        set(value) {
            if (field == value) return
            field = value
            caps[SelectricLayout.Keybed.globe].isHidden = !value
            caps[SelectricLayout.Keybed.space].setSpaceWidth(wide = !value)
            relayout()
        }
    var keybed = SelectricLayout.Keybed(LayoutSize(0f, 0f))
        private set
    private var fraction = 0f

    private class Move(val from: Float, val to: Float, val start: Double, var cue: SelectricSound?)

    private var move: Move? = null
    private var feed: Pair<SelectricSound, Double>? = null
    private var lift = 0f

    init {
        setWillNotDraw(false)
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        addView(element)
        caps.forEach { it.showsHint = false }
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

    fun configure(keys: KeyRow) {
        val labels = keys.ifEmpty { KeyboardLayout.rows(KeyboardPage.LETTERS).flatten() }
        keyIds = labels.map { it.id }
        labels.zip(caps).forEach { (key, cap) -> cap.configure(key.id, key.label) }
        invalidate()
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) = relayout()

    private fun relayout() {
        keybed = SelectricLayout.Keybed(LayoutSize(width / density, height / density), showsSideKey)
        val side = keybed.elementFrame
        element.place(0f, 0f, side.width * density, side.height * density)
        moveElement()
        invalidate()
    }

    private fun moveElement() {
        val carriage = keybed.carriage(fraction)
        val frame = keybed.elementFrame
        element.translationX = (keybed.bay.minX + carriage.minX + frame.minX) * density
        element.translationY = (keybed.bay.minY + carriage.minY + frame.minY) * density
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
        this.depths = depths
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
        val carriage = keybed.carriage(fraction)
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
        caps.forEachIndexed { index, cap ->
            val face = keys[index]
            cap.draw(canvas, face, density)
            if (!showsHints || face.isEmpty) return@forEachIndexed
            val keyId = keyIds.getOrNull(index) ?: return@forEachIndexed
            val text = hints[keyId] ?: return@forEachIndexed
            val shown = max(depths[index] ?: 0f, -0.065f)
            val travel = (0.55f + 1.36f * shown) * face.height / 43.9f
            val points = minOf(11f, face.height * 0.23f, face.width * 0.32f)
            IosFont.semibold.apply(hintPaint, points * density)
            hintPaint.color = colors.holdHint
            hintPaint.textAlign = Paint.Align.RIGHT
            canvas.drawText(
                text, (face.maxX - face.width * 0.13f) * density,
                (face.minY + face.height * 0.09f + points * 0.8f + travel) * density, hintPaint,
            )
        }
    }
}
