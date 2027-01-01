package com.clothpath.typeball.keyboard

import com.clothpath.typeball.R
import com.clothpath.typeball.data.Clipboard
import android.content.ComponentCallbacks
import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Outline
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Shader
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.view.accessibility.AccessibilityEvent
import com.clothpath.typeball.core.CandidateItem
import com.clothpath.typeball.core.DictionaryStatus
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyRow
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.core.LayoutRect
import com.clothpath.typeball.core.LayoutSize
import com.clothpath.typeball.core.SelectricLayout
import com.clothpath.typeball.core.SelectricSideKey
import com.clothpath.typeball.core.SettingsActions
import com.clothpath.typeball.core.ShiftState
import com.clothpath.typeball.core.TypingContainer
import com.clothpath.typeball.core.TypingSettings
import com.clothpath.typeball.data.isDark
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class TypistKeyboardContainerView(context: Context) :
    ViewGroup(context), TypingContainer {

    override val keyboardView = MechanicalKeyboardView(context)

    override var onKey: ((String) -> Unit)? = null
        set(value) {
            field = value
            keyboardView.onKey = value
        }
    override var onStrike: ((String, Boolean) -> Unit)? = null
        set(value) {
            field = value
            keyboardView.onStrike = value
        }
    override var onDeleteRepeat: (() -> Unit)? = null
        set(value) {
            field = value
            keyboardView.onDeleteRepeat = value
        }
    override var onCandidateSelected: ((Int) -> Unit)? = null
    override var onPinyinCandidate: ((Int) -> Unit)? = null
    override val actions = SettingsActions()
    override var onSettingsTap: (() -> Unit)? = null
    override var onRetryDictionary: (() -> Unit)? = null
    override var onMorePinyin: (() -> Unit)? = null
    override var onToggleCandidateGrid: (() -> Unit)? = null
    /** R69：点了左列的一个读法，锁定它。 */
    override var onReading: ((Int) -> Unit)? = null
    override var isSettingsPanelVisible = false
        private set

    private val density = resources.displayMetrics.density
    private val candidateBar = CandidateBarView(context)
    private val chassis = SelectricChassis(context)
    private val grid = CandidateGridView(context)
    private val preview = KeyPreviewView(context)
    private val clips = ClipboardListView(context)
    /** R69: the nine-key's left column, over the keys. */
    private val readingsStrip = ReadingStripView(context)
    private var isClipboardVisible = false
    /** R32: set by the input method only; the trial page has no clipboard. */
    var clipboard: Clipboard? = null
    var onPasteText: ((String) -> Unit)? = null
    private var isGridVisible = false
    private var pinyin = Triple("", emptyList<String>(), false)
    internal var onPinyinChanged: ((Boolean) -> Unit)? = null
    private var metrics: SelectricLayout? = null

    /** Points (dp) reserved under the keys for the gesture or navigation bar. */
    var bottomClearance = 0f
        set(value) {
            if (field == value) return
            field = value
            requestLayout()
        }
    var showsGlobe = true
        set(value) {
            field = value
            updateSideKey()
        }
    var showsLanguageKey = true
        set(value) {
            field = value
            updateSideKey()
        }
    private var sideKey = SelectricSideKey.GLOBE

    var systemDock = false
        set(value) {
            if (field == value) return
            field = value
            requestLayout()
            invalidate()
        }

    var panel: MachineSettingsView? = null
        private set
    private var preferences: TypingSettings? = null

    /** R25: what the whole keyboard is drawn in; the navigation bar icons follow it. */
    internal var colors = KeyboardColors.LIGHT
        private set
    internal val backingColor: Int get() = colors.enamel
    var onDarkChanged: (() -> Unit)? = null

    // The application's configuration is the system's: a host activity overrides its own
    // with the theme, and would answer 跟随系统 with the theme it was started with.
    private val systemChanges = object : ComponentCallbacks {
        override fun onConfigurationChanged(newConfig: Configuration) = updateColors(newConfig.uiMode)

        @Deprecated("Deprecated in Java")
        override fun onLowMemory() = Unit
    }

    var replaying = false
        set(value) {
            field = value
            candidateBar.visibility = if (value || isSettingsPanelVisible) INVISIBLE else VISIBLE
            keyboardView.isUserInteractionEnabled = !value
            readingsStrip.acceptsTouches = !value
            if (value && isGridVisible) onToggleCandidateGrid?.invoke()
            importantForAccessibility =
                if (value) IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS else IMPORTANT_FOR_ACCESSIBILITY_AUTO
        }

    private val maskPaint = Paint().apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN) }
    private var cornerRadius = 0f

    init {
        setWillNotDraw(false)
        setBackgroundColor(colors.enamel)
        addView(keyboardView)
        // R69: above the keys, over their left column; it takes its own touches.
        readingsStrip.onReading = { onReading?.invoke(it) }
        readingsStrip.onPunctuation = { keyboardView.tapKey(it) }
        readingsStrip.visibility = GONE
        addView(readingsStrip)
        // Above the ball, keys and bay; below the grid, the bar and the settings panel.
        addView(preview)
        keyboardView.onPreviewsChanged = ::showPreviews
        addView(grid)
        grid.visibility = GONE
        grid.onSelect = { onPinyinCandidate?.invoke(it) }
        grid.onLoadMore = { onMorePinyin?.invoke() }
        addView(clips)
        clips.visibility = GONE
        clips.onClose = { showClipboard(false) }
        clips.onPaste = {
            showClipboard(false)
            onPasteText?.invoke(it)
        }
        addView(candidateBar)
        candidateBar.onExpand = { onToggleCandidateGrid?.invoke() }
        candidateBar.onTouch = { keyboardView.endErase() }
        candidateBar.onLoadMore = { onMorePinyin?.invoke() }
        candidateBar.onRetry = { onRetryDictionary?.invoke() }
        candidateBar.settings.setOnClickListener {
            if (isClipboardVisible) showClipboard(false) else onSettingsTap?.invoke()
        }
        candidateBar.onWord = { onCandidateSelected?.invoke(it) }
        candidateBar.onPinyinCandidate = { onPinyinCandidate?.invoke(it) }
        outlineProvider = object : ViewOutlineProvider() {
            override fun getOutline(view: View, outline: Outline) {
                // The dock rounds all four corners; otherwise the bottom ones fall outside.
                val extra = if (systemDock) 0 else cornerRadius.toInt() + 1
                outline.setRoundRect(0, 0, view.width, view.height + extra, cornerRadius)
            }
        }
        clipToOutline = true
    }

    /** Where each finger's plate went when it came down; it does not move after that. */
    private val plateFrames = HashMap<Any, LayoutRect>()

    private fun showPreviews() {
        val m = metrics ?: return
        val previews = keyboardView.previews
        // R69.11: beside the bay (landscape) the pinyin strip ends lower than the bed begins; a nine-key's
        // plate stays below it. The 26-key keeps its rule.
        val barBottom = if (keyboardView.nineKey) max(m.bed.minY, m.bar.maxY) else m.bed.minY
        plateFrames.keys.retainAll(previews.map { it.finger }.toSet())
        preview.plates = previews.map {
            val frame = plateFrames.getOrPut(it.finger) {
                fun LayoutRect.inContainer() = LayoutRect(minX + m.bed.minX, minY + m.bed.minY, width, height)
                SelectricLayout.keyPreviewFrame(it.face.inContainer(), m.casting.width, barBottom, keyboardView.paneAtRest?.inContainer())
            }
            KeyPreviewView.Plate(frame, it.text, it.group)
        }
    }

    private fun updateSideKey() {
        val next = SelectricSideKey(showsGlobe, showsLanguageKey)
        if (sideKey == next) return
        sideKey = next
        keyboardView.setSideKey(next)
        requestLayout()
        invalidate()
    }

    override fun setLanguage(language: InputLanguage) = keyboardView.setLanguage(language)
    /** R69: the left column; empty readings show the punctuation. */
    override fun setReadings(readings: List<String>) = readingsStrip.setReadings(readings)
    override fun setPinyin(preedit: String, candidates: List<String>, hasMore: Boolean) {
        val changedPreedit = preedit != pinyin.first
        pinyin = Triple(preedit, candidates, hasMore)
        candidateBar.setPinyin(preedit, candidates, hasMore)
        onPinyinChanged?.invoke(preedit.isNotEmpty())
        if (isGridVisible) grid.show(preedit, candidates, hasMore, if (changedPreedit) candidateBar.gridStart() else null)
    }

    override fun setDictionaryStatus(status: DictionaryStatus?) = candidateBar.setStatus(status)

    override fun setCandidateGrid(visible: Boolean) {
        if (visible == isGridVisible) return
        isGridVisible = visible
        candidateBar.expanded = visible
        if (visible) {
            // Fingers already down type nothing once their keys are covered.
            keyboardView.cancelTouches()
            keyboardView.cancelPlayback()
            val start = candidateBar.gridStart()
            grid.show(pinyin.first, pinyin.second, pinyin.third, start)
            grid.scrollToTop()
        }
        grid.visibility = if (visible) VISIBLE else GONE
        updateKeyboardVisibility()
    }

    private fun updateKeyboardVisibility() {
        val covered = isGridVisible || isClipboardVisible || isSettingsPanelVisible
        keyboardView.visibility = if (covered) INVISIBLE else VISIBLE
        // R69: the strip belongs to the nine-key layout and is covered with the keys.
        readingsStrip.visibility = if (covered || !keyboardView.nineKey) GONE else VISIBLE
    }

    /** R32.2: the list, where the candidate grid opens. */
    fun showClipboard(visible: Boolean) {
        val store = clipboard ?: return
        if (visible == isClipboardVisible) return
        if (visible) {
            if (isGridVisible) onToggleCandidateGrid?.invoke()
            keyboardView.cancelTouches()
            keyboardView.cancelPlayback()
            clips.show(store.history, store.enabled)
        }
        isClipboardVisible = visible
        clips.visibility = if (visible) VISIBLE else GONE
        updateKeyboardVisibility()
    }

    /**
     * The strip is shorter than a finger, so the bar reaches down over the typeball: 40 dp,
     * or 32 in a short portrait strip. The open grid's rows start below that; its paper covers the gap.
     */
    private fun placeCandidateBar(next: SelectricLayout, kb: SelectricLayout.Keybed, w: Float, h: Float) {
        val bar = next.bar
        val touch = max(bar.height, if (bar.height >= 30) 40f else 32f)
        candidateBar.landscapeCompact = next.landscapeCompact
        candidateBar.stripHeight =
            ((if (next.landscapeCompact) kb.candidateSlot.height else bar.height) * density).roundToInt()
        if (next.landscapeCompact) {
            // 触摸区从凹槽顶一直到首行键帽上沿，不压机芯。
            val slot = kb.candidateSlot
            candidateBar.place(
                (next.bed.minX + slot.minX) * density, next.bed.minY * density, slot.width * density, bar.height * density,
            )
            val bottomPad = ((if (systemDock) bottomClearance + 12f else bottomClearance) * density).roundToInt()
            // The bar ends below `bar.maxY`, where the grid and clips start.
            val covered = candidateBar.bottom - floor(next.bar.maxY * density).toInt()
            grid.setPadding(0, covered, 0, bottomPad)
            clips.setPadding(0, covered, 0, bottomPad)
        } else {
            candidateBar.place(bar.minX * density, bar.minY * density, bar.width * density, touch * density)
            // From the bar's pixel edge: rounded on its own, the first row can sit 1 px under the bar.
            val covered = candidateBar.bottom - floor(next.bed.minY * density).toInt()
            val extra = if (systemDock) ((48f - bottomClearance).coerceAtLeast(0f) * density).roundToInt() else 0
            grid.setPadding(0, covered, 0, extra)
            clips.setPadding(0, covered, 0, extra)
        }
    }

    /** R69: the strip over the keybed's left column, in the same pixel frame as the keys.
     *  R69.11: it reaches to the middle of the gap beside the cap (a hit there goes to the nearer side) and
     *  half a row gap above and below, so that in landscape every item is exactly one key row. */
    private fun placeReadingsStrip(next: SelectricLayout, kb: SelectricLayout.Keybed) {
        readingsStrip.unit = legendUnit(next.bed.width, next.landscapeCompact)
        val pitch = kb.rows[0].height
        val rowGap = pitch - kb.keys[0].height
        val middle = (kb.strip.maxX + kb.keys[0].minX) / 2
        val height = 3 * pitch
        // A quarter of the strip in portrait, but never under 33 dp; one key row in landscape.
        val visible = if (next.landscapeCompact) 3 else min(4, floor(height / 33f).toInt()).coerceAtLeast(1)
        readingsStrip.setItemHeight((height * density / visible).roundToInt())
        readingsStrip.setPadding(0, 0, ((middle - kb.strip.maxX) * density).roundToInt(), 0)
        readingsStrip.place(
            (next.bed.minX + kb.strip.minX) * density,
            (next.bed.minY * density).roundToInt() + (kb.strip.minY - rowGap / 2) * density,
            (middle - kb.strip.minX) * density, height * density,
        )
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val w = (r - l).toFloat()
        val h = (b - t).toFloat()
        val raw = SelectricLayout(LayoutSize(w / density, h / density), bottomClearance)
        val next = raw.displayed()
        metrics = next
        if (changed) plateFrames.clear()
        val showsSide = SelectricSideKey(showsGlobe, showsLanguageKey) != SelectricSideKey.HIDDEN
        keyboardView.compactLandscape = next.landscapeCompact
        val kb = SelectricLayout.Keybed.forDisplay(
            next.bed.size, showsSide, keyboardView.secondRowTen, compactLandscape = next.landscapeCompact,
            nineKey = keyboardView.nineKey,
        )
        chassis.setGeometry(next, kb)
        cornerRadius = min(13f, next.bar.height * 0.4f) * density
        invalidateOutline()
        placeCandidateBar(next, kb, w, h)
        preview.place(0f, 0f, w, h)
        // The typeball's TextureView also inherits this translation.
        keyboardView.place(
            next.bed.minX * density, (next.bed.minY * density).roundToInt().toFloat(),
            next.bed.width * density, next.bed.height * density,
        )
        placeReadingsStrip(next, kb)
        // R49 横屏网格从并排那一行的下沿铺起，机芯照样露着。
        val top = if (next.landscapeCompact) floor(next.bar.maxY * density) else next.bed.minY * density
        val tall = if (next.landscapeCompact) h - top else next.bed.height * density
        grid.place(next.bed.minX * density, top, next.bed.width * density, tall)
        clips.place(next.bed.minX * density, top, next.bed.width * density, tall)
        panel?.let {
            it.place(0f, 0f, w, h)
            it.bottomClearance = bottomClearance
        }
        invalidate()
    }

    override fun draw(canvas: Canvas) {
        if (!systemDock) return super.draw(canvas)
        // Blend just the unoccupied lip into the host's actual material. Mask the
        // enamel backing too so no host shows square corners behind the casting.
        val layer = canvas.saveLayer(0f, 0f, width.toFloat(), height.toFloat(), null)
        super.draw(canvas)
        maskPaint.shader = LinearGradient(
            0f, 0f, 0f, height.toFloat(),
            intArrayOf(rgb(0, 0.48f), rgb(0), rgb(0), rgb(0, 0.22f)),
            floatArrayOf(0f, 0.008f, 0.984f, 1f), Shader.TileMode.CLAMP
        )
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), maskPaint)
        canvas.restoreToCount(layer)
    }

    override fun onDraw(canvas: Canvas) {
        val m = metrics ?: return
        chassis.draw(canvas, m.casting, m.bed.maxY, bottomClearance > 0, density)
    }

    /** One frame: every part gets the new colours before the next draw. */
    private fun updateColors(systemUiMode: Int = context.applicationContext.resources.configuration.uiMode) {
        val next = KeyboardColors.of((preferences?.theme ?: KeyboardTheme.SYSTEM).isDark(systemUiMode))
        panel?.dark = next.dark
        if (next !== colors) {
            colors = next
            setBackgroundColor(next.enamel)
            chassis.colors = next
            keyboardView.colors = next
            candidateBar.colors = next
            grid.colors = next
            clips.colors = next
            preview.colors = next
            readingsStrip.colors = next
            Art.keep(next.dark)
            invalidate()
        }
        onDarkChanged?.invoke()
    }

    override fun applyAppearance(settings: TypingSettings) {
        preferences = settings
        keyboardView.showsLoupe = settings.loupeEnabled
        keyboardView.showsPreviews = settings.keyPreviewEnabled
        keyboardView.holdsForSymbols = settings.holdForSymbols
        keyboardView.numberHintsOnly = settings.numberHintsOnly
        updateColors()
        if (isSettingsPanelVisible) panel?.display(settings)
        requestLayout()
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        context.applicationContext.registerComponentCallbacks(systemChanges)
        updateColors()
    }

    override fun onDetachedFromWindow() {
        context.applicationContext.unregisterComponentCallbacks(systemChanges)
        super.onDetachedFromWindow()
    }

    override fun showCandidateUndo(original: String?, perform: () -> Unit) {
        val title = when {
            original == null -> null
            original.isEmpty() -> context.getString(R.string.undo_insert)
            else -> context.getString(R.string.undo_restore, original)
        }
        candidateBar.updateUndo(title, if (original.isNullOrEmpty()) title else original, arrow = title != null)
        candidateBar.onUndo = perform
    }

    override fun showPaste(preview: String?, perform: () -> Unit) {
        candidateBar.updateUndo(
            if (preview == null) context.getString(R.string.paste) else context.getString(R.string.paste_preview, preview)
        )
        candidateBar.onUndo = perform
    }

    override fun showDeleteSelection(text: String?, steps: Int) = candidateBar.showSelection(text, steps)

    override fun showCursorOffset(offset: Int) = candidateBar.showCursorOffset(offset)
    override fun showCursorMode(active: Boolean) = candidateBar.showCursorMode(active)
    override fun showEraseMode(deleted: Int) = candidateBar.showEraseMode(deleted)

    override val canHoldToSwitch: Boolean get() = keyboardView.onSwitchInputMethod != null
    override fun showBallHint() = candidateBar.showHint(R.string.ball_hint)
    override fun showSwitchHint() = candidateBar.showHint(R.string.switch_hint)
    override fun hideSwitchHint() = candidateBar.hideSwitchHint()

    override fun setRows(rows: List<KeyRow>) {
        val wasTen = keyboardView.secondRowTen
        val wasNine = keyboardView.nineKey
        keyboardView.rows = rows
        if (wasTen != keyboardView.secondRowTen || wasNine != keyboardView.nineKey) {
            metrics?.let {
                val kb = SelectricLayout.Keybed.forDisplay(
                    it.bed.size, secondRowTen = keyboardView.secondRowTen, compactLandscape = it.landscapeCompact,
                    nineKey = keyboardView.nineKey,
                )
                chassis.setGeometry(it, kb)
                placeReadingsStrip(it, kb)
            }
            updateKeyboardVisibility()
            invalidate()
            // R69: the side key's slot moves between the layouts; the key view places the system's button.
            if (wasNine != keyboardView.nineKey) requestLayout()
        }
    }

    override fun setShiftState(state: ShiftState) = keyboardView.setShiftState(state)

    override fun setReturnFace(face: String) = keyboardView.setReturnFace(face)

    override fun setSecureField(secure: Boolean) {
        keyboardView.isSecureField = secure
    }

    override fun setCandidateItems(items: List<CandidateItem>, currentWord: String?, strong: Int?) =
        candidateBar.setItems(items, currentWord, strong)

    override fun setSettingsPanel(visible: Boolean) {
        if (visible) {
            val controls = panel ?: MachineSettingsView(context, inApp = false, clipboardList = clipboard != null, actions = actions).also { created ->
                created.back.setOnClickListener { onSettingsTap?.invoke() }
                created.onOpenClipboard = {
                    onSettingsTap?.invoke()
                    showClipboard(true)
                }
                addView(created)
                panel = created
            }
            controls.dark = colors.dark
            controls.bottomClearance = bottomClearance
            preferences?.let(controls::display)
            if (!isSettingsPanelVisible) controls.resetScroll()
            keyboardView.cancelPlayback()
        }
        val changed = isSettingsPanelVisible != visible
        isSettingsPanelVisible = visible
        updateKeyboardVisibility()
        candidateBar.visibility = if (visible || replaying) INVISIBLE else VISIBLE
        panel?.visibility = if (visible) VISIBLE else GONE
        onDarkChanged?.invoke()
        if (changed) {
            val focus = if (visible) panel?.back else candidateBar.settings
            focus?.post { focus.sendAccessibilityEvent(AccessibilityEvent.TYPE_VIEW_FOCUSED) }
        }
    }

    override fun dismissSettingsPanel() = setSettingsPanel(visible = false)
}
