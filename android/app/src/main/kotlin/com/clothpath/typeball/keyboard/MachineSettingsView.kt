package com.clothpath.typeball.keyboard

import android.content.Context
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.util.TypedValue
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.ImageButton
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
import kotlin.math.roundToInt

/** In [FuzzyPinyin] order. */
private val FUZZY_TITLES = listOf(R.string.fuzzy_retroflex, R.string.fuzzy_nasal, R.string.fuzzy_nl)

/** The app supplies its navigation bar and theme. Inside an input view the toolbar stays
 * pinned while the same preferences list scrolls, including in landscape, in the
 * keyboard's own light or dark. No dialogs or popups: an input method window has none. */
@Suppress("UseSwitchCompatOrMaterialCode")
class MachineSettingsView(
    context: Context, private val inApp: Boolean,
    /** R32.2: whether the panel offers the clipboard list (input method only). */
    clipboardList: Boolean = false,
    val actions: SettingsActions = SettingsActions(),
) : LinearLayout(context) {

    private val themed: Context =
        if (inApp) context else ContextThemeWrapper(context, android.R.style.Theme_Material_Light)

    val back = ImageButton(themed)
    val scroll = ScrollView(themed)
    private val list = LinearLayout(themed)
    /** Set while this view changes a control, so the change is not reported as the user's. */
    private var displaying = false

    private val language: RadioGroup
    private val mode: RadioGroup
    private val themes: RadioGroup
    var onOpenClipboard: (() -> Unit)? = null
    /** R32.2: this view reads and writes the history setting itself. */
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

    /** The keyboard theme's light or dark; the app's theme colours its own page. */
    var dark = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        set(value) {
            if (field == value) return
            field = value
            applyColors(this)
        }

    init {
        orientation = VERTICAL
        // display() fills the controls; restored widget state would look like taps.
        isSaveFromParentEnabled = false
        if (!inApp) addBar()
        list.orientation = VERTICAL
        padList()
        if (inApp) header(R.string.section_appearance)
        // In the app the appearance comes first; the panel puts it after the typing rows.
        val appearance = if (inApp) appearanceRow() else null
        if (inApp) header(R.string.section_typing)
        language = choices(R.string.input_language, R.string.language_chinese, R.string.language_english) {
            actions.onLanguage?.invoke(if (it == 0) InputLanguage.CHINESE else InputLanguage.ENGLISH)
        }
        mode = choices(R.string.candidate_mode, R.string.mode_direct, R.string.mode_keys) { actions.onMode?.invoke(it == 1) }
        autoSpace = toggle(R.string.auto_space) { actions.onAutoSpace?.invoke(it) }
        autoCorrect = toggle(R.string.auto_correct) { actions.onAutoCorrect?.invoke(it) }
        sound = toggle(R.string.key_sound) { actions.onSound?.invoke(it) }
        haptics = toggle(R.string.key_haptics) { actions.onHaptics?.invoke(it) }
        keyPreview = toggle(R.string.key_preview) { actions.onKeyPreview?.invoke(it) }
        holdSymbols = toggle(R.string.hold_symbols) { actions.onHoldForSymbols?.invoke(it) }
        history = toggle(R.string.clipboard_history) { on ->
            if (on) {
                clipboard.enabled = true
                historyConfirmation.cancel()
            } else {
                // Stays on until the second tap (R32.2.1).
                set(history, true)
                historyConfirmation.tap()
            }
        }
        historyNote = add(note(context.getString(R.string.clipboard_explain)))
        if (clipboardList) {
            button { onOpenClipboard?.invoke() }.also { title(it, context.getString(R.string.clipboard)) }
        }
        themes = appearance ?: appearanceRow()
        header(R.string.section_chinese)
        learnsWords = toggle(R.string.learns_words) { actions.onLearnsWords?.invoke(it) }
        clearButton = button { confirmation.tap() }
        // TalkBack reads the armed and result titles as they change.
        clearButton.accessibilityLiveRegion = ACCESSIBILITY_LIVE_REGION_POLITE
        fuzzy = FUZZY_TITLES.map { title ->
            toggle(title) {
                actions.onFuzzyPinyin?.invoke(FuzzyPinyin.entries.filterIndexedTo(LinkedHashSet()) { i, _ -> fuzzy[i].isChecked })
            }
        }
        footer = add(note("").apply { visibility = GONE })
        scroll.addView(list)
        addView(scroll, LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f))
        confirmation.cancel()
        applyColors(this)
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()

    private fun padList() = list.setPadding(dp(16), 0, dp(16), dp(20) + bottomClearance.roundToInt())

    private fun addBar() {
        val bar = LinearLayout(themed)
        bar.gravity = Gravity.CENTER_VERTICAL
        back.setImageResource(R.drawable.ic_chevron_backward)
        val ripple = TypedValue()
        themed.theme.resolveAttribute(android.R.attr.selectableItemBackgroundBorderless, ripple, true)
        back.setBackgroundResource(ripple.resourceId)
        back.contentDescription = context.getString(R.string.back_to_keyboard)
        bar.addView(back, LayoutParams(dp(48), dp(48)))
        val title = text(context.getString(R.string.keyboard_settings), 17f)
        title.gravity = Gravity.CENTER
        ViewCompat.setAccessibilityHeading(title, true)
        bar.addView(title, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f).apply { marginEnd = dp(48) })
        addView(bar)
    }

    private fun <T : View> add(view: T): T {
        list.addView(view)
        return view
    }

    private fun text(string: String, size: Float) = TextView(themed).apply {
        text = string
        // A plain TextView is secondary grey in the platform theme; these are row titles.
        if (inApp) setTextColor(context.getColor(R.color.ink))
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setPadding(0, dp(4), 0, dp(4))
    }

    private fun note(string: String) = text(string, 13f).apply {
        tag = MUTED
        if (inApp) setTextColor(context.getColor(R.color.muted))
    }

    private fun header(title: Int) {
        val header = add(text(context.getString(title), 14f))
        header.setTypeface(header.typeface, android.graphics.Typeface.BOLD)
        header.setPadding(0, dp(20), 0, dp(4))
        header.tag = MUTED
        if (inApp) header.setTextColor(context.getColor(R.color.red_ink))
        ViewCompat.setAccessibilityHeading(header, true)
    }

    private fun toggle(title: Int, changed: (Boolean) -> Unit): Switch = add(Switch(themed).apply {
        setText(title)
        contentDescription = text
        textSize = 16f
        minHeight = dp(48)
        setOnCheckedChangeListener { _, on -> if (!displaying) changed(on) }
    })

    /** A titled radio group; side by side unless large text would squeeze the choices. */
    private fun choices(title: Int, vararg options: Int, changed: (Int) -> Unit): RadioGroup {
        add(text(context.getString(title), 16f))
        val group = RadioGroup(themed)
        if (resources.configuration.fontScale <= 1.3f) group.orientation = RadioGroup.HORIZONTAL
        group.contentDescription = context.getString(title)
        for (option in options) {
            group.addView(RadioButton(themed).apply {
                id = View.generateViewId()
                setText(option)
                textSize = 16f
                minHeight = dp(48)
                setPadding(0, 0, dp(16), 0)
            })
        }
        group.setOnCheckedChangeListener { _, id -> if (!displaying) changed(group.indexOfChild(group.findViewById(id))) }
        return add(group)
    }

    private fun appearanceRow() = choices(
        R.string.section_appearance,
        *KeyboardTheme.entries.map {
            when (it) {
                KeyboardTheme.SYSTEM -> R.string.theme_system
                KeyboardTheme.LIGHT -> R.string.theme_light
                KeyboardTheme.DARK -> R.string.theme_dark
            }
        }.toIntArray(),
    ) { actions.onTheme?.invoke(KeyboardTheme.entries[it]) }

    private fun button(tap: () -> Unit): Button = add(Button(themed, null, android.R.attr.borderlessButtonStyle).apply {
        isAllCaps = false
        textSize = 16f
        gravity = Gravity.START or Gravity.CENTER_VERTICAL
        minHeight = dp(48)
        setPadding(0, 0, 0, 0)
        if (inApp) setTextColor(context.getColor(R.color.action))
        setOnClickListener { tap() }
    })

    private fun title(button: Button, title: String) {
        button.text = title
        button.contentDescription = title
    }

    private fun set(control: android.widget.CompoundButton, on: Boolean) {
        val outer = displaying
        displaying = true
        control.isChecked = on
        displaying = outer
    }

    private fun select(group: RadioGroup, index: Int) = set(group.getChildAt(index) as RadioButton, true)

    fun display(settings: TypingSettings) {
        set(history, clipboard.enabled)
        clipboard.history.items() // Expired text leaves the file.
        select(language, if (settings.language == InputLanguage.CHINESE) 0 else 1)
        select(mode, if (settings.animatesCompletions) 1 else 0)
        select(themes, settings.theme.ordinal)
        set(autoSpace, settings.automaticWordSpace)
        set(autoCorrect, settings.autoCorrect)
        set(sound, settings.soundEnabled)
        set(haptics, settings.hapticsEnabled)
        set(keyPreview, settings.keyPreviewEnabled)
        set(holdSymbols, settings.holdForSymbols)
        set(learnsWords, settings.learnsWords)
        FuzzyPinyin.entries.zip(fuzzy).forEach { (group, toggle) -> set(toggle, group in settings.fuzzyPinyin) }
    }

    /** Leaving the page, however it happens, disarms the clear button. */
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

    /** The panel's own colours, which may differ from the system's; the app uses its theme. */
    private fun applyColors(view: View) {
        if (inApp) return
        val ink = if (dark) -0x1 else -0x1000000
        val muted = if (dark) rgb(0xebebf5, 0.6f) else rgb(0x3c3c43, 0.6f)
        val tint = rgb(if (dark) 0x0091ff else 0x0088ff)
        val on = rgb(if (dark) 0x30d158 else 0x34c759)
        fun checked(yes: Int, no: Int) =
            ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(yes, no))
        if (view === this) {
            setBackgroundColor(rgb(if (dark) 0x000000 else 0xf2f2f7))
            back.imageTintList = ColorStateList.valueOf(tint)
        }
        when (view) {
            is Switch -> {
                view.setTextColor(ink)
                view.thumbTintList = checked(on, rgb(if (dark) 0xbdbdbd else 0xfafafa))
                view.trackTintList = checked(on, muted)
            }
            is RadioButton -> {
                view.setTextColor(ink)
                view.buttonTintList = checked(tint, muted)
            }
            is Button -> view.setTextColor(tint)
            is TextView -> view.setTextColor(if (view.tag == MUTED) muted else ink)
        }
        if (view is ViewGroup) for (i in 0 until view.childCount) applyColors(view.getChildAt(i))
    }

    private companion object {
        const val MUTED = "muted"
    }
}
