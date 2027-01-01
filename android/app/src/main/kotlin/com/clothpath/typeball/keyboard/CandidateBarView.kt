package com.clothpath.typeball.keyboard

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.drawable.RotateDrawable
import android.text.TextUtils
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.HorizontalScrollView
import android.widget.ImageButton
import android.widget.ImageView
import com.clothpath.typeball.R
import com.clothpath.typeball.core.CandidateItem
import com.clothpath.typeball.core.DictionaryStatus
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** The four recessed menu studs are part of the casting; this is the strip printed over it. */
internal class CandidateBarView(context: Context) : ViewGroup(context) {
    private val density = resources.displayMetrics.density
    private var ink = KeyboardColors.LIGHT.ink
    private fun faded(alpha: Int) = (ink and 0xffffff) or (alpha shl 24)

    var colors = KeyboardColors.LIGHT
        set(value) {
            field = value
            ink = value.ink
            for (label in words + listOf(cursorLabel, message, selection, selectionCount) + pinyinButtons) label.color = ink
            preeditLabel.color = value.mute
            colorUndo()
            settings.imageTintList = ColorStateList.valueOf(ink)
            expand.setColorFilter(ink)
            pinyinContent.setColors(value)
            displayWords() // A disabled word is fainter.
            invalidate()
        }

    val settings = ImageButton(context)
    val words = List(3) { LabelView(context) }
    var onWord: ((Int) -> Unit)? = null
    private val undo = LabelView(context)
    private val undoArrow = context.getDrawable(R.drawable.ic_undo)!!.mutate()
    private val cursorLabel = LabelView(context)
    /** R29: what the ⌫ slide will delete; the front gives way, so the end stays. */
    private val selection = LabelView(context)
    private val selectionCount = LabelView(context)
    /** Fades the right end while more candidates remain to the right; never at the end. */
    private val pinyinRow = object : HorizontalScrollView(context) {
        init {
            isHorizontalFadingEdgeEnabled = true
            setFadingEdgeLength((20 * context.resources.displayMetrics.density).toInt())
        }
        override fun getLeftFadingEdgeStrength() = 0f
        override fun getRightFadingEdgeStrength(): Float = if (canScrollHorizontally(1)) 1f else 0f
    }
    private val pinyinContent = PinyinContent(context)
    private val preeditLabel = LabelView(context)
    private val pinyinButtons = ArrayList<LabelView>()
    private var preedit = ""
    private var pinyin: List<String> = emptyList()
    var onPinyinCandidate: ((Int) -> Unit)? = null
    private var hasMore = false
    var onLoadMore: (() -> Unit)? = null
    private val expand = ImageButton(context)
    var onExpand: (() -> Unit)? = null
    var expanded = false
        set(value) {
            field = value
            // The chevron points down to open and up to close. The drawable turns, not the
            // view, which would turn its touch area with it.
            // Not 0, the level a drawable starts at: the first setting would not turn it.
            expand.setImageLevel(if (value) 10000 else 1)
            expand.contentDescription = context.getString(if (value) R.string.collapse_candidates else R.string.expand_candidates)
        }
    private val message = LabelView(context)
    private var status: DictionaryStatus? = null
    var onRetry: (() -> Unit)? = null

    var onUndo: (() -> Unit)? = null
    /** R63.2: a finger on the strip. The view it lands on is chosen before this changes anything. */
    var onTouch: (() -> Unit)? = null

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        val handled = super.dispatchTouchEvent(event)
        if (event.actionMasked == MotionEvent.ACTION_DOWN) onTouch?.invoke()
        return handled
    }

    /** The printed strip's height. The view may be taller, so a candidate is tall enough to touch. */
    var stripHeight = 0
    var landscapeCompact = false
        set(value) {
            if (field == value) return
            field = value
            requestLayout()
            invalidate()
        }
    private var cursorShown = false
    private var undoTitle: String? = null
    private val wordTags = intArrayOf(0, 1, 2)

    init {
        setWillNotDraw(false)
        settings.contentDescription = context.getString(R.string.keyboard_settings)
        settings.isClickable = true
        settings.setImageResource(R.drawable.ic_gearshape)
        settings.scaleType = ImageView.ScaleType.CENTER_INSIDE
        settings.imageTintList = ColorStateList.valueOf(ink)
        settings.background = null
        addView(settings)

        for ((i, button) in words.withIndex()) {
            button.color = ink
            button.minimumScale = 0.75f
            button.setOnClickListener { onWord?.invoke(wordTags[i]) }
            addView(button)
        }

        colorUndo()
        undo.dimsWhenPressed = true
        undo.minimumScale = 0.75f
        undo.setOnClickListener { onUndo?.invoke() }
        addView(undo)

        cursorLabel.text = context.getString(R.string.cursor_hint)
        cursorLabel.color = ink
        addView(cursorLabel)

        selection.color = ink
        selection.struck = true
        selection.truncation = TextUtils.TruncateAt.START
        selection.resourceId = "delete.selection"
        addView(selection)
        selectionCount.color = ink
        selectionCount.font = IosFont.semibold
        selectionCount.minimumScale = 0.8f
        addView(selectionCount)

        pinyinRow.isHorizontalScrollBarEnabled = false
        pinyinRow.overScrollMode = View.OVER_SCROLL_NEVER
        pinyinRow.addView(pinyinContent)
        preeditLabel.color = colors.mute
        preeditLabel.truncation = TextUtils.TruncateAt.START
        preeditLabel.centered = false
        preeditLabel.font = IosFont.semibold
        preeditLabel.resourceId = "pinyin.preedit"
        addView(pinyinRow)
        addView(preeditLabel)
        pinyinRow.setOnScrollChangeListener { _, x, _, _, _ ->
            // Within a screenful of the end.
            if (hasMore && x + 2 * pinyinRow.width >= pinyinContent.contentWidth) post { onLoadMore?.invoke() }
        }

        expand.setImageDrawable(RotateDrawable().apply {
            drawable = context.getDrawable(R.drawable.ic_chevron_right)
            fromDegrees = 90f
            toDegrees = 270f
        })
        expand.scaleType = ImageView.ScaleType.CENTER_INSIDE
        expand.setColorFilter(ink)
        expand.background = null
        expand.setPadding(0, 0, 0, 0)
        expand.setOnClickListener { onExpand?.invoke() }
        addView(expand)
        expanded = false

        message.color = ink
        message.minimumScale = 0.75f
        message.setOnClickListener { onRetry?.invoke() }
        message.isClickable = false
        addView(message)
        updateVisibility()
    }

    /** A secondary button, quieter than the words and still 4.5:1 on its backing. */
    private fun colorUndo() {
        undo.color = faded(204)
        undo.chip = faded(23)
    }

    /** R39 借光标提示的那一行。只在栏里没有别的内容时出现（返回 true）；之后任何内容都把它撤掉。 */
    fun showHint(message: Int): Boolean {
        if (preedit.isNotEmpty() || status != null || undoTitle != null || items.isNotEmpty() ||
            currentWord != null || cursorShown || selection.text.isNotEmpty()
        ) return false
        hinting = true
        cursorLabel.text = context.getString(message)
        updateVisibility()
        return true
    }

    fun hideSwitchHint() {
        if (!hinting) return
        hinting = false
        cursorLabel.text = context.getString(R.string.cursor_hint)
        updateVisibility()
    }

    private var hinting = false

    fun showCursorMode(active: Boolean) {
        hideSwitchHint()
        cursorLabel.text = context.getString(R.string.cursor_hint)
        cursorShown = active
        updateVisibility()
    }

    /** R63.8: the hint, or how many characters this drag has deleted. */
    fun showEraseMode(deleted: Int) {
        showCursorMode(true)
        cursorLabel.text =
            if (deleted > 0) context.getString(R.string.erase_count, deleted) else context.getString(R.string.erase_hint)
    }

    fun showCursorOffset(offset: Int) {
        if (!cursorShown) return
        cursorLabel.text = when {
            offset < 0 -> "←  ${-offset}"
            offset > 0 -> "$offset  →"
            else -> context.getString(R.string.cursor_hint)
        }
    }

    fun showSelection(text: String?, steps: Int) {
        val count = if (steps > 0) context.getString(R.string.delete_count, steps) else ""
        if (selectionCount.text.isEmpty() != count.isEmpty()) requestLayout()
        selectionCount.text = count
        if (text != null) hideSwitchHint()
        selection.text = text?.replace("\n", "⏎").orEmpty()
        updateVisibility()
    }

    private fun updateVisibility() {
        val composing = preedit.isNotEmpty()
        val cursorShown = cursorShown || hinting // 两种提示占同一行。
        fun show(view: View, visible: Boolean) {
            view.visibility = if (visible) VISIBLE else INVISIBLE
        }
        val explaining = status != null && !composing
        for (word in words) show(word, !cursorShown && !composing && !explaining)
        // The undo button takes the last slot, so the first two words never move.
        if (undoTitle != null) show(words[2], false)
        show(undo, !cursorShown && !composing && !explaining && undoTitle != null)
        show(message, !cursorShown && explaining)
        show(cursorLabel, cursorShown)
        show(pinyinRow, !cursorShown && composing)
        show(preeditLabel, !cursorShown && composing)
        show(expand, !cursorShown && composing && pinyin.isNotEmpty())
        show(settings, !composing) // R59: the pinyin takes the gear's place.
        val selecting = selection.text.isNotEmpty()
        show(selection, selecting)
        show(selectionCount, selecting && selectionCount.text.isNotEmpty())
        if (selecting) for (view in words + listOf(undo, message, pinyinRow, preeditLabel, expand)) show(view, false)
        invalidate()
    }

    fun setStatus(status: DictionaryStatus?) {
        if (status == this.status) return
        this.status = status
        if (status != null) hideSwitchHint()
        message.text = when (status) {
            DictionaryStatus.PREPARING -> context.getString(R.string.dictionary_preparing)
            DictionaryStatus.FAILED -> context.getString(R.string.dictionary_failed)
            else -> ""
        }
        message.isClickable = status == DictionaryStatus.FAILED
        updateVisibility()
    }

    fun setPinyin(preedit: String, candidates: List<String>, hasMore: Boolean) {
        this.hasMore = hasMore
        if (preedit == this.preedit && candidates == pinyin) return
        if (preedit.isNotEmpty()) hideSwitchHint()
        // Appended candidates leave the row where the finger has it.
        val appends = preedit == this.preedit && candidates.size > pinyin.size &&
            candidates.subList(0, pinyin.size) == pinyin
        this.preedit = preedit
        pinyin = if (preedit.isEmpty()) emptyList() else candidates.toList()
        preeditLabel.text = preedit
        while (pinyinButtons.size < pinyin.size) {
            val button = LabelView(context)
            val tag = pinyinButtons.size
            button.resourceId = "pinyin.candidate.$tag"
            button.color = ink
            button.isClickable = true
            button.setOnClickListener { onPinyinCandidate?.invoke(tag) }
            pinyinContent.addView(button)
            pinyinButtons.add(button)
        }
        while (pinyinButtons.size > maxOf(pinyin.size, 50)) pinyinContent.removeView(pinyinButtons.removeAt(pinyinButtons.lastIndex))
        pinyinButtons.forEachIndexed { i, button ->
            button.visibility = if (i >= pinyin.size) GONE else VISIBLE
            button.text = pinyin.getOrElse(i) { "" }
        }
        updateVisibility()
        layoutPinyin()
        if (!appends) pinyinRow.scrollTo(0, 0)
    }

    /** The first candidate not fully shown in the bar; also scrolls the bar back to its start. */
    fun gridStart(): Int {
        pinyinRow.scrollTo(0, 0)
        if (pinyin.isEmpty()) return 0
        val viewport = pinyinRow.width.toFloat()
        if (viewport <= 0f) return 0
        var right = 0f
        for (i in 0 until pinyin.size) {
            right += pinyinButtons[i].layoutParams.width.toFloat()
            if (right > viewport + 0.5f) return i
        }
        return 0
    }

    /** The printed strip in dp: 29 of its 38 units in portrait, the whole slot in landscape. */
    private fun stripDp() = stripHeight / density * if (landscapeCompact) 1f else 29f / 38f

    /** [size] on the 390 pt keyboard, in pixels: follows the width, smaller on a low strip. */
    private fun fontSize(size: Float): Float {
        val wide = if (landscapeCompact) 1f else min(1.2f, width / density / 390)
        return max(10f, min(size * wide, stripDp() * size / 29)) * density
    }

    /** Where the hairline after the pinyin starts, in pixels. */
    private var pinyinLine = 0f

    /** R59: one line — the pinyin, a hairline, the candidates. */
    private fun layoutPinyin() {
        if (width == 0) return
        val px = density
        val h = stripHeight.toFloat()
        // The printed strip: 390 × 38 units with its paper inset, or the whole landscape slot.
        val unit = width / 390f
        val line = h / 38f
        val stripLeft = if (landscapeCompact) 0f else 12.7f * unit
        val stripWidth = if (landscapeCompact) width.toFloat() else 364.6f * unit
        val wellTop = if (landscapeCompact) 0f else 4.5f * line
        val wellBottom = if (landscapeCompact) h else 33.5f * line

        val size = fontSize(18f)
        preeditLabel.textSize = fontSize(14f)
        // Centred so that both sizes share a baseline.
        val shift = IosFont.semibold.baseline(0f, size) - IosFont.semibold.baseline(0f, preeditLabel.textSize)
        preeditLabel.textArea = shift to h + shift
        val start = stripLeft + 11 * px
        val labelWidth = min((if (landscapeCompact) 0.3f else 0.45f) * stripWidth, ceil(preeditLabel.measureText()) + 1)
        preeditLabel.place(start, 0f, labelWidth, h)
        pinyinLine = start + labelWidth + 9 * px

        var x = 0
        pinyinButtons.take(pinyin.size).forEachIndexed { i, button ->
            button.font = if (i == 0) IosFont.semibold else IosFont.regular
            button.textSize = size
            button.textArea = 0f to h
            // The pill's 9 pt each side, then half of the 3.5 pt gap each side.
            val buttonWidth = ceil(max(40 * px, button.measureText() + 21.5f * px)).toInt()
            button.layoutParams.width = buttonWidth
            x += buttonWidth
        }
        pinyinContent.contentWidth = x
        pinyinContent.pill = if (pinyin.isEmpty()) null else {
            RectF(1.75f * px, wellTop + 3.6f * px, pinyinButtons[0].layoutParams.width - 1.75f * px, wellBottom - 3.6f * px)
        }
        pinyinContent.radius = 5 * px
        // forceLayout, not requestLayout: this also runs inside a layout pass.
        pinyinContent.forceLayout()
        pinyinRow.forceLayout()
        // The expand key takes the right end while there is something to expand.
        val rowStart = pinyinLine + (0.7f * density) + 7 * px - 1.75f * px
        val rowEnd = when {
            landscapeCompact -> width - 44 * density
            pinyin.isEmpty() -> 374 * unit
            else -> 342 * unit
        }
        pinyinRow.place(rowStart, 0f, max(0f, rowEnd - rowStart), height.toFloat())
        pinyinContent.invalidate()
        invalidate()
    }

    /** Left edges of the hairlines now printed: after the pinyin, or between two filled slots. */
    fun hairlines(): List<Float> {
        if (preeditLabel.visibility == VISIBLE) return if (pinyin.isEmpty()) emptyList() else listOf(pinyinLine)
        fun filled(i: Int) = words[i].visibility == VISIBLE && words[i].text.isNotEmpty()
        return (1 until words.size).filter { filled(it - 1) && filled(it) }.map { words[it].x - 0.35f * density }
    }

    private val linePaint = Paint()

    override fun onDraw(canvas: Canvas) {
        linePaint.color = colors.line
        val half = min(14f, stripDp() * 0.5f) / 2 * density
        val middle = stripHeight / 2f
        for (x in hairlines()) canvas.drawRect(x, middle - half, x + 0.7f * density, middle + half, linePaint)
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        if (landscapeCompact) return layoutLandscapeBar(l, t, r, b)
        val w = (r - l).toFloat()
        val h = stripHeight.toFloat()
        val unit = w / 390
        settings.place(0f, 0f, 51 * unit, h)
        val icon = min(18 * density, h * (29f / 38f) * 0.75f).roundToInt()
        settings.setPadding(
            ((51 * unit - icon) / 2f).roundToInt().coerceAtLeast(0),
            ((h - icon) / 2f).roundToInt().coerceAtLeast(0),
            ((51 * unit - icon) / 2f).roundToInt().coerceAtLeast(0),
            ((h - icon) / 2f).roundToInt().coerceAtLeast(0),
        )
        val size = min(19f, max(11f, h / density * 0.392f)) * density
        cursorLabel.minimumScale = 1f
        words.forEachIndexed { i, button ->
            button.textSize = fontSize(18f)
            button.place((51 + 103 * i) * unit, 0f, 103 * unit, h)
        }
        undo.textSize = size * 0.85f
        undo.place(257 * unit, 0f, 103 * unit, h)
        cursorLabel.textSize = 13 * resources.configuration.fontScale * density
        cursorLabel.place(51 * unit, 0f, 309 * unit, h)
        expand.setPadding(0, 0, 0, b - t - stripHeight)
        expand.place(342 * unit, 0f, 48 * unit, (b - t).toFloat())
        selection.textSize = size
        val countWidth = if (selectionCount.text.isEmpty()) 0f else min(92 * density, 99 * unit)
        selectionCount.textSize = min(13 * density, size)
        selectionCount.place(54 * unit, 0f, countWidth, h)
        selection.place(56 * unit + countWidth, 0f, 299 * unit - countWidth, h)
        message.textSize = size
        message.place(51 * unit, 0f, 309 * unit, h)
        layoutPinyin()
    }

    private fun layoutLandscapeBar(l: Int, t: Int, r: Int, b: Int) {
        val w = (r - l).toFloat()
        val h = stripHeight.toFloat()
        val touchH = (b - t).toFloat()
        val rightLimit = (w - 44 * density).coerceAtLeast(0f)
        settings.place(0f, 0f, 44 * density, h)
        val icon = min(18 * density, h * 0.68f).roundToInt()
        settings.setPadding(
            ((44 * density - icon) / 2f).roundToInt().coerceAtLeast(0),
            ((h - icon) / 2f).roundToInt().coerceAtLeast(0),
            ((44 * density - icon) / 2f).roundToInt().coerceAtLeast(0),
            ((h - icon) / 2f).roundToInt().coerceAtLeast(0),
        )
        expand.setPadding(0, 0, 0, (touchH - h).roundToInt().coerceAtLeast(0))
        expand.place(rightLimit, 0f, (w - rightLimit).coerceAtLeast(0f), touchH)
        val slotStart = 46 * density
        // R64 这一排出现时没有展开键，不留它的位置。
        val end = (w - 2 * density).coerceAtLeast(0f)
        val slotW = min(160 * density, ((end - slotStart) / 3f).coerceAtLeast(0f))
        val size = 17 * density
        words.forEachIndexed { i, button ->
            button.textSize = fontSize(18f)
            button.textArea = 0f to h
            button.place(slotStart + i * slotW, 0f, slotW, touchH)
        }
        undo.textSize = size * 0.85f
        undo.textArea = 0f to h
        undo.place(slotStart + 2 * slotW, 0f, slotW, touchH)
        cursorLabel.textSize = 13 * resources.configuration.fontScale * density
        cursorLabel.textArea = 0f to h
        cursorLabel.minimumScale = 0.7f
        cursorLabel.place(slotStart, 0f, (end - slotStart).coerceAtLeast(0f), touchH)
        selection.textSize = size
        selection.textArea = 0f to h
        val countWidth = if (selectionCount.text.isEmpty()) 0f else min(84 * density, (end - slotStart).coerceAtLeast(0f) * 0.4f)
        selectionCount.textSize = min(13 * density, size)
        selectionCount.textArea = 0f to h
        selectionCount.place(slotStart, 0f, countWidth, touchH)
        selection.place(slotStart + countWidth, 0f, (end - slotStart - countWidth).coerceAtLeast(0f), touchH)
        message.textSize = size
        message.textArea = 0f to h
        message.place(slotStart, 0f, (end - slotStart).coerceAtLeast(0f), touchH)
        layoutPinyin()
    }

    private var items: List<CandidateItem> = emptyList()
    private var currentWord: String? = null

    /** R30.5: the item that space will use, printed semibold. */
    private var strong: Int? = null

    fun setItems(items: List<CandidateItem>, currentWord: String?, strong: Int? = null) {
        if (items.isNotEmpty() || currentWord != null) hideSwitchHint()
        this.strong = strong
        this.items = items
        this.currentWord = currentWord
        displayWords()
    }

    private fun displayWords() {
        words.forEachIndexed { i, button ->
            val index = i - if (currentWord == null) 0 else 1
            val item = items.getOrNull(index)
            button.text = (if (index < 0) currentWord else item?.word) ?: ""
            wordTags[i] = index
            button.font = if (index == strong) IosFont.semibold else IosFont.regular
            button.invalidate()
            val enabled = index < 0 || item != null
            button.isEnabled = enabled
            button.isClickable = enabled
            button.color = if (enabled) ink else faded(166)
        }
        invalidate()
    }

    /** [title] is what is read out; [shown] is printed, behind the arrow if [arrow]. */
    fun updateUndo(title: String?, shown: String? = title, arrow: Boolean = false) {
        if (title != null) hideSwitchHint()
        undoTitle = title
        undo.icon = if (arrow) undoArrow else null
        undo.text = shown ?: ""
        undo.contentDescription = title // After the text, which sets its own.
        updateVisibility()
        displayWords()
    }

    /** The scrolling row: buttons side by side, the first candidate's pill behind it. */
    private class PinyinContent(context: Context) : ViewGroup(context) {
        var contentWidth = 0
        var pill: RectF? = null
        var radius = 0f
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

        fun setColors(colors: KeyboardColors) {
            paint.color = colors.pill
            invalidate()
        }

        init {
            setWillNotDraw(false)
            setColors(KeyboardColors.LIGHT)
        }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val h = MeasureSpec.getSize(heightMeasureSpec)
            for (i in 0 until childCount) {
                val child = getChildAt(i)
                if (child.visibility == GONE) continue
                child.measure(
                    MeasureSpec.makeMeasureSpec(child.layoutParams.width, MeasureSpec.EXACTLY),
                    MeasureSpec.makeMeasureSpec(h, MeasureSpec.EXACTLY)
                )
            }
            setMeasuredDimension(contentWidth, h)
        }

        override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
            var x = 0
            for (i in 0 until childCount) {
                val child = getChildAt(i)
                if (child.visibility == GONE) continue
                child.layout(x, 0, x + child.measuredWidth, b - t)
                x += child.measuredWidth
            }
        }

        override fun onDraw(canvas: Canvas) {
            pill?.let { canvas.drawRoundRect(it, radius, radius, paint) }
        }
    }
}
