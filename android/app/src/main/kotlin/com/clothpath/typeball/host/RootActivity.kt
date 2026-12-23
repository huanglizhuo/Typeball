package com.clothpath.typeball.host

import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Typeface
import android.os.Bundle
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MenuItem
import android.view.View
import android.view.inputmethod.InputMethodManager
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toolbar
import androidx.core.view.ViewCompat
import com.clothpath.typeball.R
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.data.KeyboardSettings

/** Whether the keyboard is enabled, and whether it is the current one. */
internal enum class KeyboardStatus {
    DISABLED, ENABLED, SELECTED;

    companion object {
        fun of(context: Context): KeyboardStatus {
            val manager = context.getSystemService(InputMethodManager::class.java)
            val mine = manager.enabledInputMethodList.firstOrNull { it.packageName == context.packageName }
                ?: return DISABLED
            val current = Settings.Secure.getString(context.contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD)
            return if (current == mine.id) SELECTED else ENABLED
        }
    }
}

/** RootViewController: the workbench home. */
class RootActivity : WorkbenchActivity() {
    private lateinit var guide: View
    private lateinit var guideDetail: TextView
    private lateinit var preview: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val muted = getColor(R.color.muted)
        val heading = label(getString(R.string.home_title), 36f, bold = true).apply { heading() }
        val header = LinearLayout(this).apply {
            addView(heading, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(label(getString(R.string.home_languages), 13f, muted, bold = true))
        }

        preview = label("", 27f).apply { typeface = Typeface.MONOSPACE }
        val caption = label(getString(R.string.home_sample_caption), 13f, getColor(R.color.red_ink), bold = true)
        val sheet = column(caption, preview, gap = 16).apply {
            setPadding(dp(22), dp(22), dp(22), dp(22))
            minimumHeight = dp(223)
        }

        val start = keyButton(getString(R.string.home_start), R.drawable.ic_arrow_right)
        ViewCompat.setStateDescription(start, getString(R.string.home_start_state))
        start.tag = "home.try"
        start.setOnClickListener { open("TrialActivity") }
        val machine = deckSheet(sheet, start, ribbon = 6, radius = 20)

        guide = guideRow()
        val routes = column(rule(), guide, rule())
        val stack = column(header, machine, routes, gap = 18)

        val bar = Toolbar(this).apply {
            title = "Typeball"
            titleIsHeading()
            setLogo(R.drawable.brand_mark)
            menu.add(R.string.settings).apply {
                setIcon(R.drawable.ic_gearshape)
                icon?.setTint(getColor(R.color.ink))
                setShowAsAction(MenuItem.SHOW_AS_ACTION_ALWAYS)
                setOnMenuItemClickListener {
                    open("SettingsActivity")
                    true
                }
            }
        }
        showPage(bar, stack)
    }

    /** The keyboard icon, then what the row opens over where the keyboard stands. */
    private fun guideRow(): View {
        guideDetail = label("", 13f, getColor(R.color.muted))
        val copy = column(label(getString(R.string.guide_row), 16f, bold = true), guideDetail, gap = 4)
        val icon = ImageView(this).apply {
            setImageResource(R.drawable.ic_keyboard)
            imageTintList = ColorStateList.valueOf(getColor(R.color.action))
        }
        val row = object : LinearLayout(this) {
            override fun getAccessibilityClassName(): CharSequence = "android.widget.Button"
        }
        row.gravity = Gravity.CENTER_VERTICAL
        row.setPadding(0, dp(12), 0, dp(12))
        row.addView(icon, LinearLayout.LayoutParams(dp(32), dp(32)))
        row.addView(copy, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(12) })
        val ripple = TypedValue().also { theme.resolveAttribute(android.R.attr.selectableItemBackground, it, true) }
        row.setBackgroundResource(ripple.resourceId)
        row.isFocusable = true
        row.tag = "home.guide"
        row.setOnClickListener { open("GuideActivity") }
        return row
    }

    private fun open(activity: String) =
        startActivity(Intent().setClassName(this, "$packageName.host.$activity"))

    override fun onResume() {
        super.onResume()
        refreshStatus()
        // 设置页可能刚改过语言。
        preview.text =
            if (KeyboardSettings(this).language == InputLanguage.CHINESE) "你好，世界。\n打字机装在\n口袋里。"
            else "Hello, world.\nA typewriter\nin my pocket."
    }

    /** The input method picker is a dialog: it takes focus without pausing. */
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) refreshStatus()
    }

    private fun refreshStatus() {
        guideDetail.setText(
            when (KeyboardStatus.of(this)) {
                KeyboardStatus.DISABLED -> R.string.status_disabled
                KeyboardStatus.ENABLED -> R.string.status_enabled
                KeyboardStatus.SELECTED -> R.string.status_selected
            }
        )
        guide.contentDescription = "${getString(R.string.guide_row)}, ${guideDetail.text}"
    }
}
