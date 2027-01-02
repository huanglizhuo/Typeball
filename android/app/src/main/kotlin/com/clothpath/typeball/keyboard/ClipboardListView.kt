package com.clothpath.typeball.keyboard

import android.content.Context
import android.graphics.Color
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.BaseAdapter
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.TextView
import com.clothpath.typeball.R
import com.clothpath.typeball.core.ClearConfirmation
import com.clothpath.typeball.core.ClipboardHistory
import com.clothpath.typeball.data.MainScheduler
import kotlin.math.roundToInt

/** R32.2: the clipboard list, over the key area like the candidate grid. */
internal class ClipboardListView(context: Context) : LinearLayout(context) {
    var onPaste: ((String) -> Unit)? = null
    var onClose: (() -> Unit)? = null
    var onEnableHistory: (() -> Unit)? = null
    private var history: ClipboardHistory? = null
    private var items = emptyList<ClipboardHistory.Item>()
    private var historyOn = false
    var colors = KeyboardColors.LIGHT
        set(value) {
            field = value
            paint()
        }

    private val density = resources.displayMetrics.density

    private val clearAll: TextView = button { confirmation.tap() }
    private val close = button { onClose?.invoke() }
    private val empty = text().apply {
        gravity = Gravity.CENTER
        setPadding(dp(24), dp(4), dp(24), dp(4))
    }
    private val enableHistory = button {
        onEnableHistory?.invoke()
    }.apply {
        tag = "clipboard.enableHistory"
        text = context.getString(R.string.clipboard_enable_history)
        minHeight = dp(44)
        setPadding(dp(18), dp(8), dp(18), dp(8))
    }
    private val emptyContainer = LinearLayout(context).apply {
        orientation = VERTICAL
        gravity = Gravity.CENTER
    }
    private val adapter = object : BaseAdapter() {
        override fun getCount() = items.size
        override fun getItem(position: Int) = items[position]
        override fun getItemId(position: Int) = position.toLong()
        override fun getView(position: Int, convertView: View?, parent: ViewGroup) = row(items[position])
    }
    private val list = ListView(context)
    private val confirmation: ClearConfirmation = ClearConfirmation(MainScheduler, { done ->
        history?.clear()
        reload()
        done(true)
    }, {
        clearAll.text = context.getString(if (it == ClearConfirmation.Prompt.CONFIRM) R.string.clear_all_confirm else R.string.clear_all)
    })

    init {
        orientation = VERTICAL
        isClickable = true // Nothing under the list is touched through it.
        close.text = context.getString(R.string.close)
        addView(LinearLayout(context).apply {
            addView(clearAll, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.MATCH_PARENT))
            addView(View(context), LayoutParams(0, 1, 1f))
            addView(close, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.MATCH_PARENT))
        }, LayoutParams(LayoutParams.MATCH_PARENT, dp(40)))
        emptyContainer.addView(empty, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
        emptyContainer.addView(enableHistory, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
            topMargin = dp(10)
        })
        addView(emptyContainer, LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f))
        addView(list, LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f))
        list.adapter = adapter
        confirmation.cancel()
        paint()
    }

    fun show(history: ClipboardHistory, historyOn: Boolean) {
        this.history = history
        this.historyOn = historyOn
        confirmation.cancel()
        reload()
        list.setSelection(0)
    }

    private fun reload() {
        items = history?.items().orEmpty()
        empty.text = context.getString(if (historyOn) R.string.clipboard_empty else R.string.clipboard_off)
        emptyContainer.visibility = if (items.isEmpty()) VISIBLE else GONE
        enableHistory.visibility = if (items.isEmpty() && !historyOn) VISIBLE else GONE
        list.visibility = if (items.isEmpty()) GONE else VISIBLE
        clearAll.visibility = if (items.isEmpty()) INVISIBLE else VISIBLE
        adapter.notifyDataSetChanged()
    }

    private fun paint() {
        setBackgroundColor(colors.enamel)
        for (view in listOf(clearAll, close, empty)) view.setTextColor(colors.ink)
        val palette = colors
        enableHistory.setTextColor(palette.ink)
        enableHistory.background = android.graphics.drawable.GradientDrawable().apply {
            setColor(palette.pill)
            cornerRadius = dp(10).toFloat()
            setStroke(dp(1).coerceAtLeast(1), rgb(palette.ink, 0.2f))
        }
        list.divider = android.graphics.drawable.ColorDrawable(rgb(colors.ink, 0.12f))
        list.dividerHeight = density.toInt().coerceAtLeast(1)
        adapter.notifyDataSetChanged()
    }

    private fun row(item: ClipboardHistory.Item): View = LinearLayout(context).apply {
        isBaselineAligned = false // Else the buttons' baseline pushes a two-line text down and cuts it.
        addView(text().apply {
            // The start is enough to tell items apart; a long one is not laid out whole.
            text = item.text.take(200)
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            gravity = Gravity.CENTER_VERTICAL
            minHeight = dp(48)
            setPadding(dp(16), dp(4), dp(8), dp(4))
            setOnClickListener { onPaste?.invoke(item.text) }
        }, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f))
        addView(button {
            history?.setPinned(item.text, !item.pinned)
            reload()
        }.apply { text = context.getString(if (item.pinned) R.string.unpin else R.string.pin) },
            LayoutParams(LayoutParams.WRAP_CONTENT, dp(48)))
        addView(button {
            history?.delete(item.text)
            reload()
        }.apply { text = context.getString(R.string.delete_item) }, LayoutParams(LayoutParams.WRAP_CONTENT, dp(48)))
    }

    private fun text() = TextView(context).apply {
        setTextColor(colors.ink)
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
    }

    private fun button(tap: () -> Unit) = text().apply {
        gravity = Gravity.CENTER
        minWidth = dp(48)
        setPadding(dp(10), 0, dp(10), 0)
        setTypeface(typeface, android.graphics.Typeface.BOLD)
        setBackgroundColor(Color.TRANSPARENT)
        setOnClickListener { tap() }
        isFocusable = true
    }

    private fun dp(value: Int) = (value * density).roundToInt()
}
