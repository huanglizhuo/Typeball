package com.clothpath.typeball.host

import android.content.Context
import android.content.res.ColorStateList
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.PopupWindow
import android.widget.TextView
import androidx.core.view.ViewCompat
import com.clothpath.typeball.R

/** The navigation bar of the trial page: back, "试打" over the model, replay and more. */
class TrialToolbar(context: Context, model: String) : FrameLayout(context) {
    val back = NavigationBar(context).glass(R.drawable.ic_chevron_backward, context.getString(R.string.back), 23f, -1.3f) {}
    private val heading = WorkbenchStyle.text(context, context.getString(R.string.trial), 18f, WorkbenchStyle.Weight.SEMIBOLD,
        WorkbenchStyle.Trial.title(context))
    private val modelLabel = WorkbenchStyle.text(context, model, 11f, WorkbenchStyle.Weight.SEMIBOLD,
        WorkbenchStyle.Trial.model(context))
    private val modelName = model
    private val playIcon = ImageView(context)
    private val playTitle = WorkbenchStyle.text(context, context.getString(R.string.replay), 15f, color = WorkbenchStyle.Trial.title(context))
    val play = LinearLayout(context)
    private val column = LinearLayout(context)
    val more = ImageView(context)

    /** A navigation prompt such as "草稿尚未保存", shown in place of the model name. */
    var prompt: String? = null
        set(value) {
            field = value
            modelLabel.string = value ?: modelName
        }

    init {
        clipChildren = false
        (back as ImageView).imageTintList = ColorStateList.valueOf(WorkbenchStyle.Trial.title(context))
        ViewCompat.setAccessibilityHeading(heading, true)
        column.orientation = LinearLayout.VERTICAL
        // The bar's height is fixed: its two lines stop growing at 120% text, as a UIKit navigation bar does.
        if (resources.configuration.fontScale > 1.2f) for ((label, size) in listOf(heading to 18f, modelLabel to 11f)) {
            label.setTextSize(TypedValue.COMPLEX_UNIT_DIP, size * 1.2f)
            label.string = label.string
        }
        for (label in listOf(heading, modelLabel)) {
            label.maxLines = 1
            label.ellipsize = TextUtils.TruncateAt.END
            column.addView(label, LinearLayout.LayoutParams(wrap, wrap).apply {
                gravity = Gravity.CENTER_HORIZONTAL
                if (label === modelLabel) topMargin = context.dp(1)
            })
        }
        playTitle.maxLines = 1
        play.gravity = Gravity.CENTER
        play.minimumHeight = context.dp(44)
        play.setPadding(context.dp(6), 0, context.dp(6), 0)
        play.addView(playIcon)
        play.addView(playTitle, LinearLayout.LayoutParams(wrap, wrap))
        play.isFocusable = true
        play.isClickable = true
        more.setImageResource(R.drawable.ic_ellipsis)
        more.imageTintList = ColorStateList.valueOf(WorkbenchStyle.Trial.title(context))
        more.scaleType = ImageView.ScaleType.FIT_CENTER
        more.setPadding(context.dp(9.5f).toInt(), context.dp(9.5f).toInt(), context.dp(9.5f).toInt(), context.dp(9.5f).toInt())
        more.contentDescription = context.getString(R.string.more)
        more.isFocusable = true
        more.isClickable = true

        addView(back, LayoutParams(context.dp(44), context.dp(44), Gravity.START or Gravity.CENTER_VERTICAL).apply {
            marginStart = context.dp(16)
        })
        addView(column, LayoutParams(wrap, wrap, Gravity.CENTER))
        addView(play, LayoutParams(wrap, context.dp(44), Gravity.END or Gravity.CENTER_VERTICAL).apply {
            marginEnd = context.dp(73)
        })
        addView(more, LayoutParams(context.dp(44), context.dp(44), Gravity.END or Gravity.CENTER_VERTICAL).apply {
            marginEnd = context.dp(17)
        })
        setReplayButton(playing = false)
    }

    /** R27: the title is centred, but moves or is cut short rather than running into Replay. */
    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        super.onLayout(changed, left, top, right, bottom)
        val space = play.left - back.right
        if (column.width > space) {
            column.measure(
                MeasureSpec.makeMeasureSpec(space, MeasureSpec.EXACTLY),
                MeasureSpec.makeMeasureSpec(column.height, MeasureSpec.EXACTLY),
            )
            column.layout(back.right, column.top, play.left, column.bottom)
        }
        column.translationX = minOf(0, play.left - column.right).toFloat()
    }

    /** After a change of light and dark under an open page. */
    fun restyle() {
        val title = WorkbenchStyle.Trial.title(context)
        heading.setTextColor(title)
        modelLabel.setTextColor(WorkbenchStyle.Trial.model(context))
        playTitle.setTextColor(title)
        for (icon in listOf(back as ImageView, more, playIcon)) icon.imageTintList = ColorStateList.valueOf(title)
        back.invalidate()
    }

    fun setReplayButton(playing: Boolean) {
        playTitle.string = context.getString(if (playing) R.string.stop else R.string.replay)
        playIcon.setImageResource(if (playing) R.drawable.ic_stop_fill else R.drawable.ic_play_fill)
        playIcon.imageTintList = ColorStateList.valueOf(WorkbenchStyle.Trial.title(context))
        val side = context.dp(15.5f).toInt()
        playIcon.layoutParams = LinearLayout.LayoutParams(side, side).apply { marginEnd = context.dp(1.3f).toInt() }
        play.contentDescription = context.getString(if (playing) R.string.stop_label else R.string.replay_label)
    }

    fun setPlayEnabled(enabled: Boolean) {
        play.isEnabled = enabled
        play.alpha = if (enabled) 1f else 0.3f
    }

    class Item(val title: String, val icon: Int, val enabled: Boolean, val destructive: Boolean = false, val action: () -> Unit)

    /**
     * The pull-down menu; the last item is its own inline section. [focusable] false keeps a
     * visible system keyboard up, as a UIMenu does.
     */
    fun showMenu(items: List<Item>, focusable: Boolean = true): PopupWindow {
        val dark = WorkbenchStyle.isDark(context)
        val card = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, context.dp(11.5f).toInt(), 0, context.dp(10.5f).toInt())
        }
        val popup = PopupWindow(card, context.dp(250), wrap, focusable)
        items.forEachIndexed { index, item ->
            if (index == items.lastIndex) {
                card.addView(View(context).apply { setBackgroundColor(if (dark) 0x24FFFFFF else 0x1F000000) },
                    LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, context.dp(1)).apply {
                        setMargins(context.dp(24), context.dp(10.5f).toInt(), context.dp(24), context.dp(10.5f).toInt())
                    })
            }
            val color = when {
                !item.enabled -> if (dark) 0x4DEBEBF5 else 0x4D3C3C43
                item.destructive -> if (dark) 0xFFFF8A8F.toInt() else 0xFFFF3B30.toInt()
                dark -> -1
                else -> 0xFF0D0B0B.toInt()
            }
            val row = LinearLayout(context).apply {
                gravity = Gravity.CENTER_VERTICAL
                setPadding(context.dp(28), 0, context.dp(16), 0)
                addView(ImageView(context).apply {
                    setImageResource(item.icon)
                    imageTintList = ColorStateList.valueOf(color)
                }, LinearLayout.LayoutParams(context.dp(24), context.dp(24)))
                addView(TextView(context).apply {
                    text = item.title
                    textSize = 17f
                    setTextColor(color)
                    includeFontPadding = false
                }, LinearLayout.LayoutParams(wrap, wrap).apply { marginStart = context.dp(12) })
                contentDescription = item.title
                isEnabled = item.enabled
                isFocusable = true
                setOnClickListener {
                    popup.dismiss()
                    item.action()
                }
            }
            card.addView(row, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, context.dp(41)))
        }
        // The popup owns the background, so its shadow follows the card's corners.
        // No backdrop blur here, so the glass is opaque: a translucent card shows its own shadow.
        val glass = if (dark) 0xFF3E4648.toInt() else 0xFFFAF7EF.toInt()
        popup.setBackgroundDrawable(WorkbenchStyle.Rounded(glass, context.dp(32f)))
        popup.isOutsideTouchable = true
        popup.elevation = context.dp(16f)
        popup.animationStyle = android.R.style.Animation_Dialog
        val at = IntArray(2)
        getLocationInWindow(at)
        // 124...374 of a 390 wide bar, from the bar's top.
        popup.showAtLocation(this, Gravity.TOP or Gravity.END, context.dp(16), at[1] + paddingTop)
        return popup
    }

    private val wrap get() = ViewGroup.LayoutParams.WRAP_CONTENT
}
