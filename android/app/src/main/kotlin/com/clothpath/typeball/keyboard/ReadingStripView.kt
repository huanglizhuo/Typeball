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
        /** R69.3：没有拼音时的标点，点一个等于按 26 键的同一个标点键。 */
        val PUNCTUATION = listOf("，", "。", "？", "！", "、", "：", "；", "…")
    }
}
