package com.clothpath.typeball.host

import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.provider.Settings
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toolbar
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.widget.doAfterTextChanged
import com.clothpath.typeball.R
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.data.KeyboardSettings
import kotlin.math.max
import kotlin.math.roundToInt

internal enum class StepPhase { DONE, CURRENT, UPCOMING }

internal fun guidePhases(status: KeyboardStatus, practiceSucceeded: Boolean = false): List<StepPhase> = when (status) {
    KeyboardStatus.DISABLED -> listOf(StepPhase.CURRENT, StepPhase.UPCOMING, StepPhase.UPCOMING)
    KeyboardStatus.ENABLED -> listOf(StepPhase.DONE, StepPhase.CURRENT, StepPhase.UPCOMING)
    KeyboardStatus.SELECTED -> if (practiceSucceeded) {
        listOf(StepPhase.DONE, StepPhase.DONE, StepPhase.DONE)
    } else {
        listOf(StepPhase.DONE, StepPhase.DONE, StepPhase.CURRENT)
    }
}

private class StepViews(
    val card: LinearLayout, val badge: TextView, val heading: TextView,
    val detail: TextView, val status: TextView,
)

/** GuideViewController, with the Android steps: enable the input method, then switch to it. */
class GuideActivity : WorkbenchActivity() {
    private val steps = ArrayList<StepViews>()
    private lateinit var choose: Button
    private lateinit var practice: Button
    private lateinit var field: EditText
    private lateinit var success: TextView
    private var currentStatus = KeyboardStatus.DISABLED
    private var practiceSucceeded = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val muted = getColor(R.color.workbench_muted)
        val heading = label(getString(R.string.guide_row), 34f, bold = true).apply { heading() }
        val introduction = label(getString(R.string.guide_intro), 15f, muted)

        val first = stepCard(1, R.string.guide_step1_title, R.string.guide_step1)
        val open = keyButton(getString(R.string.guide_open_settings), R.drawable.ic_arrow_up_right).apply {
            tag = "guide.openSettings"
            setOnClickListener { openSystemSettings() }
        }
        first.card.addView(open, below(12))

        val second = stepCard(2, R.string.guide_step2_title, R.string.guide_step2)
        choose = keyButton(getString(R.string.guide_choose), R.drawable.ic_arrow_right).apply {
            tag = "guide.choose"
            setOnClickListener { getSystemService(InputMethodManager::class.java).showInputMethodPicker() }
        }
        second.card.addView(choose, below(12))

        val third = stepCard(3, R.string.guide_step3_title, R.string.guide_step3)
        addPractice(third.card)

        val privacy = label(getString(R.string.privacy), 13f, muted)
        val content = column(heading, introduction, first.card, second.card, third.card, privacy, gap = 14)

        practice = keyButton(getString(R.string.guide_step3_title), R.drawable.ic_arrow_right).apply {
            tag = "guide.practice"
            setOnClickListener {
                when (currentStatus) {
                    KeyboardStatus.DISABLED -> openSystemSettings()
                    KeyboardStatus.ENABLED -> getSystemService(InputMethodManager::class.java).showInputMethodPicker()
                    KeyboardStatus.SELECTED -> {
                        field.requestFocus()
                        getSystemService(InputMethodManager::class.java).showSoftInput(field, 0)
                    }
                }
            }
        }
        val bar = Toolbar(this).also { addBackButton(it) }
        val bottom = object : LinearLayout(this) {
            override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
                val side = max(dp(24), (MeasureSpec.getSize(widthMeasureSpec) - dp(560)) / 2)
                setPadding(side, dp(8), side, dp(8))
                super.onMeasure(widthMeasureSpec, heightMeasureSpec)
            }
        }.apply {
            setBackgroundColor(getColor(R.color.workbench_page))
            addView(practice, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(bar)
            addView(ScrollView(this@GuideActivity).apply {
                addView(ColumnLayout(this@GuideActivity).apply { addView(content) })
            }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(bottom)
            isFocusableInTouchMode = true
        }
        // adjustResize 在不同 API/decorFits 下可能缩窗口也可能只发 inset：统一按屏幕可见区域算实际遮挡，避免双扣。
        var bottomBarShown = true
        fun syncImeSpace() {
            val r = android.graphics.Rect()
            root.getWindowVisibleDisplayFrame(r)
            val loc = IntArray(2)
            root.getLocationOnScreen(loc)
            val occluded = (root.height - (r.bottom - loc[1])).coerceIn(0, root.height)
            val bars = androidx.core.view.ViewCompat.getRootWindowInsets(root)
                ?.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            val barsBottom = bars?.bottom ?: 0
            val padBottom = maxOf(barsBottom, occluded)
            if (root.paddingBottom != padBottom) {
                root.setPadding(root.paddingLeft, root.paddingTop, root.paddingRight, padBottom)
            }
            val show = occluded <= dp(80)
            if (show != bottomBarShown) {
                bottomBarShown = show
                bottom.visibility = if (show) View.VISIBLE else View.GONE
            }
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { target, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            target.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }
        root.viewTreeObserver.addOnGlobalLayoutListener { syncImeSpace() }
        ViewCompat.requestApplyInsets(root)
        ViewCompat.setAccessibilityPaneTitle(root, getString(R.string.guide_row))
        setContentView(root)
        refresh()
    }

    /** 真实输入框，用系统当前的输入法；App 不判断是哪把键盘，只看打出了什么。 */
    private fun addPractice(card: LinearLayout) {
        success = label("", 15f, getColor(R.color.workbench_action), bold = true)
        success.tag = "guide.success"
        success.visibility = View.GONE
        success.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        field = EditText(this).apply {
            id = android.R.id.input
            tag = "guide.practice.field"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            setTextColor(getColor(R.color.workbench_ink))
            minimumHeight = dp(48)
            inputType = InputType.TYPE_CLASS_TEXT
            imeOptions = EditorInfo.IME_ACTION_DONE
            background = GradientDrawable().apply {
                setColor(getColor(R.color.workbench_page))
                cornerRadius = dp(10).toFloat()
                setStroke(max(1, dp(1)), getColor(R.color.workbench_rule))
            }
            setPadding(dp(12), 0, dp(12), 0)
            doAfterTextChanged { showSuccess() }
        }
        card.addView(field, below(12))
        card.addView(success)
    }

    private fun below(top: Int) = LinearLayout.LayoutParams(
        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT,
    ).apply { topMargin = dp(top) }

    private fun showSuccess(rerender: Boolean = true) {
        val text = field.text.toString()
        val word = when {
            "你好" in text -> "你好"
            KeyboardSettings(this).language == InputLanguage.ENGLISH && text.contains("hello", ignoreCase = true) -> "hello"
            else -> null
        }
        val status = KeyboardStatus.of(this)
        val selected = status == KeyboardStatus.SELECTED
        val appeared = word != null && success.visibility != View.VISIBLE
        success.visibility = if (word == null) View.GONE else View.VISIBLE
        if (word != null) {
            success.text = getString(
                if (selected) R.string.guide_success else R.string.guide_success_not_selected,
                word,
            )
            success.setTextColor(getColor(if (selected) R.color.workbench_action else R.color.workbench_accent))
        }
        if (appeared) success.post { success.requestRectangleOnScreen(Rect(0, 0, success.width, success.height)) }
        val nextSucceeded = word != null && selected
        if (nextSucceeded != practiceSucceeded) {
            practiceSucceeded = nextSucceeded
            if (rerender) render(status)
        }
    }

    private fun stepCard(number: Int, title: Int, description: Int): StepViews {
        val badge = label(number.toString(), 14f, bold = true).apply {
            gravity = Gravity.CENTER
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        val headingView = label(getString(title), 16f).apply { heading() }
        val detail = label(getString(description), 14f, getColor(R.color.workbench_muted))
        val status = label("", 13f, bold = true)
        val copy = column(headingView, detail, status, gap = 5)
        val row = LinearLayout(this).apply {
            isBaselineAligned = false
            addView(badge, LinearLayout.LayoutParams(dp(31), dp(31)))
            addView(copy, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(12) })
        }
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(18), dp(16), dp(18), dp(16))
            addView(row)
        }
        return StepViews(card, badge, headingView, detail, status).also { steps.add(it) }
    }

    override fun onResume() {
        super.onResume()
        refresh()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) refresh()
    }

    /** Refreshes the step states from the system's current keyboard status. */
    private fun refresh() {
        field.hint =
            if (KeyboardSettings(this).language == InputLanguage.CHINESE) getString(R.string.guide_hint_chinese) else getString(R.string.guide_hint_english)
        field.setHintTextColor(getColor(R.color.workbench_muted))
        showSuccess(rerender = false)
        render(KeyboardStatus.of(this))
    }

    internal fun render(status: KeyboardStatus, succeeded: Boolean = practiceSucceeded) {
        currentStatus = status
        practiceSucceeded = succeeded
        val phases = guidePhases(status, succeeded)
        val ink = getColor(R.color.workbench_ink)
        val muted = getColor(R.color.workbench_muted)
        val action = getColor(R.color.workbench_action)
        val paper = getColor(R.color.workbench_paper)
        val onAction = if (WorkbenchStyle.isDark(this)) getColor(R.color.workbench_key_ink) else -1
        val strokePx = max(1, (1.5f * resources.displayMetrics.density).roundToInt())
        steps.forEachIndexed { index, item ->
            val phase = phases[index]
            val label = getString(
                when (phase) {
                    StepPhase.DONE -> R.string.guide_done
                    StepPhase.CURRENT -> R.string.guide_current
                    StepPhase.UPCOMING -> R.string.guide_incomplete
                }
            )
            item.badge.text = if (phase == StepPhase.DONE) "✓" else (index + 1).toString()
            item.badge.background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(8).toFloat()
                if (phase == StepPhase.UPCOMING) {
                    setColor(paper)
                    setStroke(max(1, dp(1)), muted)
                    item.badge.setTextColor(muted)
                } else {
                    setColor(action)
                    item.badge.setTextColor(onAction)
                }
            }
            item.heading.setTextColor(if (phase == StepPhase.CURRENT) ink else muted)
            item.heading.setTypeface(null, if (phase == StepPhase.CURRENT) Typeface.BOLD else Typeface.NORMAL)
            item.detail.setTextColor(muted)
            item.status.text = label
            item.status.setTextColor(if (phase == StepPhase.CURRENT) action else muted)
            item.card.background = GradientDrawable().apply {
                setColor(paper)
                cornerRadius = dp(16).toFloat()
                if (phase == StepPhase.CURRENT) setStroke(strokePx, action)
            }
            ViewCompat.setStateDescription(item.card, label)
        }
        choose.visibility = if (status == KeyboardStatus.ENABLED) View.VISIBLE else View.GONE
        when (status) {
            KeyboardStatus.DISABLED -> {
                practice.setText(R.string.guide_open_settings)
                practice.setButtonIcon(R.drawable.ic_arrow_up_right)
            }
            KeyboardStatus.ENABLED -> {
                practice.setText(R.string.guide_select_typeball)
                practice.setButtonIcon(R.drawable.ic_arrow_right)
            }
            KeyboardStatus.SELECTED -> {
                practice.setText(R.string.guide_step3_title)
                practice.setButtonIcon(R.drawable.ic_arrow_right)
            }
        }
    }

    private fun openSystemSettings() {
        try {
            startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS))
        } catch (_: ActivityNotFoundException) {
            startActivity(Intent(Settings.ACTION_SETTINGS))
        }
    }
}
