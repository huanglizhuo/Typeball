package com.clothpath.typeball.host

import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.Rect
import android.os.Bundle
import android.provider.Settings
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.widget.doAfterTextChanged
import com.clothpath.typeball.R
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.data.KeyboardSettings

/** GuideViewController, with the Android steps: enable the input method, then switch to it. */
class GuideActivity : WorkbenchActivity() {
    private lateinit var open: Button
    private lateinit var field: EditText
    private lateinit var success: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val muted = getColor(R.color.muted)
        val heading = label(getString(R.string.guide_row), 34f, bold = true).apply { heading() }
        val introduction = label(getString(R.string.guide_intro), 15f, muted)
        val practice = stepRow(3, R.string.guide_step3_title, R.string.guide_step3)
        addPractice(practice.getChildAt(1) as LinearLayout)
        val instructions = column(
            stepRow(1, R.string.guide_step1_title, R.string.guide_step1), rule(),
            stepRow(2, R.string.guide_step2_title, R.string.guide_step2), rule(), practice, gap = 14,
        ).apply { setPadding(dp(16), dp(16), dp(16), dp(16)) }

        open = keyButton(getString(R.string.guide_open_settings), R.drawable.ic_arrow_up_right)
        open.tag = "guide.openSettings"
        open.setOnClickListener { openSystemSettings() }
        val sheet = deckSheet(instructions, open, ribbon = 5, radius = 18)

        val privacy = label(getString(R.string.privacy), 13f, muted)
        showPage(backBar(getString(R.string.guide_nav)), column(heading, introduction, sheet, privacy, gap = 14), ime = true)
    }

    /** 真实输入框，用系统当前的输入法；App 不判断是哪把键盘，只看打出了什么。 */
    private fun addPractice(column: LinearLayout) {
        success = label("", 15f, getColor(R.color.action), bold = true)
        success.tag = "guide.success"
        success.visibility = View.GONE
        success.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        field = EditText(this).apply {
            id = android.R.id.input // keeps the text across recreation
            tag = "guide.practice.field"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            minimumHeight = dp(48)
            inputType = InputType.TYPE_CLASS_TEXT
            imeOptions = EditorInfo.IME_ACTION_DONE
            doAfterTextChanged { showSuccess() }
        }
        column.addView(field)
        column.addView(success)
    }

    private fun showSuccess() {
        val text = field.text.toString()
        val word = when {
            "你好" in text -> "你好"
            KeyboardSettings(this).language == InputLanguage.ENGLISH && text.contains("hello", ignoreCase = true) -> "hello"
            else -> null
        }
        val appeared = word != null && success.visibility != View.VISIBLE
        success.visibility = if (word == null) View.GONE else View.VISIBLE
        if (word != null) success.text = getString(R.string.guide_success, word)
        if (appeared) success.post { success.requestRectangleOnScreen(Rect(0, 0, success.width, success.height)) }
    }

    private fun stepRow(number: Int, title: Int, description: Int): LinearLayout {
        val badge = label(number.toString(), 14f, getColor(R.color.action), bold = true).apply {
            gravity = Gravity.CENTER
            background = rounded(getColor(R.color.tile), 8)
            minHeight = dp(31)
        }
        val heading = label(getString(title), 16f, bold = true).apply { heading() }
        val copy = column(heading, label(getString(description), 14f, getColor(R.color.muted)), gap = 5)
        return LinearLayout(this).apply {
            isBaselineAligned = false
            addView(badge, LinearLayout.LayoutParams(dp(31), LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(copy, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(12) })
        }
    }

    override fun onResume() {
        super.onResume()
        refresh()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) refresh()
    }

    /** The one button does the next step. */
    private fun refresh() {
        field.hint =
            if (KeyboardSettings(this).language == InputLanguage.CHINESE) getString(R.string.guide_hint_chinese) else getString(R.string.guide_hint_english)
        val choose = KeyboardStatus.of(this) == KeyboardStatus.ENABLED
        open.setText(if (choose) R.string.guide_choose else R.string.guide_open_settings)
        open.setButtonIcon(if (choose) R.drawable.ic_arrow_right else R.drawable.ic_arrow_up_right)
    }

    private fun openSystemSettings() {
        if (KeyboardStatus.of(this) == KeyboardStatus.ENABLED) {
            getSystemService(InputMethodManager::class.java).showInputMethodPicker()
            return
        }
        try {
            startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS))
        } catch (_: ActivityNotFoundException) {
            startActivity(Intent(Settings.ACTION_SETTINGS))
        }
    }
}
