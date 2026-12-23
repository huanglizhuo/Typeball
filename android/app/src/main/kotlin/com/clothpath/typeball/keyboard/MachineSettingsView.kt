package com.clothpath.typeball.keyboard

import android.content.Context
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.ScrollView
import androidx.core.view.ViewCompat
import androidx.core.widget.TextViewCompat
import com.clothpath.typeball.R
import com.clothpath.typeball.core.ClearConfirmation
import com.clothpath.typeball.data.Clipboard
import com.clothpath.typeball.core.FuzzyPinyin
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.core.TypingSettings
import com.clothpath.typeball.data.MainScheduler
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.roundToInt

/** SF's tracking at 17 pt, as far as CJK needs it: calibrated on the iOS screenshots. */
private const val CJK_TRACKING = -0.018f

/** In [FuzzyPinyin] order. */
private val FUZZY_TITLES = listOf(R.string.fuzzy_retroflex, R.string.fuzzy_nasal, R.string.fuzzy_nl)

/** The app supplies its navigation bar. Inside an input view the toolbar stays
 * pinned while the same preferences list scrolls, including in landscape.
 * Drawn to the iOS inset-grouped table, segmented control and switch. */
class MachineSettingsView(
    context: Context, private val inApp: Boolean, private val appearance: Appearance? = null,
    /** R32.2: whether the panel offers the clipboard list (input method only). */
    clipboardList: Boolean = false,
) :
    ViewGroup(context) {

    /** ARGB colours, already resolved for light or dark. */
    data class Appearance(
        val page: Int, val paper: Int, val ink: Int, val muted: Int, val rule: Int,
        val action: Int, val accent: Int, val keyFace: Int, val keyInk: Int
    )

    var onLanguage: ((InputLanguage) -> Unit)? = null
    var onTheme: ((KeyboardTheme) -> Unit)? = null
    var onAutoSpace: ((Boolean) -> Unit)? = null
    var onAutoCorrect: ((Boolean) -> Unit)? = null
    var onMode: ((Boolean) -> Unit)? = null
    var onSound: ((Boolean) -> Unit)? = null
    var onHaptics: ((Boolean) -> Unit)? = null
    var onKeyPreview: ((Boolean) -> Unit)? = null
    var onHoldForSymbols: ((Boolean) -> Unit)? = null
    var onLearnsWords: ((Boolean) -> Unit)? = null
    var onFuzzyPinyin: ((Set<FuzzyPinyin>) -> Unit)? = null
    var onClearLearnedWords: (() -> Boolean)? = null

    private val density = resources.displayMetrics.density
    private fun dp(value: Float) = value * density
    private fun sp(value: Float) = value * resources.configuration.fontScale * density

    val back = ImageButton(context)
    private val title = LabelView(context)
    private val scroll = ScrollView(context)
    private val list = ListContent(context)

    private val language = SegmentedControl(listOf(context.getString(R.string.language_chinese), context.getString(R.string.language_english)))
    private val mode = SegmentedControl(listOf(context.getString(R.string.mode_direct), context.getString(R.string.mode_keys)))
    private val themes = SegmentedControl(KeyboardTheme.entries.map {
        context.getString(
            when (it) {
                KeyboardTheme.SYSTEM -> R.string.theme_system
                KeyboardTheme.LIGHT -> R.string.theme_light
                KeyboardTheme.DARK -> R.string.theme_dark
            }
        )
    })
    var onOpenClipboard: (() -> Unit)? = null
    /** R32.2: this view reads and writes the history setting itself. */
    private val clipboard = Clipboard(context)
    private val history = Toggle()
    private val historyNote = Row(context.getString(R.string.clipboard_explain), View(context))
    private val historyConfirmation = ClearConfirmation(
        MainScheduler, {
            clipboard.enabled = false
            history.isOn = false
            true
        }, {
            historyNote.label.text = context.getString(
                if (it == ClearConfirmation.Prompt.CONFIRM) R.string.clipboard_off_confirm else R.string.clipboard_explain
            )
            historyNote.requestLayout()
        },
    )
    private val clipboardButton = LabelView(context)
    private val autoSpace = Toggle()
    private val autoCorrect = Toggle()
    private val sound = Toggle()
    private val haptics = Toggle()
    private val keyPreview = Toggle()
    private val holdSymbols = Toggle()
    private val learnsWords = Toggle()
    private val fuzzy = FuzzyPinyin.entries.map { Toggle() }
    private val clearButton = LabelView(context)
    private val confirmation = ClearConfirmation(
        MainScheduler, { onClearLearnedWords?.invoke() == true }, {
            clearButton.text = context.getString(
                when (it) {
                    ClearConfirmation.Prompt.TITLE -> R.string.clear_learned
                    ClearConfirmation.Prompt.CONFIRM -> R.string.clear_learned_confirm
                    ClearConfirmation.Prompt.CLEARED -> R.string.clear_learned_done
                    ClearConfirmation.Prompt.FAILED -> R.string.clear_learned_failed
                }
            )
        },
    )

    private val sections: List<Section>
    private val footer = android.widget.TextView(context)

    var bottomClearance = 0f
        set(value) {
            if (field == value) return
            field = value
            list.requestLayout()
        }

    /** Night mode override from the keyboard theme; only used without an [appearance]. */
    var dark = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        set(value) {
            if (field == value) return
            field = value
            applyColors()
        }

    init {
        val input = listOf(
            Row(context.getString(R.string.input_language), language), Row(context.getString(R.string.candidate_mode), mode),
            Row(context.getString(R.string.auto_space), autoSpace), Row(context.getString(R.string.auto_correct), autoCorrect), Row(context.getString(R.string.key_sound), sound), Row(context.getString(R.string.key_haptics), haptics),
            Row(context.getString(R.string.key_preview), keyPreview), Row(context.getString(R.string.hold_symbols), holdSymbols),
            Row(context.getString(R.string.clipboard_history), history), historyNote
        ) + if (clipboardList) listOf(Row("", clipboardButton)) else emptyList()
        val looks = listOf(Row(context.getString(R.string.section_appearance), themes))
        val chinese = Section(
            context.getString(R.string.section_chinese),
            listOf(Row(context.getString(R.string.learns_words), learnsWords), Row("", clearButton)) +
                FUZZY_TITLES.zip(fuzzy) { title, toggle -> Row(context.getString(title), toggle) },
        )
        sections = if (inApp && appearance != null) {
            listOf(Section(context.getString(R.string.section_appearance), looks), Section(context.getString(R.string.section_typing), input), chinese)
        } else {
            listOf(Section(null, input + looks), chinese)
        }
        for (section in sections) {
            section.header?.let(list::addView)
            section.rows.forEach(list::addView)
        }
        footer.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13f)
        footer.includeFontPadding = false
        footer.letterSpacing = -0.008f
        // UIKit's 16 pt lines, which the CJK fallback font's own spacing would stretch.
        if (Build.VERSION.SDK_INT >= 28) footer.isFallbackLineSpacing = false
        TextViewCompat.setLineHeight(footer, sp(16f).roundToInt())
        footer.visibility = GONE
        list.addView(footer)
        scroll.addView(list)
        scroll.isVerticalScrollBarEnabled = false
        addView(scroll)

        if (!inApp) {
            title.text = context.getString(R.string.keyboard_settings)
            title.font = IosFont.semibold
            title.textSize = sp(17f)
            title.drop = dp(0.8f)
            title.tracking = CJK_TRACKING
            ViewCompat.setAccessibilityHeading(title, true)
            back.setImageResource(R.drawable.ic_chevron_backward)
            back.scaleType = ImageView.ScaleType.MATRIX
            // Ink box of the iOS chevron: 10.4×18.3 pt centred at (20.5, 21.8) in the button.
            val scale = dp(22.6f) / max(1, back.drawable.intrinsicWidth)
            back.imageMatrix = android.graphics.Matrix().apply {
                setScale(scale, scale)
                postTranslate(dp(9.9f), dp(10.5f))
            }
            back.setPadding(0, 0, 0, 0)
            back.background = null
            back.contentDescription = context.getString(R.string.back_to_keyboard)
            addView(back)
            addView(title)
        }

        historyNote.label.textSize = sp(13f)
        history.contentDescription = context.getString(R.string.clipboard_history)
        history.onToggle = { on ->
            if (on) {
                clipboard.enabled = true
                historyConfirmation.cancel()
            } else {
                // Stays on until the second tap (R32.2.1).
                history.isOn = true
                historyConfirmation.tap()
            }
        }
        clipboardButton.text = context.getString(R.string.clipboard)
        clipboardButton.textSize = sp(17f)
        clipboardButton.drop = dp(0.5f)
        clipboardButton.tracking = CJK_TRACKING
        clipboardButton.centered = false
        clipboardButton.isFocusable = true
        clipboardButton.setOnClickListener { onOpenClipboard?.invoke() }
        language.onSelect = { onLanguage?.invoke(if (it == 0) InputLanguage.CHINESE else InputLanguage.ENGLISH) }
        mode.onSelect = { onMode?.invoke(it == 1) }
        themes.onSelect = { onTheme?.invoke(KeyboardTheme.entries[it]) }
        autoSpace.onToggle = { onAutoSpace?.invoke(it) }
        autoCorrect.onToggle = { onAutoCorrect?.invoke(it) }
        sound.onToggle = { onSound?.invoke(it) }
        haptics.onToggle = { onHaptics?.invoke(it) }
        keyPreview.onToggle = { onKeyPreview?.invoke(it) }
        holdSymbols.onToggle = { onHoldForSymbols?.invoke(it) }
        language.contentDescription = context.getString(R.string.input_language)
        mode.contentDescription = context.getString(R.string.candidate_mode)
        themes.contentDescription = context.getString(R.string.section_appearance)
        autoSpace.contentDescription = context.getString(R.string.auto_space)
        autoCorrect.contentDescription = context.getString(R.string.auto_correct)
        sound.contentDescription = context.getString(R.string.key_sound)
        haptics.contentDescription = context.getString(R.string.key_haptics)
        keyPreview.contentDescription = context.getString(R.string.key_preview)
        holdSymbols.contentDescription = context.getString(R.string.hold_symbols)
        learnsWords.onToggle = { onLearnsWords?.invoke(it) }
        learnsWords.contentDescription = context.getString(R.string.learns_words)
        for ((toggle, title) in fuzzy.zip(FUZZY_TITLES)) {
            toggle.contentDescription = context.getString(title)
            toggle.onToggle = {
                onFuzzyPinyin?.invoke(FuzzyPinyin.entries.filterIndexedTo(LinkedHashSet()) { i, _ -> fuzzy[i].isOn })
            }
        }
        clearButton.textSize = sp(17f)
        clearButton.drop = dp(0.5f)
        clearButton.tracking = CJK_TRACKING
        clearButton.centered = false
        // TalkBack reads the armed and result titles as they change.
        clearButton.accessibilityLiveRegion = ACCESSIBILITY_LIVE_REGION_POLITE
        clearButton.isFocusable = true
        clearButton.setOnClickListener { confirmation.tap() }
        confirmation.cancel()
        applyColors()
    }

    fun display(settings: TypingSettings) {
        history.isOn = clipboard.enabled
        clipboard.history.items() // Expired text leaves the file.
        language.selected = if (settings.language == InputLanguage.CHINESE) 0 else 1
        mode.selected = if (settings.animatesCompletions) 1 else 0
        themes.selected = settings.theme.ordinal
        autoSpace.isOn = settings.automaticWordSpace
        autoCorrect.isOn = settings.autoCorrect
        sound.isOn = settings.soundEnabled
        haptics.isOn = settings.hapticsEnabled
        keyPreview.isOn = settings.keyPreviewEnabled
        holdSymbols.isOn = settings.holdForSymbols
        learnsWords.isOn = settings.learnsWords
        FuzzyPinyin.entries.zip(fuzzy).forEach { (group, toggle) -> toggle.isOn = group in settings.fuzzyPinyin }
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
        list.requestLayout()
    }

    fun resetScroll() = scroll.scrollTo(0, 0)

    private val ink get() = appearance?.ink ?: if (dark) -0x1 else -0x1000000
    private val muted get() = appearance?.muted ?: if (dark) rgb(0xebebf5, 0.6f) else rgb(0x3c3c43, 0.6f)
    private val tint get() = appearance?.action ?: rgb(if (dark) 0x0091ff else 0x0088ff)

    private fun applyColors() {
        setBackgroundColor(appearance?.page ?: rgb(if (dark) 0x000000 else 0xf2f2f7))
        title.color = ink
        back.imageTintList = ColorStateList.valueOf(tint)
        footer.setTextColor(muted)
        clearButton.color = tint
        clipboardButton.color = tint
        for (section in sections) {
            section.header?.color = appearance?.accent ?: muted
            for (row in section.rows) row.label.color = if (row === historyNote) muted else ink
            section.rows.forEach { it.control.invalidate() }
        }
        for (control in listOf(language, mode, themes)) control.applyColors()
        list.invalidate()
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(MeasureSpec.getSize(widthMeasureSpec), MeasureSpec.getSize(heightMeasureSpec))
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val w = (r - l).toFloat()
        val h = (b - t).toFloat()
        var top = 0f
        if (!inApp) {
            val bar = max(dp(44f), sp(22f))
            back.place(dp(4f), 0f, dp(44f), bar)
            title.place(dp(56f), 0f, w - dp(112f), bar)
            top = bar
        }
        list.forceLayout()
        scroll.forceLayout()
        scroll.place(0f, top, w, h - top)
    }

    private inner class Section(headerText: String?, val rows: List<Row>) {
        val header = headerText?.let {
            LabelView(context).apply {
                text = it
                font = IosFont.semibold
                textSize = sp(17f)
                tracking = CJK_TRACKING
                centered = false
                ViewCompat.setAccessibilityHeading(this, true)
            }
        }
    }

    /** One table cell: title leading, control trailing. */
    private inner class Row(text: String, val control: View) : ViewGroup(context) {
        val label = LabelView(context).apply {
            this.text = text
            textSize = sp(17f)
            drop = dp(0.5f)
            tracking = CJK_TRACKING
            centered = false
            wraps = true
            importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        }

        init {
            addView(label)
            addView(control)
        }

        /** The clear button has no title beside it: it is the row. */
        private val isButton = control is LabelView

        private fun controlWidth() = if (control is SegmentedControl) control.intrinsicWidth() else dp(63f)

        private fun labelWidth(rowWidth: Float) =
            max(0f, rowWidth - if (stacked(rowWidth)) dp(40f) else dp(48f) + controlWidth())

        /** R27: a long English title beside its segments would break inside a word; they go below it. */
        private fun stacked(rowWidth: Float) = control is SegmentedControl &&
            label.lines(max(0f, rowWidth - dp(48f) - controlWidth())).zipWithNext()
                .any { (first, next) -> first.last().isAsciiLetter() && next.first().isAsciiLetter() }

        private fun Char.isAsciiLetter() = code < 128 && isLetter()

        /** Height in pixels, without rounding; it grows with the lines of the title. */
        fun rowHeight(width: Float): Float {
            val inset = if (appearance != null) 13f else if (inApp) 8f else 5f
            // UITableView gives a switch cell one point more than the switch's 28.
            val controlHeight = if (control is Toggle) 29f else 32f
            val textHeight = label.lines(labelWidth(width)).size * 22 * resources.configuration.fontScale
            val both = if (stacked(width)) textHeight + controlHeight + inset else max(controlHeight, textHeight)
            val content = max(44f, both + 2 * inset)
            // UIKit adds the separator's point to each cell that has one.
            return dp(content + if (appearance != null) 0f else 1f)
        }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) =
            setMeasuredDimension(MeasureSpec.getSize(widthMeasureSpec), MeasureSpec.getSize(heightMeasureSpec))

        override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
            val w = (r - l).toFloat()
            val h = (b - t).toFloat()
            if (isButton) return control.place(dp(20f), 0f, w - dp(40f), h)
            val controlWidth = controlWidth()
            val controlHeight: Float
            val trailing: Float
            if (control is SegmentedControl) {
                controlHeight = dp(32f)
                trailing = dp(20f)
            } else {
                controlHeight = dp(28f)
                trailing = dp(18f)
            }
            if (stacked(w)) {
                val textHeight = h - controlHeight - dp(8f)
                control.place(w - trailing - controlWidth, textHeight, controlWidth, controlHeight)
                return label.place(dp(20f), 0f, labelWidth(w), textHeight)
            }
            control.place(w - trailing - controlWidth, (h - controlHeight) / 2, controlWidth, controlHeight)
            // In the app a switch cell's title centres above that extra point.
            val textHeight = if (appearance != null && control is Toggle) h - dp(1f) else h
            label.place(dp(20f), 0f, labelWidth(w), textHeight)
        }
    }

    private inner class ListContent(context: Context) : ViewGroup(context) {
        private val cards = ArrayList<RectF>()
        private val rules = ArrayList<Float>()
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

        init {
            setWillNotDraw(false)
        }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val width = MeasureSpec.getSize(widthMeasureSpec)
            val cardWidth = width - dp(32f)
            cards.clear()
            rules.clear()
            // In the app the first header is centred 20 pt down; the panel's card starts 1 pt down.
            var y = if (sections.first().header == null) dp(1f) else 0f
            sections.forEachIndexed { index, section ->
                section.header?.let {
                    val center = if (index == 0) dp(20.5f) else y + dp(38f)
                    measureExactly(it, width - dp(72f), sp(24f))
                    it.translationY = 0f
                    it.tag = center - sp(12f)
                    y = center + max(dp(20f), sp(12f) + dp(4f))
                }
                val top = y
                section.rows.forEachIndexed { i, row ->
                    val h = row.rowHeight(cardWidth)
                    measureExactly(row, cardWidth, h)
                    row.tag = y
                    y += h
                    if (i < section.rows.lastIndex) rules.add(y)
                }
                cards.add(RectF(dp(16f), top, dp(16f) + cardWidth, y))
            }
            if (footer.visibility != GONE) {
                measureFooter(width - dp(72f))
                // UIKit pushes characters down rather than leave one or two on the last line.
                val last = footer.layout.let { it.getLineEnd(it.lineCount - 1) - it.getLineStart(it.lineCount - 1) }
                if (footer.lineCount > 1 && last < 4) measureFooter(width - dp(72f) - (4 - last) * footer.textSize)
                footer.tag = y + dp(8f)
                y += dp(8f) + footer.measuredHeight
            }
            setMeasuredDimension(width, ceil(y + dp(20f + bottomClearance)).toInt())
        }

        private fun measureFooter(width: Float) = footer.measure(
            MeasureSpec.makeMeasureSpec(width.roundToInt(), MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED)
        )

        private fun measureExactly(view: View, width: Float, height: Float) = view.measure(
            MeasureSpec.makeMeasureSpec(width.roundToInt(), MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(height.roundToInt(), MeasureSpec.EXACTLY)
        )

        override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
            for (i in 0 until childCount) {
                val child = getChildAt(i)
                if (child.visibility == GONE) continue
                val x = if (child is Row) dp(16f) else dp(36f)
                val y = child.tag as? Float ?: continue
                child.layout(x.roundToInt(), y.toInt(), x.roundToInt() + child.measuredWidth, y.toInt() + child.measuredHeight)
                child.translationY = y - y.toInt()
            }
        }

        override fun onDraw(canvas: Canvas) {
            paint.color = appearance?.paper ?: rgb(if (dark) 0x1c1c1e else 0xffffff)
            val radius = dp(23f)
            for (card in cards) canvas.drawRoundRect(card, radius, radius, paint)
            paint.color = appearance?.rule ?: rgb(if (dark) 0x38383b else 0xe8e8e8)
            for (y in rules) canvas.drawRect(dp(36f), y - dp(1f), width - dp(36f), y, paint)
        }
    }

    /** UISegmentedControl: equal segments, each its widest title plus 18 pt. */
    private inner class SegmentedControl(titles: List<String>) : ViewGroup(context) {
        var onSelect: ((Int) -> Unit)? = null
        var selected = 0
            set(value) {
                field = value
                applyColors()
                invalidate()
            }
        private val pill = Paint(Paint.ANTI_ALIAS_FLAG)
        private val segments = titles.mapIndexed { i, text ->
            LabelView(context).apply {
                this.text = text
                // UISegmentedControl titles do not follow the text size.
                textSize = dp(13f)
                drop = dp(0.7f)
                isClickable = true
                setOnClickListener {
                    if (selected == i) return@setOnClickListener
                    selected = i
                    onSelect?.invoke(i)
                }
            }
        }

        init {
            setWillNotDraw(false)
            segments.forEach(::addView)
        }

        fun applyColors() {
            segments.forEachIndexed { i, segment ->
                segment.isSelected = i == selected
                segment.font = if (i == selected) IosFont.semibold else IosFont.regular
                segment.color = if (appearance != null && i == selected) appearance.keyInk else ink
            }
            invalidate()
        }

        fun intrinsicWidth() = segments.size * ceil(segments.maxOf { it.measureText() } / density + 18) * density

        override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
            val each = (r - l).toFloat() / segments.size
            segments.forEachIndexed { i, segment -> segment.place(i * each, 0f, each, (b - t).toFloat()) }
        }

        override fun onDraw(canvas: Canvas) {
            val h = height.toFloat()
            if (appearance != null) {
                pill.color = appearance.page
                canvas.drawRoundRect(0f, 0f, width.toFloat(), h, h / 2, h / 2, pill)
            }
            // tertiarySystemFill
            pill.color = if (dark && appearance == null) rgb(0x767680, 0.24f) else rgb(0x767680, 0.12f)
            if (appearance != null && isDark(appearance.page)) pill.color = rgb(0x767680, 0.24f)
            canvas.drawRoundRect(0f, 0f, width.toFloat(), h, h / 2, h / 2, pill)
            val each = width.toFloat() / segments.size
            val inset = dp(2f)
            pill.color = appearance?.keyFace ?: rgb(if (dark) 0x69696f else 0xffffff)
            if (appearance == null && !dark) pill.setShadowLayer(dp(2f), 0f, dp(1f), rgb(0, 0.08f))
            canvas.drawRoundRect(
                selected * each + inset, inset, (selected + 1) * each - inset, h - inset,
                h / 2 - inset, h / 2 - inset, pill
            )
            pill.clearShadowLayer()
        }
    }

    private fun isDark(color: Int) = android.graphics.Color.luminance(color) < 0.2f

    /** UISwitch, iOS 26 proportions: 63×28 track, 39×24 capsule knob. */
    private inner class Toggle : View(context) {
        var onToggle: ((Boolean) -> Unit)? = null
        var isOn = false
            set(value) {
                field = value
                invalidate()
            }
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val track = GradientDrawable()

        init {
            isClickable = true
            isFocusable = true
            setOnClickListener {
                isOn = !isOn
                onToggle?.invoke(isOn)
            }
        }

        override fun onDraw(canvas: Canvas) {
            val dark = appearance?.let { isDark(it.page) } ?: this@MachineSettingsView.dark
            track.cornerRadius = height / 2f
            track.setColor(
                if (isOn) appearance?.action ?: rgb(if (dark) 0x30d158 else 0x34c759)
                else rgb(0x787880, if (dark) 0.32f else 0.16f)
            )
            track.setBounds(0, 0, width, height)
            track.draw(canvas)
            paint.color = -0x1
            val left = if (isOn) width - dp(2f) - dp(39f) else dp(2f)
            canvas.drawRoundRect(left, dp(2f), left + dp(39f), height - dp(2f), dp(12f), dp(12f), paint)
        }

        override fun getAccessibilityClassName(): CharSequence = "android.widget.Switch"

        override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
            super.onInitializeAccessibilityNodeInfo(info)
            info.isCheckable = true
            @Suppress("DEPRECATION")
            info.isChecked = isOn
        }
    }
}
