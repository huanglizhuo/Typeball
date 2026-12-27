package com.clothpath.typeball.keyboard

import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.util.TypedValue
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.CompoundButton
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
import androidx.core.view.ViewCompat
import com.clothpath.typeball.R
import com.clothpath.typeball.core.ClearConfirmation
import com.clothpath.typeball.core.FuzzyPinyin
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.core.SettingsActions
import com.clothpath.typeball.core.TypingSettings
import com.clothpath.typeball.data.Clipboard
import com.clothpath.typeball.data.MainScheduler
import com.clothpath.typeball.host.dp
import com.clothpath.typeball.host.rounded
import kotlin.math.roundToInt

private val FUZZY_TITLES = listOf(R.string.fuzzy_retroflex, R.string.fuzzy_nasal, R.string.fuzzy_nl)

/** App 与键盘内共用同一份顺序与配色；配色取面板自己的深/浅色，不随系统另变。 */
@Suppress("UseSwitchCompatOrMaterialCode")
class MachineSettingsView(
    context: Context, private val inApp: Boolean,
    clipboardList: Boolean = false,
    val actions: SettingsActions = SettingsActions(),
) : LinearLayout(context) {

    private val themed: Context =
        if (inApp) context else ContextThemeWrapper(context, android.R.style.Theme_Material_Light)

    val back = ImageButton(themed)
    val scroll = ScrollView(themed)
    private val list = LinearLayout(themed)
    private var displaying = false

    private val themes: RadioGroup
    private val language: RadioGroup
    var onOpenClipboard: (() -> Unit)? = null
    private val clipboard = Clipboard(context)
    private val history: Switch
    private val historyNote: TextView
    private val historyConfirmation = ClearConfirmation(
        MainScheduler, { done ->
            clipboard.enabled = false
            set(history, false)
            done(true)
        }, {
            historyNote.setText(
                if (it == ClearConfirmation.Prompt.CONFIRM) R.string.clipboard_off_confirm else R.string.clipboard_explain
            )
        },
    )
    private val autoSpace: Switch
    private val autoCorrect: Switch
    private val sound: Switch
    private val haptics: Switch
    private val keyPreview: Switch
    private val candidateAnimation: Switch
    private val holdSymbols: Switch
    private val learnsWords: Switch
    private val fuzzy: List<Switch>
    private val clearButton: Button
    private val confirmation = ClearConfirmation(
        MainScheduler, { done -> actions.onClearLearnedWords?.invoke(done) ?: done(false) }, {
            title(
                clearButton, context.getString(
                    when (it) {
                        ClearConfirmation.Prompt.TITLE -> R.string.clear_learned
                        ClearConfirmation.Prompt.CONFIRM -> R.string.clear_learned_confirm
                        ClearConfirmation.Prompt.CLEARED -> R.string.clear_learned_done
                        ClearConfirmation.Prompt.FAILED -> R.string.clear_learned_failed
                    }
                )
            )
        },
    )
    val footer: TextView

    var bottomClearance = 0f
        set(value) {
            if (field == value) return
            field = value
            padList()
        }

    var dark = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        set(value) {
            if (field == value) return
            field = value
            applyColors()
        }

    init {
        orientation = VERTICAL
        isSaveFromParentEnabled = false
        if (!inApp) addBar()
        list.orientation = VERTICAL
        padList()

        card(null).let { themes = appearanceRow(it) }
        card(R.string.section_input).let { group ->
            language = choices(group, R.string.input_language, R.string.language_chinese, R.string.language_english) {
                actions.onLanguage?.invoke(if (it == 0) InputLanguage.CHINESE else InputLanguage.ENGLISH)
            }
            autoSpace = toggle(group, R.string.auto_space) { actions.onAutoSpace?.invoke(it) }
            note(group, context.getString(R.string.auto_space_note)).setPadding(0, 0, dp(40), dp(8))
            autoCorrect = toggle(group, R.string.auto_correct) { actions.onAutoCorrect?.invoke(it) }
            holdSymbols = toggle(group, R.string.hold_symbols) { actions.onHoldForSymbols?.invoke(it) }
        }
        footer = note(list, "").apply { visibility = GONE; setPadding(dp(8), dp(4), dp(8), dp(4)) }
        card(R.string.section_feedback).let { group ->
            sound = toggle(group, R.string.key_sound) { actions.onSound?.invoke(it) }
            haptics = toggle(group, R.string.key_haptics) { actions.onHaptics?.invoke(it) }
            keyPreview = toggle(group, R.string.key_preview) { actions.onKeyPreview?.invoke(it) }
            candidateAnimation = toggle(group, R.string.candidate_mode) { actions.onMode?.invoke(it) }
        }
        card(R.string.clipboard, visible = inApp || clipboardList).let { group ->
            history = toggle(group, R.string.clipboard_history) { on ->
                if (on) {
                    clipboard.enabled = true
                    historyConfirmation.cancel()
                } else {
                    set(history, true)
                    historyConfirmation.tap()
                }
            }
            historyNote = note(group, context.getString(R.string.clipboard_explain)).apply { setPadding(0, 0, 0, dp(8)) }
            if (clipboardList) {
                divider(group)
                button(group) { onOpenClipboard?.invoke() }.also { title(it, context.getString(R.string.clipboard)) }
            }
        }
        card(R.string.section_chinese).let { group ->
            learnsWords = toggle(group, R.string.learns_words) { actions.onLearnsWords?.invoke(it) }
            divider(group)
            clearButton = button(group) { confirmation.tap() }
        }
        card(R.string.section_fuzzy).let { group ->
            fuzzy = FUZZY_TITLES.map { stringRes ->
                toggle(group, stringRes) {
                    actions.onFuzzyPinyin?.invoke(FuzzyPinyin.entries.filterIndexedTo(LinkedHashSet()) { i, _ -> fuzzy[i].isChecked })
                }
            }
        }
        if (inApp) {
            card(null).let { group ->
                linkRow(group, R.string.privacy_title, "PrivacyActivity")
                divider(group)
                linkRow(group, R.string.about, "AboutActivity")
            }
        }

        scroll.addView(list)
        addView(scroll, LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f))
        confirmation.cancel()
        applyColors()
    }

    private fun dp(value: Int) = context.dp(value)
    private fun padList() = list.setPadding(dp(16), 0, dp(16), dp(20) + bottomClearance.roundToInt())

    private fun addBar() {
        val bar = LinearLayout(themed).apply { tag = TAG_PAGE }
        bar.gravity = Gravity.CENTER_VERTICAL
        back.setImageResource(R.drawable.ic_chevron_backward)
        val ripple = TypedValue()
        themed.theme.resolveAttribute(android.R.attr.selectableItemBackgroundBorderless, ripple, true)
        back.setBackgroundResource(ripple.resourceId)
        back.contentDescription = context.getString(R.string.back_to_keyboard)
        bar.addView(back, LayoutParams(dp(48), dp(48)))
        val title = text(bar, context.getString(R.string.keyboard_settings), 17f)
        title.gravity = Gravity.CENTER
        title.maxLines = 2
        ViewCompat.setAccessibilityHeading(title, true)
        title.layoutParams = LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f).apply { marginEnd = dp(48) }
        addView(bar)
    }

    private fun <T : View> add(parent: ViewGroup, view: T): T {
        parent.addView(view)
        return view
    }

    private fun card(titleRes: Int?, visible: Boolean = true): LinearLayout {
        if (titleRes != null) {
            val header = text(list, context.getString(titleRes), 14f).apply {
                tag = TAG_ACCENT
                typeface = Typeface.DEFAULT_BOLD
            }
            header.setPadding(dp(4), dp(18), dp(4), dp(6))
            ViewCompat.setAccessibilityHeading(header, true)
        }
        val card = LinearLayout(themed).apply {
            orientation = VERTICAL
            tag = TAG_CARD
            setPadding(dp(12), dp(4), dp(12), dp(4))
            visibility = if (visible) VISIBLE else GONE
        }
        val params = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
            topMargin = dp(if (titleRes == null) 12 else 0)
        }
        list.addView(card, params)
        return card
    }

    private fun divider(parent: LinearLayout) {
        if (parent.childCount == 0 || parent.getChildAt(parent.childCount - 1).tag == TAG_RULE) return
        parent.addView(View(themed).apply {
            tag = TAG_RULE
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, maxOf(1, dp(1)))
        })
    }

    private fun text(parent: ViewGroup, string: String, size: Float) = add(parent, TextView(themed).apply {
        text = string
        tag = TAG_INK
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setPadding(0, dp(4), 0, dp(4))
    })

    private fun note(parent: ViewGroup, string: String) = text(parent, string, 13f).apply { tag = TAG_MUTED }

    private fun toggle(parent: LinearLayout, title: Int, changed: (Boolean) -> Unit): Switch {
        divider(parent)
        return add(parent, Switch(themed).apply {
            setText(title)
            contentDescription = text
            textSize = 16f
            minHeight = dp(48)
            setOnCheckedChangeListener { _, on -> if (!displaying) changed(on) }
        })
    }

    private fun choices(parent: LinearLayout, title: Int, vararg options: Int, changed: (Int) -> Unit): RadioGroup {
        divider(parent)
        text(parent, context.getString(title), 16f)
        val group = radioGroup(options, context.getString(title), changed)
        parent.addView(group)
        return group
    }

    private fun appearanceRow(parent: LinearLayout): RadioGroup {
        val group = radioGroup(
            KeyboardTheme.entries.map {
                when (it) {
                    KeyboardTheme.SYSTEM -> R.string.theme_system
                    KeyboardTheme.LIGHT -> R.string.theme_light
                    KeyboardTheme.DARK -> R.string.theme_dark
                }
            }.toIntArray(), context.getString(R.string.section_appearance),
        ) { actions.onTheme?.invoke(KeyboardTheme.entries[it]) }
        parent.addView(group)
        return group
    }

    private fun radioGroup(options: IntArray, label: String, changed: (Int) -> Unit) = RadioGroup(themed).apply {
        orientation = if (resources.configuration.fontScale <= 1.3f) RadioGroup.HORIZONTAL else RadioGroup.VERTICAL
        contentDescription = label
        for (option in options) {
            addView(RadioButton(themed).apply {
                id = View.generateViewId()
                setText(option)
                textSize = 16f
                maxLines = 2
                minHeight = dp(48)
                setPadding(0, 0, dp(12), 0)
            })
        }
        setOnCheckedChangeListener { _, id -> if (!displaying) changed(indexOfChild(findViewById(id))) }
    }

    private fun button(parent: LinearLayout, tap: () -> Unit): Button = add(parent, Button(themed, null, android.R.attr.borderlessButtonStyle).apply {
        isAllCaps = false
        textSize = 16f
        gravity = Gravity.START or Gravity.CENTER_VERTICAL
        minHeight = dp(48)
        setPadding(0, 0, 0, 0)
        setOnClickListener { tap() }
    })

    private fun linkRow(parent: LinearLayout, title: Int, activity: String) {
        val label = context.getString(title)
        val row = LinearLayout(themed).apply {
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = dp(52)
            contentDescription = label
            isClickable = true
            isFocusable = true
            val ripple = TypedValue().also { themed.theme.resolveAttribute(android.R.attr.selectableItemBackground, it, true) }
            setBackgroundResource(ripple.resourceId)
            text(this, label, 16f).apply {
                layoutParams = LinearLayout.LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f)
            }
            addView(ImageView(themed).apply {
                setImageResource(R.drawable.ic_chevron_right)
                tag = TAG_ICON_ACTION
            }, LayoutParams(dp(20), dp(20)))
            setOnClickListener {
                context.startActivity(Intent().setClassName(context.packageName, "${context.packageName}.host.$activity"))
            }
        }
        parent.addView(row)
    }

    private fun title(button: Button, title: String) {
        button.text = title
        button.contentDescription = title
    }

    private fun set(control: CompoundButton, on: Boolean) {
        val outer = displaying
        displaying = true
        control.isChecked = on
        displaying = outer
    }

    private fun select(group: RadioGroup, index: Int) = set(group.getChildAt(index) as RadioButton, true)

    fun display(settings: TypingSettings) {
        set(history, clipboard.enabled)
        clipboard.history.items()
        select(language, if (settings.language == InputLanguage.CHINESE) 0 else 1)
        select(themes, settings.theme.ordinal)
        set(autoSpace, settings.automaticWordSpace)
        set(autoCorrect, settings.autoCorrect)
        set(candidateAnimation, settings.animatesCompletions)
        set(sound, settings.soundEnabled)
        set(haptics, settings.hapticsEnabled)
        set(keyPreview, settings.keyPreviewEnabled)
        set(holdSymbols, settings.holdForSymbols)
        set(learnsWords, settings.learnsWords)
        FuzzyPinyin.entries.zip(fuzzy).forEach { (group, toggle) -> set(toggle, group in settings.fuzzyPinyin) }
    }

    override fun onVisibilityAggregated(isVisible: Boolean) {
        super.onVisibilityAggregated(isVisible)
        if (!isVisible) {
            confirmation.cancel()
            historyConfirmation.cancel()
        }
    }

    fun setHint(text: String?) {
        val value = text ?: ""
        if (footer.text.toString() == value) return
        footer.text = value
        footer.visibility = if (value.isEmpty()) GONE else VISIBLE
    }

    fun resetScroll() = scroll.scrollTo(0, 0)

    private fun applyColors() {
        val config = Configuration(context.resources.configuration).apply {
            val night = if (dark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
            uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or night
        }
        val themedContext = context.createConfigurationContext(config)
        val page = themedContext.getColor(R.color.workbench_page)
        val paper = themedContext.getColor(R.color.workbench_paper)
        val ink = themedContext.getColor(R.color.workbench_ink)
        val muted = themedContext.getColor(R.color.workbench_muted)
        val rule = themedContext.getColor(R.color.workbench_rule)
        val action = themedContext.getColor(R.color.workbench_action)
        val accent = themedContext.getColor(R.color.workbench_accent)
        val onTrack = themedContext.getColor(R.color.workbench_switch_track)
        val white = -0x1
        fun checked(yes: Int, no: Int) =
            ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(yes, no))

        fun walk(view: View) {
            when (view) {
                is Switch -> {
                    view.setTextColor(ink)
                    view.trackTintList = null
                    view.thumbTintList = null
                    view.trackDrawable = stateful(
                        pill(onTrack, dp(11).toFloat()), pill(paper, dp(11).toFloat()).apply { setStroke(dp(1), muted) }, dp(38), dp(22),
                    )
                    view.thumbDrawable = stateful(
                        oval(white, dp(18)), oval(muted, dp(18)), dp(18), dp(18),
                    )
                    view.switchMinWidth = dp(40)
                }
                is RadioButton -> {
                    view.setTextColor(ink)
                    view.buttonTintList = checked(action, muted)
                }
                is Button -> view.setTextColor(action)
                is TextView -> view.setTextColor(
                    when (view.tag) {
                        TAG_MUTED -> muted
                        TAG_ACCENT -> accent
                        else -> ink
                    }
                )
            }
            when (view.tag) {
                TAG_PAGE -> view.setBackgroundColor(page)
                TAG_CARD -> view.background = context.rounded(paper, 14)
                TAG_RULE -> view.setBackgroundColor(rule)
                TAG_ICON_ACTION -> view.imageTintListCompat(action)
            }
            if (view is ViewGroup) for (i in 0 until view.childCount) walk(view.getChildAt(i))
        }
        setBackgroundColor(page)
        back.imageTintList = ColorStateList.valueOf(action)
        walk(this)
    }

    private fun pill(color: Int, radius: Float) = GradientDrawable().apply {
        shape = GradientDrawable.RECTANGLE
        cornerRadius = radius
        setColor(color)
    }

    private fun oval(color: Int, diameter: Int) = GradientDrawable().apply {
        shape = GradientDrawable.OVAL
        setSize(diameter, diameter)
        setColor(color)
    }

    private fun stateful(on: GradientDrawable, off: GradientDrawable, w: Int, h: Int) =
        StateListDrawable().apply {
            on.setSize(w, h)
            off.setSize(w, h)
            addState(intArrayOf(android.R.attr.state_checked), on)
            addState(intArrayOf(), off)
        }

    private fun View.imageTintListCompat(color: Int) {
        (this as? ImageView)?.imageTintList = ColorStateList.valueOf(color)
    }

    private companion object {
        const val TAG_MUTED = "muted"
        const val TAG_ACCENT = "accent"
        const val TAG_INK = "ink"
        const val TAG_PAGE = "page"
        const val TAG_CARD = "card"
        const val TAG_RULE = "rule"
        const val TAG_ICON_ACTION = "icon_action"
    }
}
