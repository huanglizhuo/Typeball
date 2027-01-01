package com.clothpath.typeball.keyboard

import android.content.Context
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.clothpath.typeball.R

/**
 * R69.3: the nine-key's left column. Punctuation when nothing is composed, else the readings
 * of the syllable being decided. A native scroll view, so TalkBack reads and scrolls it itself.
 */
internal class ReadingStripView(context: Context) : ScrollView(context) {
    var onReading: ((Int) -> Unit)? = null
    /** A punctuation mark, as its key on the 26-key board were tapped. */
    var onPunctuation: ((String) -> Unit)? = null
    /** Off while a draft replays, like the keys (UIView.isUserInteractionEnabled). */
    var acceptsTouches = true
    var colors = KeyboardColors.LIGHT
        set(value) {
            field = value
            for (row in rows) row.setTextColor(value.letterInk)
        }
    /** The legends' scale for the keyboard's width (R53). */
    var unit = 1f
        set(value) {
            if (field == value) return
            field = value
            for (row in rows) row.setTextSize(TypedValue.COMPLEX_UNIT_DIP, TEXT_SIZE * value)
        }

    private val column = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }
    private val rows = ArrayList<TextView>()
    private var items: List<String> = PUNCTUATION
    private var showingReadings = false
    private var itemHeight = 0

    init {
        isVerticalScrollBarEnabled = false
        isHorizontalScrollBarEnabled = false
        overScrollMode = OVER_SCROLL_NEVER
        contentDescription = context.getString(R.string.readings_strip)
        addView(column, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
        rebuild()
    }

    /** Empty shows the punctuation. The same content is left alone; a change starts at the top. */
    fun setReadings(readings: List<String>) {
        val next = readings.ifEmpty { PUNCTUATION }
        if (next == items) return
        items = next
        showingReadings = readings.isNotEmpty()
        rebuild()
    }

    /** R69.11: an item's height in pixels, given with the frame (a key row in landscape). A new one is a turn of
     *  the screen: the rows follow and the strip goes back to the top. */
    fun setItemHeight(pixels: Int) {
        if (pixels <= 0 || pixels == itemHeight) return
        itemHeight = pixels
        scrollTo(0, 0)
        for (row in rows) row.layoutParams.height = pixels
        column.forceLayout() // measured again by the place() that follows
    }

    /** R69.3：行量尺寸之前按这次要给的宽度定好字号；旋转、换了 [unit] 都走这里。 */
    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        fitRows((MeasureSpec.getSize(widthMeasureSpec) - paddingLeft - paddingRight).toFloat())
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)
    }

    /** [available] 是一行的宽度（像素）；还没量过宽度就等 [onMeasure]。 */
    private fun fitRows(available: Float = (width - paddingLeft - paddingRight).toFloat()) {
        if (available <= 0f) return
        rows.forEach { fit(it, available) }
    }

    /**
     * R69.3：一项总在一行里，放不下就按宽度缩小字号，最小缩到正常的 [SMALLEST]（同 iOS）。字宽不严格随字号
     * 线性，所以定下字号后再量一遍。字号没变就不碰视图：只换了文字的行照旧不重新排版。
     */
    private fun fit(row: TextView, available: Float) {
        val paint = row.paint
        val text = row.text
        val full = TEXT_SIZE * unit * resources.displayMetrics.density
        val current = paint.textSize
        var size = full
        paint.textSize = full
        var measured = paint.measureText(text, 0, text.length)
        while (measured > available && size > full * SMALLEST) {
            size = (size * available / measured).coerceAtLeast(full * SMALLEST)
            paint.textSize = size
            measured = paint.measureText(text, 0, text.length)
        }
        paint.textSize = current
        if (size != current) row.setTextSize(TypedValue.COMPLEX_UNIT_PX, size)
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        // A finger already down finishes its scroll.
        if (!acceptsTouches && event.actionMasked == MotionEvent.ACTION_DOWN) return false
        return super.dispatchTouchEvent(event)
    }

    private fun rebuild() {
        // Rows are reused: a text alone only redraws, a changed count relays out.
        while (rows.size < items.size) {
            val index = rows.size
            val row = TextView(context).apply {
                gravity = Gravity.CENTER
                maxLines = 1 // R69.3：读法再长也不折行，放不下由 fit 缩小字号
                setTextColor(colors.letterInk)
                setTextSize(TypedValue.COMPLEX_UNIT_DIP, TEXT_SIZE * unit)
                setOnClickListener { tapped(index) }
            }
            rows.add(row)
            column.addView(
                row,
                LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, if (itemHeight > 0) itemHeight else ViewGroup.LayoutParams.WRAP_CONTENT),
            )
        }
        while (rows.size > items.size) column.removeView(rows.removeAt(rows.lastIndex))
        rows.forEachIndexed { index, row -> row.text = items[index] }
        // R69.3：复用的行换了文字，按当前宽度重新定字号。
        fitRows()
        // The list changed shape: start at the top.
        scrollTo(0, 0)
    }

    private fun tapped(index: Int) {
        val text = items.getOrNull(index) ?: return
        if (showingReadings) onReading?.invoke(index) else onPunctuation?.invoke(text)
    }

    private companion object {
        /** 17 dp, like a legend on the caps. */
        const val TEXT_SIZE = 17f
        /** R69.3：读法放不下时，字号最小缩到正常的这么多。 */
        const val SMALLEST = 0.6f
        /** R69.3：没有拼音时的标点，点一个等于按 26 键的同一个标点键。 */
        val PUNCTUATION = listOf("，", "。", "？", "！", "、", "：", "；", "…")
    }
}
