package com.clothpath.typeball.host

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.text.LineBreaker
import android.icu.text.BreakIterator
import android.os.Build
import android.text.Editable
import android.text.GetChars
import android.text.InputType
import android.text.Layout
import android.text.Spannable
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.TextPaint
import android.text.TextWatcher
import android.text.method.TransformationMethod
import android.text.style.LineHeightSpan
import android.text.style.MetricAffectingSpan
import android.view.DragEvent
import android.view.GestureDetector
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.EditText
import android.widget.OverScroller
import kotlin.math.max
import kotlin.math.roundToInt

private const val JOINER = '\u200D'

/**
 * The manuscript type measure: system monospace bold 19, a 14 advance on a 37 line, wrapping at
 * any character with trailing spaces hanging, as TextKit's byCharWrapping does.
 *
 * Android can only wrap at words, so the EditText lays out a stand-in: every character is an
 * unbreakable "x" (a zero-width joiner for the rest of a grapheme and for a hanging space),
 * widened to the real glyph's advance. The stand-in is transparent; [drawGlyphs] prints the
 * real text at its positions. Caret, selection, hit testing and the IME stay native.
 */
class TrialTextView(context: Context) : EditText(context) {
    var onSelection: (() -> Unit)? = null
    var onEdit: (() -> Unit)? = null
    var onScroll: (() -> Unit)? = null
    var onFloatingCursorChanged: ((Boolean) -> Unit)? = null
    var onFloatingCursorPoint: ((Float, Float) -> Unit)? = null
    var isFloatingCursorActive = false
        private set

    private val density = resources.displayMetrics.density
    private var loading = false
    private val glyphPaint = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG)
    private val floatingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = WorkbenchStyle.Trial.caret
        style = Paint.Style.FILL
        setShadowLayer(4f * density, 0f, 2f * density, 0x44000000)
    }
    private var floatingX = 0f
    private var floatingY = 0f
    private var floatingMinY = 0f
    private var floatingMaxY = 0f
    private var lastFloatingTimeNs = 0L
    private val scroller = OverScroller(context)
    private val clusters = BreakIterator.getCharacterInstance()

    /** The unrounded width of one glyph of the face; measureText rounds up. */
    private val cell by lazy { natural("x", 0, 1) }

    private class Join : MetricAffectingSpan() {
        override fun updateDrawState(paint: TextPaint) = Unit
        override fun updateMeasureState(paint: TextPaint) = Unit
    }

    private class Wide(val scale: Float) : MetricAffectingSpan() {
        override fun updateDrawState(paint: TextPaint) = updateMeasureState(paint)
        override fun updateMeasureState(paint: TextPaint) {
            paint.textScaleX = scale
        }
    }

    private val lineHeightSpan = object : LineHeightSpan {
        override fun chooseHeight(text: CharSequence, start: Int, end: Int, spanstartv: Int, v: Int, fm: Paint.FontMetricsInt) {
            fm.ascent = -(BASELINE * density).roundToInt()
            fm.descent = (LINE * density).roundToInt() + fm.ascent
            fm.top = fm.ascent
            fm.bottom = fm.descent
        }
    }

    /** The stand-in described above, live over the editable text. */
    private class Masked(private val source: Spanned) : Spanned by source, GetChars {
        override fun getChars(start: Int, end: Int, dest: CharArray, offset: Int) {
            for (i in start until end) dest[offset + i - start] = if (source[i] == '\n') '\n' else 'x'
            for (span in source.getSpans(start, end, Join::class.java)) {
                val i = source.getSpanStart(span)
                if (i in start until end) dest[offset + i - start] = JOINER
            }
        }

        override fun get(index: Int) = CharArray(1).also { getChars(index, index + 1, it, 0) }[0]
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = toString().substring(startIndex, endIndex)
        override fun toString() = String(CharArray(length).also { getChars(0, length, it, 0) })
    }

    init {
        // Not wrap_content, or a change of text drops the layout until the next layout pass.
        layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        background = null
        includeFontPadding = false
        if (Build.VERSION.SDK_INT >= 28) isFallbackLineSpacing = false
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or
            InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        gravity = Gravity.TOP or Gravity.START
        breakStrategy = LineBreaker.BREAK_STRATEGY_SIMPLE
        hyphenationFrequency = Layout.HYPHENATION_FREQUENCY_NONE
        paintFlags = paintFlags or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG
        typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX, FONT * density)
        glyphPaint.typeface = typeface
        glyphPaint.textSize = FONT * density
        // The stand-in is stretched, never letter-spaced: Android 15 trims letter spacing
        // at both ends of a line, which would move the first column.
        textScaleX = ADVANCE * density / cell
        setTextColor(Color.TRANSPARENT)
        // TextView clips to its top padding once scrolled; the manuscript must stay visible
        // above the printing line. A shadow offset widens that clip.
        setShadowLayer(0.01f, 0f, -4000f * density, 0)
        isVerticalScrollBarEnabled = false
        overScrollMode = View.OVER_SCROLL_NEVER
        highlightColor = WorkbenchStyle.Trial.caret and 0xFFFFFF or (0x33 shl 24)
        if (Build.VERSION.SDK_INT >= 29) {
            textSelectHandle?.mutate()?.apply { setTint(WorkbenchStyle.Trial.caret) }?.let { setTextSelectHandle(it) }
            textSelectHandleLeft?.mutate()?.apply { setTint(WorkbenchStyle.Trial.caret) }?.let { setTextSelectHandleLeft(it) }
            textSelectHandleRight?.mutate()?.apply { setTint(WorkbenchStyle.Trial.caret) }?.let { setTextSelectHandleRight(it) }
        }
        transformationMethod = object : TransformationMethod {
            override fun getTransformation(source: CharSequence, view: View): CharSequence = Masked(source as Spanned)
            override fun onFocusChanged(v: View, t: CharSequence, focused: Boolean, direction: Int, rect: Rect?) = Unit
        }
        attachSpans(editableText)
        shapeCaret()
        addTextChangedListener(object : TextWatcher {
            private var from = 0
            private var to = 0
            override fun beforeTextChanged(s: CharSequence, start: Int, count: Int, after: Int) = Unit
            override fun onTextChanged(s: CharSequence, start: Int, before: Int, count: Int) {
                from = start
                to = start + count
            }

            override fun afterTextChanged(s: Editable) {
                reshape(from, to)
                shapeCaret()
                if (!loading) onEdit?.invoke()
            }
        })
    }

    private var caret: GradientDrawable? = null

    /**
     * UIKit's caret is 2 wide and reaches 2 below the 37 line. One drawable, reshaped in place:
     * assigning a new one during a text change can leave the editor without a caret.
     */
    private fun shapeCaret() {
        if (Build.VERSION.SDK_INT < 29) return
        val drawable = caret ?: GradientDrawable().also {
            it.setColor(WorkbenchStyle.Trial.caret)
            it.setSize((2 * density).roundToInt(), 0)
            caret = it
        }
        // Layout ignores the line height span while there is no text; the caret does not.
        val metrics = paint.fontMetricsInt
        val missing = if (text.isEmpty()) (LINE * density).roundToInt() - (metrics.descent - metrics.ascent) else 0
        drawable.setPadding(0, 0, 0, missing + (2 * density).roundToInt())
        if (textCursorDrawable !== drawable) textCursorDrawable = drawable
    }

    private fun attachSpans(text: Spannable) {
        text.setSpan(lineHeightSpan, 0, text.length, Spanned.SPAN_INCLUSIVE_INCLUSIVE)
    }

    /** Replaces the text without reporting an edit; also forgets the undo history. */
    fun load(text: String, location: Int, length: Int) {
        loading = true
        // The line height goes in with the text: added later it would not reflow the layout.
        setText(SpannableStringBuilder(text).apply { attachSpans(this) })
        reshape(0, this.text.length)
        setSelection(location, location + length)
        loading = false
    }

    /** Adds one printed grapheme at the end. */
    fun type(character: String) {
        editableText.append(character)
        setSelection(editableText.length)
    }

    private fun natural(text: CharSequence, start: Int, end: Int) =
        glyphPaint.getRunAdvance(text, start, end, start, end, false, end)

    private fun advance(text: CharSequence, start: Int, end: Int): Float =
        if (end - start == 1 && text[start] < '\u007F') ADVANCE * density
        else natural(text, start, end) + ADVANCE * density - cell

    /** Recomputes the widths and hanging spaces of the paragraphs touching [from]..[to]. */
    private fun reshape(from: Int, to: Int) {
        val text = editableText
        val usable = width - paddingLeft - paddingRight
        val start = text.lastIndexOf('\n', from - 1) + 1
        val end = text.indexOf('\n', to).let { if (it < 0) text.length else it }
        val paragraph = text.substring(start, end)
        clusters.setText(paragraph)
        val wanted = ArrayList<Pair<Int, Float?>>()
        var x = 0f
        var from0 = 0
        var to0 = clusters.next()
        while (to0 != BreakIterator.DONE) {
            val at = start + from0
            for (i in at + 1 until start + to0) wanted.add(i to null)
            val newline = paragraph[from0] == '\n' || paragraph[from0] == '\r'
            val advance = if (newline) 0f else advance(paragraph, from0, to0)
            val overflows = usable > 0 && x > 0 && x + advance > usable + 0.5f
            if (newline) {
                x = 0f
            } else if (overflows && paragraph[from0] == ' ') {
                wanted.add(at to null)
            } else {
                x = if (overflows) advance else x + advance
                if (advance != ADVANCE * density) wanted.add(at to advance / cell)
            }
            from0 = to0
            to0 = clusters.next()
        }
        val old = text.getSpans(start, end, MetricAffectingSpan::class.java)
            .filter { (it is Join || it is Wide) && text.getSpanStart(it) in start until end }
        val current = old.map { text.getSpanStart(it) to (it as? Wide)?.scale }
        if (current.sortedBy { it.first } == wanted) return
        old.forEach(text::removeSpan)
        for ((i, scale) in wanted) {
            text.setSpan(if (scale == null) Join() else Wide(scale), i, i + 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        if (w != oldw) reshape(0, text.length)
    }

    /** Prints the glyphs between two heights of the content, at the stand-in's positions. */
    fun drawGlyphs(canvas: Canvas, color: Int, top: Int, bottom: Int) {
        val layout = layout ?: return
        val text = editableText
        glyphPaint.color = color
        val first = layout.getLineForVertical(top - totalPaddingTop)
        val last = layout.getLineForVertical(bottom - totalPaddingTop)
        val words = BreakIterator.getCharacterInstance()
        for (line in first..last) {
            val start = layout.getLineStart(line).coerceAtMost(text.length)
            val row = text.substring(start, layout.getLineEnd(line).coerceIn(start, text.length))
            words.setText(row)
            val baseline = (totalPaddingTop + layout.getLineBaseline(line)).toFloat()
            var from = 0
            var to = words.next()
            while (to != BreakIterator.DONE) {
                if (row[from] != ' ' && row[from] != '\n') {
                    val x = totalPaddingLeft + layout.getPrimaryHorizontal(start + from)
                    canvas.drawText(row, from, to, x, baseline, glyphPaint)
                }
                from = to
                to = words.next()
            }
        }
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        drawGlyphs(canvas, INK, scrollY, scrollY + height)
        if (isFloatingCursorActive) {
            val halfW = 1.4f * density
            val halfH = (LINE * 0.56f) * density
            val radius = halfW
            canvas.drawRoundRect(
                floatingX - halfW, floatingY - halfH,
                floatingX + halfW, floatingY + halfH,
                radius, radius, floatingPaint,
            )
        }
    }

    fun beginFloatingCursor() {
        if (isFloatingCursorActive) return
        val layout = layout
        val pos = maxOf(0, selectionEnd).coerceAtMost(text.length)
        if (layout != null) {
            val line = layout.getLineForOffset(pos)
            floatingX = totalPaddingLeft + layout.getPrimaryHorizontal(pos)
            floatingY = totalPaddingTop + (layout.getLineTop(line) + layout.getLineBottom(line)) / 2f
            floatingMinY = totalPaddingTop.toFloat()
            floatingMaxY = max(totalPaddingTop + LINE * density, totalPaddingTop + layout.height.toFloat())
        } else {
            floatingX = totalPaddingLeft.toFloat()
            floatingY = totalPaddingTop + (LINE * density) / 2f
            floatingMinY = totalPaddingTop.toFloat()
            floatingMaxY = totalPaddingTop + LINE * density
        }
        isFloatingCursorActive = true
        lastFloatingTimeNs = System.nanoTime()
        onFloatingCursorChanged?.invoke(true)
        invalidate()
    }

    fun updateFloatingCursor(dxDp: Float, dyDp: Float) {
        if (!isFloatingCursorActive) beginFloatingCursor()
        val now = System.nanoTime()
        val dtSec = (now - lastFloatingTimeNs) / 1e9f
        lastFloatingTimeNs = now
        val speedBoost = if (dtSec > 0.002f && dtSec < 0.15f) {
            val speed = kotlin.math.hypot(dxDp.toDouble(), dyDp.toDouble()).toFloat() / dtSec
            val ramp = ((speed - 200f) / 700f).coerceIn(0f, 1f)
            1f + 0.8f * ramp
        } else {
            1f
        }
        val minX = totalPaddingLeft.toFloat()
        val maxX = max(minX, (width - totalPaddingRight).toFloat())
        floatingX = (floatingX + dxDp * density * 1.35f * speedBoost).coerceIn(minX, maxX)
        floatingY = (floatingY + dyDp * density * 1.2f * speedBoost).coerceIn(floatingMinY, floatingMaxY)
        val layout = layout
        if (layout != null) {
            val topMargin = 24f * density
            val bottomMargin = 16f * density
            val maxScroll = max(0, layout.height + totalPaddingTop + totalPaddingBottom - height)
            if (floatingY < scrollY + topMargin) {
                scrollTo(0, max(0, (floatingY - topMargin).roundToInt()))
            } else if (floatingY > scrollY + height - bottomMargin) {
                scrollTo(0, minOf(maxScroll, (floatingY - (height - bottomMargin)).roundToInt()))
            }
            val line = layout.getLineForVertical((floatingY - totalPaddingTop).roundToInt().coerceIn(0, max(0, layout.height - 1)))
            val offset = layout.getOffsetForHorizontal(line, (floatingX - totalPaddingLeft).coerceAtLeast(0f)).coerceIn(0, text.length)
            if (selectionStart != offset || selectionEnd != offset) {
                setSelection(offset)
            }
        }
        onFloatingCursorPoint?.invoke(floatingX, floatingY)
        invalidate()
    }

    fun endFloatingCursor() {
        if (!isFloatingCursorActive) return
        val layout = layout
        if (layout != null) {
            val line = layout.getLineForVertical((floatingY - totalPaddingTop).roundToInt().coerceIn(0, max(0, layout.height - 1)))
            val offset = layout.getOffsetForHorizontal(line, (floatingX - totalPaddingLeft).coerceAtLeast(0f)).coerceIn(0, text.length)
            if (selectionStart != offset || selectionEnd != offset) {
                setSelection(offset)
            }
        }
        isFloatingCursorActive = false
        invalidate()
        onFloatingCursorChanged?.invoke(false)
    }

    /** The page places the caret on the printing line itself. */
    override fun bringPointIntoView(offset: Int) = false

    override fun onSelectionChanged(selStart: Int, selEnd: Int) {
        super.onSelectionChanged(selStart, selEnd)
        // Also called by the superclass constructor, when the callback is still null.
        if (!loading) onSelection?.invoke()
    }

    override fun onScrollChanged(horiz: Int, vert: Int, oldHoriz: Int, oldVert: Int) {
        super.onScrollChanged(horiz, vert, oldHoriz, oldVert)
        // The layout is stale until a load has finished.
        if (!loading) onScroll?.invoke()
    }

    // Momentum for a drag, which TextView alone does not have.

    private val gestures = GestureDetector(context, object : GestureDetector.SimpleOnGestureListener() {
        override fun onFling(e1: MotionEvent?, e2: MotionEvent, velocityX: Float, velocityY: Float): Boolean {
            val layout = layout ?: return false
            val limit = max(0, layout.height - (height - totalPaddingTop - totalPaddingBottom))
            scroller.fling(0, scrollY, 0, -velocityY.toInt(), 0, 0, 0, limit)
            postInvalidateOnAnimation()
            return false
        }
    })

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) scroller.forceFinished(true)
        gestures.onTouchEvent(event)
        return super.onTouchEvent(event)
    }

    override fun computeScroll() {
        if (scroller.computeScrollOffset()) {
            scrollTo(0, scroller.currY)
            postInvalidateOnAnimation()
        }
    }

    // Everything that leaves the view must be the real text, never the stand-in.

    override fun onTextContextMenuItem(id: Int): Boolean {
        val from = minOf(selectionStart, selectionEnd)
        val to = maxOf(selectionStart, selectionEnd)
        return when (id) {
            android.R.id.copy, android.R.id.cut -> {
                if (from < to) {
                    context.getSystemService(ClipboardManager::class.java)
                        .setPrimaryClip(ClipData.newPlainText(null, text.substring(from, to)))
                    if (id == android.R.id.cut) text.delete(from, to) else setSelection(to)
                }
                true
            }
            // Pasted styling would break the type measure.
            android.R.id.paste -> super.onTextContextMenuItem(android.R.id.pasteAsPlainText)
            android.R.id.shareText -> true
            else -> super.onTextContextMenuItem(id)
        }
    }

    override fun onDragEvent(event: DragEvent) = false

    override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
        super.onInitializeAccessibilityNodeInfo(info)
        info.text = text.toString()
    }

    override fun onPopulateAccessibilityEvent(event: AccessibilityEvent) {
        super.onPopulateAccessibilityEvent(event)
        event.text.clear()
        event.text.add(text.toString())
    }

    companion object {
        const val INK = 0xFF13232C.toInt()
        const val FONT = 19f
        const val ADVANCE = 14f
        const val LINE = 37f
        /** Below the line top: minimumLineHeight 37 with baselineOffset 5. */
        const val BASELINE = 26f
    }
}
