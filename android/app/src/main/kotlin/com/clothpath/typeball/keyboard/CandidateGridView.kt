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
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * 固定 5 列：每个候选占整数列，左边缘落在列线上，行尾空着不拉伸。
 * 点选回调的序号始终是候选在原列表里的序号。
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
    private val rows = ArrayList<List<Cell>>()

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
            rowsAdapter.notifyDataSetChanged()
        }

    private fun paintColors() {
        setBackgroundColor(colors.enamel)
        divider = ColorDrawable(rgb(colors.ink, 0.12f))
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
                post { onLoadMore?.invoke() }
            }
        })
    }

    /** 同一拼音的追加保留起点；[startIndex] 非空或拼音变化时更新起点。 */
    fun show(preedit: String, candidates: List<String>, hasMore: Boolean, startIndex: Int? = null) {
        val samePreedit = preedit == this.preedit
        val appends = startIndex == null && samePreedit && candidates.size >= this.candidates.size &&
            candidates.subList(0, this.candidates.size) == this.candidates
        this.hasMore = hasMore
        requested = false
        if (appends && candidates.size == this.candidates.size) return
        if (!samePreedit) start = startIndex ?: 0
        else if (startIndex != null) start = startIndex
        start = start.coerceIn(0, candidates.size)
        this.preedit = preedit
        this.candidates = candidates
        pack()
        rowsAdapter.notifyDataSetChanged()
        if (!appends) scrollToTop()
    }

    fun scrollToTop() {
        smoothScrollBy(0, 0)
        setSelection(0)
    }

    private fun pack() {
        rows.clear()
        if (width == 0) return
        val columnWidth = width / 5f
        var row = ArrayList<Cell>()
        var column = 0
        for (i in start until candidates.size) {
            val span = columnSpan(i, columnWidth)
            if (column + span > 5) {
                rows.add(row)
                row = ArrayList()
                column = 0
            }
            row.add(Cell(i, column, span))
            column += span
        }
        if (row.isNotEmpty()) rows.add(row)
    }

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
        pack()
        rowsAdapter.notifyDataSetChanged()
    }

    private class GridRow(context: Context) : ViewGroup(context) {
        var cells: List<Cell> = emptyList()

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
