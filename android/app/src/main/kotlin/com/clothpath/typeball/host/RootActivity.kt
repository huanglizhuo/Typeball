package com.clothpath.typeball.host

import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Bundle
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MenuItem
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.InputMethodManager
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toolbar
import androidx.core.view.ViewCompat
import com.clothpath.typeball.R
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.data.KeyboardSettings
import com.clothpath.typeball.keyboard.Art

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

class RootActivity : WorkbenchActivity() {
    private lateinit var stack: LinearLayout
    private lateinit var routes: LinearLayout
    private lateinit var machine: View
    private lateinit var guide: LinearLayout
    private lateinit var guideTitle: TextView
    private lateinit var guideDetail: TextView
    private lateinit var guideIcon: ImageView
    private lateinit var guideArrow: ImageView
    private lateinit var preview: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val muted = getColor(R.color.workbench_muted)
        val heading = label(getString(R.string.home_title), 36f, bold = true).apply { heading() }
        val header = LinearLayout(this).apply {
            val vertical = resources.configuration.fontScale > 1.3f
            orientation = if (vertical) LinearLayout.VERTICAL else LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(heading, LinearLayout.LayoutParams(
                if (vertical) LinearLayout.LayoutParams.MATCH_PARENT else 0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f,
            ))
            addView(label(getString(R.string.home_languages), 13f, muted, bold = true), LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply { if (vertical) topMargin = dp(4) })
        }

        preview = label("", 27f).apply { typeface = Typeface.MONOSPACE }
        val caption = label(getString(R.string.home_sample_caption), 13f, getColor(R.color.workbench_accent), bold = true)
        val art = ImageView(this).apply {
            setImageBitmap(Art.load(this@RootActivity, "home-window", false))
            adjustViewBounds = true
            scaleType = ImageView.ScaleType.FIT_CENTER
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        val sheet = column(caption, preview, art, gap = 16).apply {
            setPadding(dp(22), dp(22), dp(22), dp(22))
        }

        val start = keyButton(getString(R.string.home_start), R.drawable.ic_arrow_right)
        ViewCompat.setStateDescription(start, getString(R.string.home_start_state))
        start.tag = "home.try"
        start.setOnClickListener { open("TrialActivity") }
        machine = deckSheet(sheet, start, ribbon = 6, radius = 20)

        guide = guideRow()
        routes = column(rule(), rule())
        stack = column(header, machine, routes, gap = 18)

        val side = maxOf(dp(24), (resources.displayMetrics.widthPixels - dp(560)) / 2)
        val bar = Toolbar(this).apply {
            setContentInsetsAbsolute(side, dp(12))
            val brand = LinearLayout(context).apply {
                gravity = Gravity.CENTER_VERTICAL
                addView(AppLogoView(context), LinearLayout.LayoutParams(dp(39), dp(39)))
                addView(label("Typeball", 25f, getColor(R.color.workbench_ink), bold = true).apply {
                    heading()
                }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                    marginStart = dp(10)
                })
            }
            addView(brand, Toolbar.LayoutParams(Toolbar.LayoutParams.WRAP_CONTENT, Toolbar.LayoutParams.WRAP_CONTENT, Gravity.START or Gravity.CENTER_VERTICAL))
            menu.add(R.string.settings).apply {
                setIcon(R.drawable.ic_gearshape)
                icon?.setTint(getColor(R.color.workbench_ink))
                setShowAsAction(MenuItem.SHOW_AS_ACTION_ALWAYS)
                setOnMenuItemClickListener {
                    open("SettingsActivity")
                    true
                }
            }
        }
        showPage(bar, stack)
        refreshStatus()
    }

    private fun guideRow(): LinearLayout {
        guideDetail = label("", 13f, getColor(R.color.workbench_muted))
        guideTitle = label(getString(R.string.guide_row), 16f, bold = true)
        val copy = column(guideTitle, guideDetail, gap = 4)
        guideIcon = ImageView(this).apply {
            setImageResource(R.drawable.ic_keyboard)
            imageTintList = ColorStateList.valueOf(getColor(R.color.workbench_action))
        }
        guideArrow = ImageView(this).apply {
            setImageResource(R.drawable.ic_chevron_right)
            imageTintList = ColorStateList.valueOf(getColor(R.color.workbench_action))
        }
        val row = object : LinearLayout(this) {
            override fun getAccessibilityClassName(): CharSequence = "android.widget.Button"
        }
        row.gravity = Gravity.CENTER_VERTICAL
        row.addView(guideIcon, LinearLayout.LayoutParams(dp(32), dp(32)))
        row.addView(copy, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(12) })
        row.addView(guideArrow, LinearLayout.LayoutParams(dp(20), dp(20)).apply { marginStart = dp(8) })
        row.isFocusable = true
        row.tag = "home.guide"
        row.setOnClickListener { open("GuideActivity") }
        return row
    }

    private fun styleGuide(prominent: Boolean) {
        val ink = getColor(R.color.workbench_key_ink)
        val action = getColor(R.color.workbench_action)
        val ripple = TypedValue().also { theme.resolveAttribute(android.R.attr.selectableItemBackground, it, true) }
        if (prominent) {
            guide.background = rounded(getColor(R.color.workbench_key_face), 16)
            guide.minimumHeight = dp(72)
            guide.setPadding(dp(16), dp(12), dp(16), dp(12))
            guideIcon.imageTintList = ColorStateList.valueOf(ink)
            guideArrow.imageTintList = ColorStateList.valueOf(ink)
            guideTitle.setTextColor(ink)
            guideDetail.setTextColor(ink)
        } else {
            guide.setBackgroundResource(ripple.resourceId)
            guide.minimumHeight = 0
            guide.setPadding(0, dp(12), 0, dp(12))
            guideIcon.imageTintList = ColorStateList.valueOf(action)
            guideArrow.imageTintList = ColorStateList.valueOf(action)
            guideTitle.setTextColor(getColor(R.color.workbench_ink))
            guideDetail.setTextColor(getColor(R.color.workbench_muted))
        }
    }

    private fun open(activity: String) =
        startActivity(Intent().setClassName(this, "$packageName.host.$activity"))

    override fun onResume() {
        super.onResume()
        refreshStatus()
        preview.text =
            if (KeyboardSettings(this).language == InputLanguage.CHINESE) "你好，世界。\n打字机装在\n口袋里。"
            else "Hello, world.\nA typewriter\nin my pocket."
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) refreshStatus()
    }

    private fun refreshStatus() {
        val status = KeyboardStatus.of(this)
        val prominent = status == KeyboardStatus.DISABLED
        guideDetail.setText(
            when (status) {
                KeyboardStatus.DISABLED -> R.string.status_disabled
                KeyboardStatus.ENABLED -> R.string.status_enabled
                KeyboardStatus.SELECTED -> R.string.status_selected
            }
        )
        styleGuide(prominent)
        if (prominent) {
            routes.visibility = View.GONE
            if (guide.parent !== stack) {
                (guide.parent as? ViewGroup)?.removeView(guide)
                stack.addView(guide, stack.indexOfChild(machine), LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT,
                ).apply { topMargin = dp(18) })
            }
        } else {
            routes.visibility = View.VISIBLE
            if (guide.parent !== routes) {
                (guide.parent as? ViewGroup)?.removeView(guide)
                routes.addView(guide, 1, LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT,
                ))
            }
        }
        guide.contentDescription = "${getString(R.string.guide_row)}, ${guideDetail.text}"
    }
}

/** 启动图标位图画成 39 圆角方形，外描 1 的 rule 边。 */
private class AppLogoView(context: Context) : View(context) {
    private val bitmap: Bitmap = BitmapFactory.decodeResource(resources, R.drawable.ic_launcher_foreground)
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = context.dp(1).toFloat()
        color = context.getColor(R.color.workbench_rule)
    }
    private val rect = RectF()
    private val path = Path()

    override fun onDraw(canvas: Canvas) {
        val inset = stroke.strokeWidth / 2
        rect.set(inset, inset, width - inset, height - inset)
        val radius = context.dp(9).toFloat()
        path.reset()
        path.addRoundRect(rect, radius, radius, Path.Direction.CW)
        canvas.save()
        canvas.clipPath(path)
        canvas.drawBitmap(bitmap, null, rect, paint)
        canvas.restore()
        canvas.drawPath(path, stroke)
    }
}
