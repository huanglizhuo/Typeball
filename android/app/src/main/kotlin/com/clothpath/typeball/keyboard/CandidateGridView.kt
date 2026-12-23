package com.clothpath.typeball.keyboard

import android.content.Context
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.InsetDrawable
import android.graphics.drawable.StateListDrawable
import android.view.View
import android.view.ViewGroup
import android.widget.AbsListView
import android.widget.BaseAdapter
import android.widget.LinearLayout
import android.widget.ListView
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/**
 * The expanded candidates, over the key area: cells of their own width packed into rows,
 * which the platform list recycles, so thousands of candidates cost a screenful of views.
 */
internal class CandidateGridView(context: Context) : ListView(context) {
    var onSelect: ((Int) -> Unit)? = null
    var onLoadMore: (() -> Unit)? = null

    private val density = resources.displayMetrics.density
    private val measure = LabelView(context)
    private var preedit = ""
    private var candidates: List<String> = emptyList()
    private var hasMore = false
    private var requested = false
    private val widths = ArrayList<Int>()
    private val rows = ArrayList<IntRange>()

    private val rowsAdapter = object : BaseAdapter() {
        override fun getCount() = rows.size
        override fun getItem(position: Int) = rows[position]
        override fun getItemId(position: Int) = position.toLong()
        override fun getView(position: Int, convertView: View?, parent: ViewGroup) =
            row(position, convertView as LinearLayout? ?: LinearLayout(context))
    }

    var colors = KeyboardColors.LIGHT
        set(value) {
            field = value
            paintColors()
            // The cells on screen and in the recycler are bound again.
            rowsAdapter.notifyDataSetChanged()
        }

    private fun paintColors() {
        setBackgroundColor(colors.enamel)
        divider = ColorDrawable(rgb(colors.ink, 0.12f))
        // A new divider takes its own height, which a colour does not have.
        dividerHeight = max(1, resources.displayMetrics.density.toInt())
    }

    init {
        paintColors()
        clipToPadding = true
        selector = ColorDrawable(0)
        itemsCanFocus = true
        adapter = rowsAdapter
        setOnScrollListener(object : OnScrollListener {
            override fun onScrollStateChanged(view: AbsListView, scrollState: Int) = Unit
            override fun onScroll(view: AbsListView, first: Int, visible: Int, total: Int) {
                if (!hasMore || requested || visible == 0 || first + visible < total - 2) return
                requested = true
                // Not from inside the list's own layout.
                post { onLoadMore?.invoke() }
            }
        })
    }

    /** More of the same composition is appended in place; anything else starts at the top. */
    fun show(preedit: String, candidates: List<String>, hasMore: Boolean) {
        val appends = preedit == this.preedit && candidates.size >= this.candidates.size &&
            candidates.subList(0, this.candidates.size) == this.candidates
        this.hasMore = hasMore
        requested = false
        if (appends && candidates.size == this.candidates.size) return
        this.preedit = preedit
        this.candidates = candidates
        if (!appends) {
            widths.clear()
            rows.clear()
        }
        pack()
        rowsAdapter.notifyDataSetChanged()
        if (!appends) scrollToTop()
    }

    fun scrollToTop() {
        smoothScrollBy(0, 0) // Stops a fling.
        setSelection(0)
    }

    /** Fills rows from the first candidate that is not in a full one. */
    private fun pack() {
        if (width == 0) return
        var start = if (rows.isEmpty()) 0 else rows.removeAt(rows.lastIndex).first
        var used = 0
        for (i in start until candidates.size) {
            if (i == widths.size) widths.add(cellWidth(i))
            if (i > start && used + widths[i] > width) {
                rows.add(start until i)
                start = i
                used = 0
            }
            used += widths[i]
        }
        if (start < candidates.size) rows.add(start until candidates.size)
    }

    private fun style(label: LabelView, index: Int) {
        label.font = if (index == 0) IosFont.semibold else IosFont.regular
        label.textSize = 19 * density
        label.minimumScale = 0.6f
        label.text = candidates[index]
    }

    private fun cellWidth(index: Int): Int {
        style(measure, index)
        return min(width, ceil(max(52 * density, measure.measureText() + 28 * density)).toInt())
    }

    private val rowHeight get() = ((if (height < 200 * density) 40 else 46) * density).toInt()

    private fun row(position: Int, view: LinearLayout): View {
        val range = rows[position]
        view.layoutParams = AbsListView.LayoutParams(AbsListView.LayoutParams.MATCH_PARENT, rowHeight)
        while (view.childCount < range.count()) view.addView(cell())
        for (i in 0 until view.childCount) {
            val label = view.getChildAt(i) as LabelView
            val index = range.first + i
            label.visibility = if (index > range.last) View.GONE else View.VISIBLE
            if (index > range.last) continue
            style(label, index)
            if (label.tag !== colors) paintCell(label)
            label.resourceId = "pinyin.grid.$index"
            label.isSelected = index == 0
            label.setOnClickListener { onSelect?.invoke(index) }
            // Full rows share their spare width; the last one stays at the left.
            val stretch = if (position < rows.lastIndex) widths[index].toFloat() else 0f
            label.layoutParams = LinearLayout.LayoutParams(widths[index], LinearLayout.LayoutParams.MATCH_PARENT, stretch)
        }
        return view
    }

    private fun cell() = LabelView(context).apply { isClickable = true }

    private fun paintCell(cell: LabelView) = with(cell) {
        tag = colors
        color = colors.ink
        val fill = InsetDrawable(
            GradientDrawable().apply {
                cornerRadius = 6 * density
                setColor(rgb(this@CandidateGridView.colors.ink, this@CandidateGridView.colors.highlight))
            },
            (3 * density).toInt(),
        )
        background = StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_pressed), fill)
            addState(intArrayOf(android.R.attr.state_selected), fill)
            addState(intArrayOf(), ColorDrawable(0))
        }
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        widths.clear()
        rows.clear()
        pack()
        rowsAdapter.notifyDataSetChanged()
    }
}
