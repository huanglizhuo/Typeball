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
import android.widget.FrameLayout
import android.widget.LinearLayout
import androidx.core.view.ViewCompat
import androidx.core.widget.doAfterTextChanged
import com.clothpath.typeball.R
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.data.KeyboardSettings

/** GuideViewController, with the Android steps: enable the input method, then switch to it. */
class GuideActivity : WorkbenchActivity() {
    private lateinit var open: WorkbenchStyle.PrimaryButton
    private lateinit var field: EditText
    private lateinit var success: WorkbenchStyle.Label

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val muted = WorkbenchStyle.muted(this)
        val heading = WorkbenchStyle.title(this, getString(R.string.guide_row))
        val introduction = WorkbenchStyle.text(this, getString(R.string.guide_intro), 15f, color = muted)
        val steps = listOf(
            getString(R.string.guide_step1_title) to getString(R.string.guide_step1),
            getString(R.string.guide_step2_title) to getString(R.string.guide_step2),
            getString(R.string.guide_step3_title) to getString(R.string.guide_step3)
        )
        val instructions = mutableListOf<View>()
        steps.forEachIndexed { index, (title, description) ->
            if (index > 0) instructions.add(WorkbenchStyle.rule(this))
            instructions.add(stepRow(index + 1, title, description))
        }
        addPractice((instructions.last() as LinearLayout).getChildAt(1) as LinearLayout)

        open = WorkbenchStyle.primary(this, getString(R.string.guide_open_settings), R.drawable.ic_arrow_up_right)
        open.tag = "guide.openSettings"
        open.setOnClickListener { openSystemSettings() }
        val deck = WorkbenchStyle.column(this, listOf(open), padding = floatArrayOf(13f, 13f, 13f, 13f))
        deck.setBackgroundColor(WorkbenchStyle.deck(this))
        val sheet = WorkbenchStyle.column(
            this,
            listOf(
                WorkbenchStyle.paperCard(this, instructions, 14f),
                WorkbenchStyle.rule(this, WorkbenchStyle.ribbon, 5f), deck
            ),
            0f, corner = 18f
        )
        sheet.setBackgroundColor(WorkbenchStyle.paper(this))

        val privacy = WorkbenchStyle.text(this, getString(R.string.privacy), 13f, color = muted)
        val stack = WorkbenchStyle.column(this, listOf(heading, introduction, sheet, privacy), 13f)
        (sheet.layoutParams as LinearLayout.LayoutParams).topMargin = dp(22)

        val body = FrameLayout(this)
        WorkbenchStyle.place(stack, body)
        val bar = NavigationBar(this, getString(R.string.guide_nav))
        bar.addBack { finish() }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(bar)
            addView(body, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            WorkbenchStyle.fitSafeArea(this, ime = true)
            // Otherwise the field, the only focusable view in touch mode, takes focus on opening.
            isFocusableInTouchMode = true
        })
    }

    /** 真实输入框，用系统当前的输入法；App 不判断是哪把键盘，只看打出了什么。 */
    private fun addPractice(column: LinearLayout) {
        success = WorkbenchStyle.text(this, "", 15f, WorkbenchStyle.Weight.SEMIBOLD, WorkbenchStyle.action(this))
        success.tag = "guide.success"
        success.visibility = View.GONE
        success.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        field = EditText(this).apply {
            id = android.R.id.input // keeps the text across recreation
            tag = "guide.practice.field"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            setTextColor(WorkbenchStyle.ink(context))
            setHintTextColor(WorkbenchStyle.muted(context))
            background = WorkbenchStyle.Rounded(WorkbenchStyle.page(context), dp(8f))
            setPadding(dp(10), dp(10), dp(10), dp(10))
            minimumHeight = dp(48)
            inputType = InputType.TYPE_CLASS_TEXT
            imeOptions = EditorInfo.IME_ACTION_DONE
            doAfterTextChanged { showSuccess() }
        }
        column.addView(field, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            topMargin = dp(5)
        })
        column.addView(success, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            topMargin = dp(5)
        })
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
        if (word != null) success.string = getString(R.string.guide_success, word)
        if (appeared) success.post { success.requestRectangleOnScreen(Rect(0, 0, success.width, success.height)) }
    }

    private fun stepRow(number: Int, title: String, description: String): LinearLayout {
        val badge = WorkbenchStyle.text(this, number.toString(), 14f, WorkbenchStyle.Weight.SEMIBOLD, WorkbenchStyle.action(this))
        badge.gravity = Gravity.CENTER
        badge.background = WorkbenchStyle.Rounded(WorkbenchStyle.tile(this), dp(8f))
        badge.minimumHeight = dp(31)
        badge.minHeight = dp(31)
        val heading = WorkbenchStyle.text(this, title, 16f, WorkbenchStyle.Weight.SEMIBOLD)
        ViewCompat.setAccessibilityHeading(heading, true)
        val detail = WorkbenchStyle.text(this, description, 14f, color = WorkbenchStyle.muted(this))
        val copy = WorkbenchStyle.column(this, listOf(heading, detail), 5f)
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
        open.title = getString(if (choose) R.string.guide_choose else R.string.guide_open_settings)
        open.setIcon(if (choose) R.drawable.ic_arrow_right else R.drawable.ic_arrow_up_right)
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
