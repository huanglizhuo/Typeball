package com.clothpath.typeball.keyboard

import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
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
import com.clothpath.typeball.core.PinyinScheme
import com.clothpath.typeball.core.SettingsActions
import com.clothpath.typeball.core.TypingSettings
import com.clothpath.typeball.data.Clipboard
import com.clothpath.typeball.data.MainScheduler
import com.clothpath.typeball.host.dp
import com.clothpath.typeball.host.rounded
import kotlin.math.roundToInt

/** In [FuzzyPinyin] order. */
private val FUZZY_TITLES = listOf(
    R.string.fuzzy_retroflex,
    R.string.fuzzy_nasal,
    R.string.fuzzy_nl,
    R.string.fuzzy_fh,
    R.string.fuzzy_rl,
)

/** In [PinyinScheme] order. */
private val SCHEME_TITLES = listOf(
    R.string.scheme_full,
    R.string.scheme_xiaohe,
    R.string.scheme_zrm,
    R.string.scheme_ms,
    R.string.scheme_sogou,
)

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
    private val hasClipboardList = clipboardList

    private class QuickTile(
        val root: LinearLayout,
        val title: TextView,
        val state: TextView,
        var active: Boolean = false,
    )

    private var quickSound: QuickTile? = null
    private var quickHaptics: QuickTile? = null
    private var quickLayout: QuickTile? = null
    private var quickClipboard: QuickTile? = null
    private var quickTheme: QuickTile? = null
    private var currentTheme = KeyboardTheme.SYSTEM
    private var currentNineKey = false

    val back = ImageButton(themed)
    val scroll = ScrollView(themed)
    private val list = LinearLayout(themed)
    /** Set while this view changes a control, so the change is not reported as the user's. */
    private var displaying = false

    private val themes: RadioGroup
    private val language: RadioGroup
    /** R69：中文键盘全键盘或九宫格。 */
    private val chineseKeyboard: RadioGroup
    private val pinyinSchemeLabel: TextView
    private val pinyinScheme: RadioGroup
    private val emojiSuggestions: Switch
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
    private val loupe: Switch
    private val holdSymbols: Switch
    private val numbersOnly: Switch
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
            applyColors()
        }

    init {
        orientation = VERTICAL
        // display() fills the controls; restored widget state would look like taps.
        isSaveFromParentEnabled = false
        if (!inApp) addBar()
        list.orientation = VERTICAL
        padList()

        // Compact quick-controls card at the top of the in-keyboard panel (no scrolling needed).
        if (!inApp) addQuickControls()
        // One shared section order for the app and the keyboard, with appearance first.
        card(null).let { themes = appearanceRow(it) }
        card(R.string.section_input).let { group ->
            language = choices(group, R.string.input_language, R.string.language_chinese, R.string.language_english) {
                actions.onLanguage?.invoke(if (it == 0) InputLanguage.CHINESE else InputLanguage.ENGLISH)
            }
            autoSpace = toggle(group, R.string.auto_space) { actions.onAutoSpace?.invoke(it) }
            note(group, context.getString(R.string.auto_space_note)).setPadding(0, 0, dp(40), dp(8))
            autoCorrect = toggle(group, R.string.auto_correct) { actions.onAutoCorrect?.invoke(it) }
            holdSymbols = toggle(group, R.string.hold_symbols) { on ->
                actions.onHoldForSymbols?.invoke(on)
                enableNumberHints(on)
            }
            numbersOnly = toggle(group, R.string.number_hints) { actions.onNumberHintsOnly?.invoke(it) }
        }
        footer = note(list, "").apply { visibility = GONE; setPadding(dp(8), dp(4), dp(8), dp(4)) }
        card(R.string.section_feedback).let { group ->
            sound = toggle(group, R.string.key_sound) {
                actions.onSound?.invoke(it)
                syncQuickControls()
            }
            haptics = toggle(group, R.string.key_haptics) {
                actions.onHaptics?.invoke(it)
                syncQuickControls()
            }
            keyPreview = toggle(group, R.string.key_preview) { actions.onKeyPreview?.invoke(it) }
            loupe = toggle(group, R.string.show_loupe) { actions.onLoupe?.invoke(it) }
        }
        card(R.string.clipboard, visible = inApp || clipboardList).let { group ->
            history = toggle(group, R.string.clipboard_history) { on ->
                if (on) {
                    clipboard.enabled = true
                    historyConfirmation.cancel()
                } else {
                    // Stays on until the second tap (R32.2.1).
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
            chineseKeyboard = choices(group, R.string.chinese_keyboard, R.string.keyboard_full, R.string.keyboard_nine_key) {
                currentNineKey = it == 1
                actions.onNineKey?.invoke(currentNineKey)
                enablePinyinScheme(!currentNineKey)
                syncQuickControls()
            }
            divider(group)
            pinyinSchemeLabel = text(group, context.getString(R.string.pinyin_scheme), 16f)
            pinyinScheme = radioGroup(SCHEME_TITLES.toIntArray(), context.getString(R.string.pinyin_scheme)) {
                actions.onPinyinScheme?.invoke(PinyinScheme.entries[it])
            }.apply { orientation = RadioGroup.VERTICAL }
            group.addView(pinyinScheme)
            emojiSuggestions = toggle(group, R.string.emoji_suggestions) { actions.onEmojiSuggestions?.invoke(it) }
            learnsWords = toggle(group, R.string.learns_words) { actions.onLearnsWords?.invoke(it) }
            divider(group)
            clearButton = button(group) { confirmation.tap() }
            // TalkBack reads the armed and result titles as they change.
            clearButton.accessibilityLiveRegion = ACCESSIBILITY_LIVE_REGION_POLITE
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
                linkRow(group, R.string.gestures_title, "GestureGuideActivity")
                divider(group)
                linkRow(group, R.string.privacy_title, "PrivacyActivity")
                divider(group)
                linkRow(group, R.string.about, "AboutActivity")
            }
        }

        scroll.addView(list)
        addView(scroll, LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f))
        syncQuickControls()
        confirmation.cancel()
        applyColors()
    }

    private fun dp(value: Int) = context.dp(value)
    private fun padList() = list.setPadding(
        dp(16), 0, dp(16),
        dp(20) + (bottomClearance * context.resources.displayMetrics.density).roundToInt(),
    )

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
                visibility = if (visible) VISIBLE else GONE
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
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setPadding(0, dp(4), 0, dp(4))
    })

    private fun note(parent: ViewGroup, string: String) = text(parent, string, 13f).apply { tag = TAG_MUTED }

    private fun toggle(parent: LinearLayout, title: Int, changed: (Boolean) -> Unit): Switch {
        divider(parent)
        return add(parent, WorkbenchSwitch(themed).apply {
            setText(title)
            contentDescription = text
            textSize = 16f
            minHeight = dp(48)
            setOnCheckedChangeListener { _, on -> if (!displaying) changed(on) }
        })
    }

    /** A titled radio group; side by side unless large text would squeeze the choices. */
    private fun choices(parent: LinearLayout, title: Int, vararg options: Int, changed: (Int) -> Unit): RadioGroup {
        divider(parent)
        text(parent, context.getString(title), 16f)
        val group = radioGroup(options, context.getString(title), changed)
        parent.addView(group)
        return group
    }

    private fun addQuickControls() {
        val group = card(null)
        group.setPadding(dp(8), dp(8), dp(8), dp(8))
        val soundTile = quickTile(R.string.quick_sound, "quick.sound") {
            val next = !sound.isChecked
            set(sound, next)
            actions.onSound?.invoke(next)
            syncQuickControls()
        }
        val hapticsTile = quickTile(R.string.quick_haptics, "quick.haptics") {
            val next = !haptics.isChecked
            set(haptics, next)
            actions.onHaptics?.invoke(next)
            syncQuickControls()
        }
        val layoutTile = quickTile(R.string.chinese_keyboard, "quick.layout") {
            val next = !currentNineKey
            currentNineKey = next
            select(chineseKeyboard, if (next) 1 else 0)
            enablePinyinScheme(!next)
            actions.onNineKey?.invoke(next)
            syncQuickControls()
        }
        val themeTile = quickTile(R.string.section_appearance, "quick.theme") {
            val next = KeyboardTheme.entries[(currentTheme.ordinal + 1) % KeyboardTheme.entries.size]
            currentTheme = next
            select(themes, next.ordinal)
            actions.onTheme?.invoke(next)
            syncQuickControls()
        }
        quickSound = soundTile
        quickHaptics = hapticsTile
        quickLayout = layoutTile
        quickTheme = themeTile

        fun row(vararg tiles: QuickTile, topGap: Int = 0) = LinearLayout(themed).apply {
            orientation = HORIZONTAL
            tiles.forEachIndexed { index, tile ->
                addView(tile.root, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f).apply {
                    if (index > 0) marginStart = dp(6)
                })
            }
            group.addView(this, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
                if (topGap > 0) topMargin = dp(topGap)
            })
        }

        if (hasClipboardList) {
            val clipboardTile = quickTile(R.string.clipboard, "quick.clipboard") {
                onOpenClipboard?.invoke()
            }
            quickClipboard = clipboardTile
            row(soundTile, hapticsTile, layoutTile)
            row(clipboardTile, themeTile, topGap = 6)
        } else {
            row(soundTile, hapticsTile)
            row(layoutTile, themeTile, topGap = 6)
        }
    }

    private fun quickTile(titleRes: Int, tagValue: String, onClick: () -> Unit): QuickTile {
        val titleView = TextView(themed).apply {
            text = context.getString(titleRes)
            tag = TAG_QUICK_TEXT
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            maxLines = 1
            gravity = Gravity.CENTER
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        val stateView = TextView(themed).apply {
            tag = TAG_QUICK_TEXT
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            typeface = Typeface.DEFAULT_BOLD
            maxLines = 1
            gravity = Gravity.CENTER
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        val tileRoot = object : LinearLayout(themed) {
            override fun getAccessibilityClassName(): CharSequence = "android.widget.Button"
        }.apply {
            orientation = VERTICAL
            gravity = Gravity.CENTER
            tag = tagValue
            minimumHeight = dp(48)
            setPadding(dp(6), dp(6), dp(6), dp(6))
            isClickable = true
            isFocusable = true
            addView(titleView)
            addView(stateView, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(1)
            })
            setOnClickListener { onClick() }
        }
        return QuickTile(tileRoot, titleView, stateView)
    }

    private fun syncQuickControls() {
        if (inApp) return
        val onText = context.getString(R.string.quick_state_on)
        val offText = context.getString(R.string.quick_state_off)
        quickSound?.let { tile ->
            tile.active = sound.isChecked
            tile.state.text = if (tile.active) onText else offText
            tile.root.contentDescription = "${context.getString(R.string.key_sound)}, ${tile.state.text}"
        }
        quickHaptics?.let { tile ->
            tile.active = haptics.isChecked
            tile.state.text = if (tile.active) onText else offText
            tile.root.contentDescription = "${context.getString(R.string.key_haptics)}, ${tile.state.text}"
        }
        quickLayout?.let { tile ->
            tile.active = currentNineKey
            tile.state.text = context.getString(if (currentNineKey) R.string.keyboard_nine_key else R.string.keyboard_full)
            tile.root.contentDescription = "${context.getString(R.string.chinese_keyboard)}, ${tile.state.text}"
        }
        quickClipboard?.let { tile ->
            tile.active = false
            tile.state.text = context.getString(R.string.clipboard)
            tile.title.visibility = GONE
            tile.root.contentDescription = context.getString(R.string.clipboard)
        }
        quickTheme?.let { tile ->
            tile.active = currentTheme != KeyboardTheme.SYSTEM
            tile.state.text = context.getString(
                when (currentTheme) {
                    KeyboardTheme.SYSTEM -> R.string.quick_theme_auto
                    KeyboardTheme.LIGHT -> R.string.quick_theme_light
                    KeyboardTheme.DARK -> R.string.quick_theme_dark
                }
            )
            tile.root.contentDescription = "${context.getString(R.string.section_appearance)}, ${tile.state.text}"
        }
        styleQuickControls()
    }

    private fun styleQuickControls() {
        if (inApp) return
        val config = Configuration(context.resources.configuration).apply {
            val night = if (dark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
            uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or night
        }
        val themedContext = context.createConfigurationContext(config)
        val page = themedContext.getColor(R.color.workbench_page)
        val ink = themedContext.getColor(R.color.workbench_ink)
        val muted = themedContext.getColor(R.color.workbench_muted)
        val rule = themedContext.getColor(R.color.workbench_rule)
        val keyFace = themedContext.getColor(R.color.workbench_key_face)
        val keyInk = themedContext.getColor(R.color.workbench_key_ink)
        for (tile in listOfNotNull(quickSound, quickHaptics, quickLayout, quickClipboard, quickTheme)) {
            tile.root.background = GradientDrawable().apply {
                cornerRadius = dp(10).toFloat()
                if (tile.active) {
                    setColor(keyFace)
                } else {
                    setColor(page)
                    setStroke(maxOf(1, dp(1)), rule)
                }
            }
            tile.title.setTextColor(if (tile.active) keyInk else muted)
            tile.state.setTextColor(if (tile.active) keyInk else ink)
        }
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
        ) {
            currentTheme = KeyboardTheme.entries[it]
            actions.onTheme?.invoke(currentTheme)
            syncQuickControls()
        }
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
        val row = object : LinearLayout(themed) {
            override fun getAccessibilityClassName(): CharSequence = "android.widget.Button"
        }.apply {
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

    private fun enableNumberHints(enabled: Boolean) {
        numbersOnly.isEnabled = enabled
        numbersOnly.alpha = if (enabled) 1f else 0.5f
    }

    private fun enablePinyinScheme(enabled: Boolean) {
        pinyinSchemeLabel.alpha = if (enabled) 1f else 0.5f
        pinyinScheme.isEnabled = enabled
        pinyinScheme.alpha = if (enabled) 1f else 0.5f
        for (i in 0 until pinyinScheme.childCount) {
            pinyinScheme.getChildAt(i).isEnabled = enabled
        }
    }

    fun display(settings: TypingSettings) {
        set(history, clipboard.enabled)
        clipboard.history.items()
        select(language, if (settings.language == InputLanguage.CHINESE) 0 else 1)
        currentTheme = settings.theme
        select(themes, settings.theme.ordinal)
        set(autoSpace, settings.automaticWordSpace)
        set(autoCorrect, settings.autoCorrect)
        set(sound, settings.soundEnabled)
        set(haptics, settings.hapticsEnabled)
        set(keyPreview, settings.keyPreviewEnabled)
        set(loupe, settings.loupeEnabled)
        set(holdSymbols, settings.holdForSymbols)
        set(numbersOnly, settings.numberHintsOnly)
        enableNumberHints(settings.holdForSymbols)
        currentNineKey = settings.nineKey
        select(chineseKeyboard, if (settings.nineKey) 1 else 0)
        select(pinyinScheme, settings.pinyinScheme.ordinal)
        enablePinyinScheme(!settings.nineKey)
        set(emojiSuggestions, settings.emojiSuggestions)
        set(learnsWords, settings.learnsWords)
        FuzzyPinyin.entries.zip(fuzzy).forEach { (group, toggle) -> set(toggle, group in settings.fuzzyPinyin) }
        syncQuickControls()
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
                    (view as? WorkbenchSwitch)?.updatePalette(onTrack, paper, muted, white)
                }
                is RadioButton -> {
                    view.setTextColor(ink)
                    view.buttonTintList = checked(action, muted)
                }
                is Button -> view.setTextColor(action)
                // A plain TextView is secondary grey in the platform theme; these are row titles.
                is TextView -> if (view.tag != TAG_QUICK_TEXT) view.setTextColor(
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
                TAG_ICON_ACTION -> (view as ImageView).imageTintList = ColorStateList.valueOf(action)
            }
            if (view is ViewGroup) for (i in 0 until view.childCount) walk(view.getChildAt(i))
        }
        setBackgroundColor(page)
        back.imageTintList = ColorStateList.valueOf(action)
        walk(this)
        styleQuickControls()
    }

    /** System text and touch handling with a hand-drawn 38x22 track and a true 18 circle inset 2. */
    private inner class WorkbenchSwitch(context: Context) : Switch(context) {
        private val trackFill = Paint(Paint.ANTI_ALIAS_FLAG)
        private val trackBorder = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = context.dp(1).toFloat()
        }
        private val thumbFill = Paint(Paint.ANTI_ALIAS_FLAG)
        private val rect = RectF()
        private var trackOn = 0
        private var trackOff = 0
        private var borderColor = 0
        private var thumbColor = 0

        init {
            trackDrawable = GradientDrawable().apply { setSize(context.dp(38), context.dp(22)); setColor(Color.TRANSPARENT) }
            thumbDrawable = GradientDrawable().apply { setSize(context.dp(22), context.dp(22)); setColor(Color.TRANSPARENT) }
        }

        fun updatePalette(on: Int, off: Int, border: Int, thumb: Int) {
            trackOn = on
            trackOff = off
            borderColor = border
            thumbColor = thumb
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val cx = trackDrawable.bounds.exactCenterX()
            val cy = trackDrawable.bounds.exactCenterY()
            val halfW = context.dp(19).toFloat()
            val halfH = context.dp(11).toFloat()
            rect.set(cx - halfW, cy - halfH, cx + halfW, cy + halfH)
            trackFill.color = if (isChecked) trackOn else trackOff
            canvas.drawRoundRect(rect, halfH, halfH, trackFill)
            if (!isChecked) {
                trackBorder.color = borderColor
                canvas.drawRoundRect(rect, halfH, halfH, trackBorder)
            }
            // Switch 内部轨道宽至少为 thumb 宽的两倍（44dp），滑块行程为 22dp；按比例映射到手绘 38dp 轨道的 ±8dp。
            val range = (trackDrawable.bounds.width() - thumbDrawable.bounds.width()).toFloat()
            val progress = if (range > 0f) (thumbDrawable.bounds.exactCenterX() - cx) / range else 0f
            val thumbCx = cx + progress * 2f * context.dp(8)
            thumbFill.color = if (isChecked) thumbColor else borderColor
            canvas.drawCircle(thumbCx, cy, context.dp(9).toFloat(), thumbFill)
        }
    }

    private companion object {
        const val TAG_MUTED = "muted"
        const val TAG_ACCENT = "accent"
        const val TAG_PAGE = "page"
        const val TAG_CARD = "card"
        const val TAG_RULE = "rule"
        const val TAG_ICON_ACTION = "icon_action"
        const val TAG_QUICK_TEXT = "quick_text"
    }
}
