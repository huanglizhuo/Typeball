package com.clothpath.typeball.host

import android.content.Context
import android.content.res.ColorStateList
import android.util.TypedValue
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.ImageButton
import android.widget.ListPopupWindow
import android.widget.TextView
import android.widget.Toolbar
import com.clothpath.typeball.R

/** The bar of the trial page: back, "试打" over the app name, replay, share and more. */
class TrialToolbar(context: Context) : Toolbar(context) {
    val play = Button(context, null, android.R.attr.borderlessButtonStyle)
    val share = ImageButton(context, null, android.R.attr.borderlessButtonStyle)
    val more = ImageButton(context, null, android.R.attr.borderlessButtonStyle)

    /** 横屏单行紧凑栏：只留标题，给稿纸让出高度。 */
    var compactLandscape = false
        set(value) {
            if (field == value) return
            field = value
            minimumHeight = context.dp(if (value) 44 else 56)
            subtitle = prompt ?: if (value) null else context.getString(R.string.app_name)
            requestLayout()
        }

    /** A navigation prompt such as "草稿尚未保存", shown in place of the app name. */
    var prompt: String? = null
        set(value) {
            field = value
            subtitle = value ?: if (compactLandscape) null else context.getString(R.string.app_name)
        }

    init {
        minimumHeight = context.dp(56)
        setTitleTextAppearance(context, R.style.TrialTitle)
        setSubtitleTextAppearance(context, R.style.TrialSubtitle)
        setTitle(R.string.trial)
        subtitle = context.getString(R.string.app_name)
        compactLandscape = resources.configuration.orientation ==
            android.content.res.Configuration.ORIENTATION_LANDSCAPE
        titleIsHeading()
        setNavigationIcon(R.drawable.ic_chevron_backward)
        navigationContentDescription = context.getString(R.string.back)

        more.setImageResource(R.drawable.ic_ellipsis)
        more.contentDescription = context.getString(R.string.more)
        share.setImageResource(R.drawable.ic_square_and_arrow_up)
        share.contentDescription = context.getString(R.string.share_sheet)
        share.tag = "trial.share"
        play.isAllCaps = false
        play.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
        play.minWidth = context.dp(48)
        play.minimumWidth = context.dp(48)
        play.setPadding(context.dp(6), 0, context.dp(6), 0)
        // At the end of a bar, the first child added is the outermost.
        addView(more, LayoutParams(context.dp(48), context.dp(48), Gravity.END or Gravity.CENTER_VERTICAL))
        addView(share, LayoutParams(context.dp(48), context.dp(48), Gravity.END or Gravity.CENTER_VERTICAL))
        addView(play, LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, context.dp(48), Gravity.END or Gravity.CENTER_VERTICAL))
        setReplayButton(playing = false)
        setShareEnabled(enabled = false)
        restyle()
    }

    /** Also after a change of light and dark under an open page. */
    fun restyle() {
        val title = WorkbenchStyle.Trial.title(context)
        setTitleTextColor(title)
        setSubtitleTextColor(WorkbenchStyle.Trial.model(context))
        navigationIcon?.setTint(title)
        more.imageTintList = ColorStateList.valueOf(title)
        share.imageTintList = ColorStateList.valueOf(title)
        play.setTextColor(title)
        play.compoundDrawableTintList = ColorStateList.valueOf(title)
    }

    fun setReplayButton(playing: Boolean) {
        play.setText(if (playing) R.string.stop else R.string.replay)
        play.setCompoundDrawablesRelativeWithIntrinsicBounds(if (playing) R.drawable.ic_stop_fill else R.drawable.ic_play_fill, 0, 0, 0)
        play.contentDescription = context.getString(if (playing) R.string.stop_label else R.string.replay_label)
    }

    fun setPlayEnabled(enabled: Boolean) {
        play.isEnabled = enabled
        play.alpha = if (enabled) 1f else 0.3f
    }

    fun setShareEnabled(enabled: Boolean) {
        share.isEnabled = enabled
        share.alpha = if (enabled) 1f else 0.3f
    }

    class Item(val title: String, val icon: Int, val enabled: Boolean, val destructive: Boolean = false, val action: () -> Unit)

    /**
     * The pull-down menu. [focusable] false keeps a visible system keyboard up, as a UIMenu
     * does; PopupMenu cannot be told that, so this is the list window it is built on.
     */
    fun showMenu(items: List<Item>, focusable: Boolean = true): ListPopupWindow {
        // A new wrapper reads today's light or dark; the page's own theme is from when it opened.
        val themed = ContextThemeWrapper(context, R.style.Theme_Typeball)
        val popup = ListPopupWindow(themed)
        popup.anchorView = more
        popup.width = context.dp(250)
        popup.isModal = focusable
        popup.setDropDownGravity(Gravity.END)
        popup.setAdapter(object : ArrayAdapter<Item>(themed, android.R.layout.simple_list_item_1, items) {
            override fun areAllItemsEnabled() = false
            override fun isEnabled(position: Int) = items[position].enabled

            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View =
                (super.getView(position, convertView, parent) as TextView).apply {
                    val item = items[position]
                    val color = themed.getColor(if (item.destructive) R.color.workbench_accent else R.color.workbench_ink)
                    text = item.title
                    setTextColor(color)
                    setCompoundDrawablesRelativeWithIntrinsicBounds(item.icon, 0, 0, 0)
                    compoundDrawablePadding = context.dp(12)
                    compoundDrawableTintList = ColorStateList.valueOf(color)
                    alpha = if (item.enabled) 1f else 0.38f
                }
        })
        popup.setOnItemClickListener { _, _, position, _ ->
            popup.dismiss()
            items[position].action()
        }
        popup.show()
        return popup
    }
}
