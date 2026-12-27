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
import android.widget.ListView
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * The expanded candidates, over the key area: a fixed five-column grid packed into rows
 * which the platform list recycles, so thousands of candidates cost a screenful of views.
 * Taps report the original candidate index; the first row does not stretch a partial row.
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
    private var start = 0
    private val spans = HashMap<Int, Int>()
    private val rows = ArrayList<ArrayList<Cell>>()

    private class Cell(val index: Int, val column: Int, val span: Int)
    internal val startIndex get() = start

    private val rowsAdapter = object : BaseAdapter() {
        override fun getCount() = rows.size
        override fun getItem(position: Int) = rows[position]
        override fun getItemId(position: Int) = position.toLong()
        override fun getView(position: Int, convertView: View?, parent: ViewGroup) =
            row(position, convertView as GridRow? ?: GridRow(context))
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
    fun show(preedit: String, candidates: List<String>, hasMore: Boolean, startIndex: Int? = null) {
        val previousSize = this.candidates.size
        val samePreedit = preedit == this.preedit
        val samePrefix = samePreedit && candidates.size >= previousSize &&
            candidates.subList(0, previousSize) == this.candidates
        val appends = startIndex == null && samePrefix
        this.hasMore = hasMore
        requested = false
        if (appends && candidates.size == previousSize) return
        val nextStart = (if (!samePreedit) startIndex ?: 0 else startIndex ?: start).coerceIn(0, candidates.size)
        val fullRepack = !appends || nextStart != start
        if (!samePrefix) spans.clear()
        this.start = nextStart
        this.preedit = preedit
        this.candidates = candidates
        if (fullRepack) packAll() else packAppend(previousSize)
        rowsAdapter.notifyDataSetChanged()
        if (!appends) scrollToTop()
    }

    fun scrollToTop() {
        smoothScrollBy(0, 0)
        setSelection(0)
    }

    /** Repacks all rows from [start], reusing cached column spans. */
    private fun packAll() {
        rows.clear()
        if (width == 0) return
        var row = ArrayList<Cell>()
        rows.add(row)
        var column = 0
        for (i in start until candidates.size) {
            val span = spanAt(i)
            if (column + span > 5 && row.isNotEmpty()) {
                row = ArrayList()
                rows.add(row)
                column = 0
            }
            row.add(Cell(i, column, span))
            column += span
        }
        if (row.isEmpty()) rows.removeAt(rows.lastIndex)
    }

    /** Fills rows from the first candidate that is not in a full one. */
    private fun packAppend(fromIndex: Int) {
        if (width == 0) return
        var row = rows.lastOrNull() ?: ArrayList<Cell>().also { rows.add(it) }
        var column = row.lastOrNull()?.let { it.column + it.span } ?: 0
        for (i in fromIndex until candidates.size) {
            val span = spanAt(i)
            if (column + span > 5 && row.isNotEmpty()) {
                row = ArrayList()
                rows.add(row)
                column = 0
            }
            row.add(Cell(i, column, span))
            column += span
        }
    }

    private fun spanAt(index: Int): Int = spans.getOrPut(index) { columnSpan(index, width / 5f) }

    private fun columnSpan(index: Int, columnWidth: Float): Int {
        style(measure, index)
        val needed = max(52 * density, measure.measureText() + 28 * density)
        return ceil(needed / columnWidth).toInt().coerceIn(1, 5)
    }

    private fun style(label: LabelView, index: Int) {
        label.font = if (index == 0) IosFont.semibold else IosFont.regular
        label.textSize = 19 * density
        label.minimumScale = 0.6f
        label.text = candidates[index]
    }

    private val rowHeight get() = ((if (height < 200 * density) 40 else 46) * density).toInt()

    private fun row(position: Int, view: GridRow): View {
        val cells = rows[position]
        view.cells = cells
        view.layoutParams = AbsListView.LayoutParams(AbsListView.LayoutParams.MATCH_PARENT, rowHeight)
        while (view.childCount < cells.size) view.addView(cell())
        for (i in 0 until view.childCount) {
            val label = view.getChildAt(i) as LabelView
            val cell = cells.getOrNull(i)
            if (cell == null) {
                label.visibility = View.GONE
                continue
            }
            label.visibility = View.VISIBLE
            val index = cell.index
            style(label, index)
            if (label.tag !== colors) paintCell(label)
            label.resourceId = "pinyin.grid.$index"
            label.isSelected = index == 0
            label.isClickable = true
            label.setOnClickListener { onSelect?.invoke(index) }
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
        if (w != oldw) {
            spans.clear()
            packAll()
        }
        if (w != oldw || h != oldh) rowsAdapter.notifyDataSetChanged()
    }

    private class GridRow(context: Context) : ViewGroup(context) {
        var cells: List<Cell> = emptyList()

        // Cells stay on their column lines; the spare tail of a partial row stays empty.
        private fun left(col: Int, w: Int) = (col * (w / 5f)).roundToInt()

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val w = MeasureSpec.getSize(widthMeasureSpec)
            val h = MeasureSpec.getSize(heightMeasureSpec)
            for (i in 0 until childCount) {
                val cell = cells.getOrNull(i) ?: continue
                val l = left(cell.column, w)
                val r = left(cell.column + cell.span, w)
                getChildAt(i).measure(
                    MeasureSpec.makeMeasureSpec(r - l, MeasureSpec.EXACTLY),
                    MeasureSpec.makeMeasureSpec(h, MeasureSpec.EXACTLY),
                )
            }
            setMeasuredDimension(w, h)
        }

        override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
            val w = r - l
            for (i in 0 until childCount) {
                val child = getChildAt(i)
                val cell = cells.getOrNull(i)
                if (child.visibility == GONE || cell == null) continue
                child.layout(left(cell.column, w), 0, left(cell.column + cell.span, w), b - t)
            }
        }
    }
}
