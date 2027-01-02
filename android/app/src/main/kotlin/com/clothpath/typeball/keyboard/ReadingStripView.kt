package com.clothpath.typeball.keyboard

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Shader
import android.os.Bundle
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Scroller
import com.clothpath.typeball.R
import com.clothpath.typeball.core.LayoutRect
import com.clothpath.typeball.core.SelectricLayout
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * R69.3: the nine-key's left column, a stack of keycaps. Punctuation when nothing is composed, else
 * the readings of the syllable being decided. A native scroll view that comes to rest on whole caps.
 * A cap goes down the moment it is touched (R69.5); [keyboard] runs the press as it does its own keys'.
 */
internal class ReadingStripView(context: Context, private val keyboard: MechanicalKeyboardView) : ScrollView(context) {
    var onReading: ((Int) -> Unit)? = null
    /** Off while a draft replays, like the keys (UIView.isUserInteractionEnabled). */
    var acceptsTouches = true
    var colors = KeyboardColors.LIGHT
        set(value) {
            if (field === value) return
            field = value
            for (cap in caps) {
                cap.keycap.colors = value
                cap.invalidate()
            }
        }

    private val column = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        clipChildren = false // a cap's shadow falls outside its row
        clipToPadding = false // and the end caps' into the padding
    }
    private val caps = ArrayList<Cap>()
    private var items: List<String> = PUNCTUATION
    private var showingReadings = false

    // Pixels, from [place]: caps on a screen, one cap with its gap, the gap, the face's left edge and width.
    private var count = 4
    private var step = 0
    private var gap = 0
    private var side = 0
    private var faceWidth = 0
    private var unit = 1f
    private var compact = false

    private val density = resources.displayMetrics.density
    private val slop = ViewConfiguration.get(context).scaledTouchSlop
    /** Flings and settles here, not in the ScrollView, so that the landing is a whole cap. */
    private val scroller = Scroller(context)
    private var dragging = false
    private var animatingScroll = false

    init {
        isVerticalScrollBarEnabled = false
        isHorizontalScrollBarEnabled = false
        overScrollMode = OVER_SCROLL_NEVER
        clipChildren = false
        contentDescription = context.getString(R.string.readings_strip)
        addView(column, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
        rebuild()
    }

    /** Empty shows the punctuation. The same content is left alone; a change starts at the top. */
    fun setReadings(readings: List<String>) {
        val next = readings.ifEmpty { PUNCTUATION }
        if (next == items) return
        keyboard.cancelStrip()
        items = next
        showingReadings = readings.isNotEmpty()
        rebuild()
    }

    /**
     * R69.11: the caps of [kb], whose keybed starts at ([bedLeft], [bedTop]) pixels. The view is wider and
     * taller than the column, so that scrolling does not cut the shadows; touches outside it pass through.
     */
    fun place(kb: SelectricLayout.Keybed, bedLeft: Float, bedTop: Float, unit: Float, compact: Boolean) {
        if (kb.stripCount == 0) return
        val step = ((kb.stripItem + kb.stripGap) * density).roundToInt()
        val gap = (kb.stripGap * density).roundToInt()
        val side = (SIDE * density).roundToInt()
        val faceWidth = (kb.strip.width * density).roundToInt()
        val top = max((TOP * density).roundToInt(), gap / 2)
        val bottom = max((BOTTOM * density).roundToInt(), gap - gap / 2)
        // The hit area reaches the middle of the gap beside the keys; the view, past the shadow too.
        val hit = (((kb.strip.maxX + kb.keys[0].minX) / 2 - kb.strip.minX) * density).roundToInt()
        val width = side + max(hit, faceWidth + side)
        hitRight = side + hit
        hitTop = top - gap / 2
        hitBottom = hitTop + kb.stripCount * step
        if (step != this.step || gap != this.gap || kb.stripCount != count || faceWidth != this.faceWidth ||
            unit != this.unit || compact != this.compact
        ) {
            keyboard.cancelStrip()
            this.step = step
            this.gap = gap
            this.side = side
            this.faceWidth = faceWidth
            this.unit = unit
            this.compact = compact
            count = kb.stripCount
            column.setPadding(0, top - gap / 2, 0, bottom - (gap - gap / 2))
            faceTop = top
            faceBottom = bottom
            rebuild()
        }
        place(
            bedLeft + kb.strip.minX * density - side, bedTop + kb.strip.minY * density - top,
            width.toFloat(), (top + count * step - gap + bottom).toFloat(),
        )
    }

    private var hitTop = 0
    private var hitBottom = 0
    private var hitRight = 0
    /** The shadow margins above the first face and below the last. */
    private var faceTop = 0
    private var faceBottom = 0

    private val fade = FADE * density
    private val erase = Paint().apply {
        xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_OUT)
        shader = LinearGradient(0f, 0f, 0f, fade, Color.BLACK, Color.TRANSPARENT, Shader.TileMode.CLAMP)
    }

    private val isMoving: Boolean
        get() = dragging || !scroller.isFinished || scrollY != snapped(scrollY)

    private fun syncCapVisibility() {
        val moving = isMoving
        val first = if (step > 0) (snapped(scrollY) + step / 2) / step else 0
        val visible = first until (first + count)
        caps.forEachIndexed { index, cap ->
            cap.setDrawn(moving || index in visible)
        }
    }

    /**
     * An end with more past it fades into the caps' faces ONLY while scrolling or off-snap,
     * so snapped whole caps (such as `！` at rest) stay completely intact with their bottom shadow.
     * Off-screen caps are hidden while snapped at rest so they never peek into the shadow margins.
     */
    override fun dispatchDraw(canvas: Canvas) {
        val moving = isMoving
        val above = moving && scrollY > 0
        val below = moving && scrollY < range
        if (!above && !below) return super.dispatchDraw(canvas)
        val save = canvas.saveLayer(0f, scrollY.toFloat(), width.toFloat(), (scrollY + height).toFloat(), null)
        super.dispatchDraw(canvas)
        if (above) fadeEnd(canvas, (scrollY + faceTop).toFloat(), 1f, faceTop)
        if (below) fadeEnd(canvas, (scrollY + height - faceBottom).toFloat(), -1f, faceBottom)
        canvas.restoreToCount(save)
    }

    /** Erases all of [margin] beyond the face edge at [edge], then less and less for [fade] inwards. */
    private fun fadeEnd(canvas: Canvas, edge: Float, inwards: Float, margin: Int) {
        canvas.save()
        canvas.translate(0f, edge)
        canvas.scale(1f, inwards)
        canvas.drawRect(0f, -margin.toFloat(), width.toFloat(), fade, erase)
        canvas.restore()
    }

    /** Hidden under a finger (another page, the keyboard closed): the press is void. */
    override fun onVisibilityAggregated(isVisible: Boolean) {
        super.onVisibilityAggregated(isVisible)
        if (!isVisible) keyboard.cancelStrip()
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        // A finger already down finishes its scroll. The shadow margins belong to the keys underneath.
        if (event.actionMasked == MotionEvent.ACTION_DOWN &&
            (!acceptsTouches || event.x < side || event.x >= hitRight || event.y < hitTop || event.y >= hitBottom)
        ) return false
        return super.dispatchTouchEvent(event)
    }

    override fun onInterceptTouchEvent(event: MotionEvent): Boolean {
        val intercepted = super.onInterceptTouchEvent(event)
        if (intercepted) {
            dragging = true
            syncCapVisibility()
            invalidate()
        }
        if (event.actionMasked != MotionEvent.ACTION_DOWN || scroller.isFinished) return intercepted
        // A finger that stops a fling presses nothing.
        scroller.forceFinished(true)
        animatingScroll = false
        dragging = true
        syncCapVisibility()
        invalidate()
        return true
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_MOVE -> if (!dragging) {
                dragging = true
                syncCapVisibility()
                invalidate()
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> if (dragging) {
                dragging = false
                syncCapVisibility()
                invalidate()
            }
        }
        val handled = super.onTouchEvent(event)
        val ended = event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL
        if (ended && scroller.isFinished && snapped(scrollY) != scrollY) {
            scroller.startScroll(0, scrollY, 0, snapped(scrollY) - scrollY)
            animatingScroll = true
            syncCapVisibility()
            postInvalidateOnAnimation()
        }
        return handled
    }

    override fun onScrollChanged(l: Int, t: Int, oldl: Int, oldt: Int) {
        super.onScrollChanged(l, t, oldl, oldt)
        syncCapVisibility()
    }

    private val range get() = max(0, column.height - height)

    private fun snapped(y: Int) = if (step <= 0) y else min(range, max(0, (y + step / 2) / step * step))

    override fun fling(velocityY: Int) {
        scroller.fling(0, scrollY, 0, velocityY, 0, 0, 0, range)
        scroller.finalY = snapped(scroller.finalY)
        animatingScroll = true
        syncCapVisibility()
        postInvalidateOnAnimation()
    }

    override fun computeScroll() {
        super.computeScroll()
        if (scroller.computeScrollOffset()) {
            scrollTo(0, scroller.currY)
            syncCapVisibility()
            postInvalidateOnAnimation()
        } else if (animatingScroll) {
            animatingScroll = false
            syncCapVisibility()
            invalidate()
        }
    }

    /** TalkBack pages by a screenful of whole caps. */
    override fun performAccessibilityAction(action: Int, arguments: Bundle?): Boolean {
        val direction = when (action) {
            AccessibilityNodeInfo.ACTION_SCROLL_FORWARD, android.R.id.accessibilityActionScrollDown -> 1
            AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD, android.R.id.accessibilityActionScrollUp -> -1
            else -> return super.performAccessibilityAction(action, arguments)
        }
        val target = snapped(scrollY + direction * count * step)
        if (target == scrollY) return false
        scrollTo(0, target)
        return true
    }

    private fun rebuild() {
        // Caps are reused; a list shorter than the screen is filled with blank ones.
        val total = max(items.size, count)
        while (caps.size < total) {
            val cap = Cap(context)
            caps.add(cap)
            column.addView(cap, LinearLayout.LayoutParams(LayoutParams.MATCH_PARENT, step))
        }
        while (caps.size > total) column.removeView(caps.removeAt(caps.lastIndex))
        caps.forEachIndexed { index, cap ->
            cap.layoutParams.height = step
            cap.show(items.getOrNull(index).orEmpty(), index)
        }
        column.requestLayout()
        // The list changed shape: start at the top.
        scroller.forceFinished(true)
        animatingScroll = false
        scrollTo(0, 0)
        syncCapVisibility()
    }

    /** One cap and half the gap above and below it, which is also where it is pressed. */
    private inner class Cap(context: Context) : View(context) {
        val keycap = SelectricKeycap(context, SelectricKeycap.Shape.IVORY).also { it.colors = colors }
        private var text = ""
        private var press: Any? = null
        private var downY = 0f
        private var drawn = true

        init {
            // Only a screen reader clicks: touches never call performClick.
            setOnClickListener { press()?.let { keyboard.endStrip(it, commit = true) } }
        }

        fun setDrawn(visible: Boolean) {
            if (drawn == visible) return
            drawn = visible
            invalidate()
        }

        fun show(text: String, index: Int) {
            this.text = text
            keycap.configure("strip", text)
            keycap.word = showingReadings // "m" the size of "ni"
            // R69.3: the first reading is the one in use; the others are a little lighter.
            keycap.secondary = showingReadings && index > 0
            isSelected = showingReadings && index == 0
            contentDescription = text.ifEmpty { null }
            isClickable = text.isNotEmpty()
            importantForAccessibility = if (text.isEmpty()) IMPORTANT_FOR_ACCESSIBILITY_NO else IMPORTANT_FOR_ACCESSIBILITY_YES
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            if (!drawn) return
            val face = LayoutRect(side / density, gap / 2 / density, faceWidth / density, (step - gap) / density)
            keycap.draw(canvas, face, density, unit, compact = compact && face.height < 34f)
        }

        private fun press(): Any? {
            if (text.isEmpty()) return null
            val sink = { depth: Float -> if (keycap.press(depth)) invalidate() }
            if (!showingReadings) return keyboard.pressStrip(text, sink)
            // Looked up at the lift: pressing this cap may have typed a held key, and changed the readings.
            val reading = text
            return keyboard.pressStrip(reading.take(1), sink) {
                val index = items.indexOf(reading)
                if (showingReadings && index >= 0) onReading?.invoke(index)
            }
        }

        @SuppressLint("ClickableViewAccessibility")
        override fun onTouchEvent(event: MotionEvent): Boolean {
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downY = event.y
                    press = press()
                }
                // A slide is a scroll, also where there is nothing to scroll.
                MotionEvent.ACTION_MOVE ->
                    if (abs(event.y - downY) > slop || event.x < -slop || event.x > width + slop) end(commit = false)
                MotionEvent.ACTION_UP -> end(commit = true)
                MotionEvent.ACTION_CANCEL -> end(commit = false)
            }
            return true
        }

        private fun end(commit: Boolean) {
            press?.let { keyboard.endStrip(it, commit) }
            press = null
        }
    }

    private companion object {
        /** dp the view reaches past the column: a cap's shadow is 2 above, 3 beside and 6 below it. */
        const val SIDE = 4f
        const val TOP = 4f
        const val BOTTOM = 7f
        const val FADE = 12f
        /** R69.3：没有拼音时的标点，点一个等于按 26 键的同一个标点键。顿号在 '1' 键上。 */
        val PUNCTUATION = listOf("，", "。", "？", "！", "：", "；", "…")
    }
}
