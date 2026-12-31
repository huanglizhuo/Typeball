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
    override var isSettingsPanelVisible = false
        private set

    private val density = resources.displayMetrics.density
    private val candidateBar = CandidateBarView(context)
    private val chassis = SelectricChassis(context)
    private val grid = CandidateGridView(context)
    private val preview = KeyPreviewView(context)
    private val clips = ClipboardListView(context)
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
        candidateBar.onLoadMore = { onMorePinyin?.invoke() }
        candidateBar.onRetry = { onRetryDictionary?.invoke() }
        candidateBar.settings.setOnClickListener {
            if (isClipboardVisible) showClipboard(false) else onSettingsTap?.invoke()
        }
        candidateBar.onWord = { onCandidateSelected?.invoke(it) }
        candidateBar.onComposing = {
            if (chassis.coversDividers != it) {
                chassis.coversDividers = it
                invalidate()
            }
        }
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

    private fun showPreviews() {
        val m = metrics ?: return
        preview.plates = keyboardView.previews.map { (key, text) ->
            val face = LayoutRect(key.minX + m.bed.minX, key.minY + m.bed.minY, key.width, key.height)
            val plate = SelectricLayout.keyPreviewFrame(face, m.casting.width, m.bar.maxY)
            KeyPreviewView.Plate(avoidLoupe(plate, face, m), text)
        }
    }

    // Keep the preview over the key where possible. Compact keyboards have
    // too little room below the lens, so use the nearer side of the frame.
    private fun avoidLoupe(plate: LayoutRect, face: LayoutRect, layout: SelectricLayout): LayoutRect {
        if (!keyboardView.showsLoupe) return plate
        val lens = keyboardView.loupeBounds
        val left = lens.minX + layout.bed.minX
        val right = lens.maxX + layout.bed.minX
        val bottom = lens.maxY + layout.bed.minY
        if (plate.minY >= bottom || plate.maxX <= left || plate.minX >= right) return plate
        val room = face.minY - 1f - bottom
        if (room >= 22f) return plate.copy(y = bottom, height = min(room, plate.height))
        val before = left - plate.width
        val after = right
        val useLeft = before >= 3 && (plate.midX < (left + right) / 2 || after + plate.width > layout.casting.width - 3)
        return plate.copy(x = if (useLeft) before else after)
    }

    private fun updateSideKey() {
        val next = SelectricSideKey(showsGlobe, showsLanguageKey)
        if (sideKey == next) return
        sideKey = next
        chassis.setHousing(showsSideKey = next != SelectricSideKey.HIDDEN)
        keyboardView.setSideKey(next)
        requestLayout()
        invalidate()
    }

    override fun setLanguage(language: InputLanguage) = keyboardView.setLanguage(language)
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
        keyboardView.visibility = if (isGridVisible || isClipboardVisible || isSettingsPanelVisible) INVISIBLE else VISIBLE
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
     * or 32 in landscape. The open grid's rows start below that; its paper covers the gap.
     */
    private fun placeCandidateBar(next: SelectricLayout, kb: SelectricLayout.Keybed, w: Float, h: Float) {
        val bar = next.bar
        val touch = max(bar.height, if (bar.height >= 30) 40f else 32f)
        candidateBar.landscapeCompact = next.landscapeCompact
        candidateBar.stripHeight = (bar.height * density).roundToInt()
        if (next.landscapeCompact) {
            candidateBar.place(kb.bay.minX * density, bar.minY * density, kb.bay.width * density, touch * density)
        } else {
            candidateBar.place(bar.minX * density, bar.minY * density, bar.width * density, touch * density)
        }
        if (next.landscapeCompact) {
            // 背景从 bed 顶部铺起遮住 bay 缝隙，行本身排在候选条触摸区之下；底部 inset 只扣一次。
            val bedTop = floor(next.bed.minY * density).toInt()
            val topPad = (candidateBar.bottom - bedTop).coerceAtLeast(0)
            val bottomPad = ((if (systemDock) bottomClearance + 12f else bottomClearance) * density).roundToInt()
            grid.setPadding(0, topPad, 0, bottomPad)
            clips.setPadding(0, topPad, 0, bottomPad)
        } else {
            // From the bar's pixel edge: rounded on its own, the first row can sit 1 px under the bar.
            val covered = candidateBar.bottom - floor(next.bed.minY * density).toInt()
            val extra = if (systemDock) ((48f - bottomClearance).coerceAtLeast(0f) * density).roundToInt() else 0
            grid.setPadding(0, covered, 0, extra)
            clips.setPadding(0, covered, 0, extra)
        }
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val w = (r - l).toFloat()
        val h = (b - t).toFloat()
        val raw = SelectricLayout(LayoutSize(w / density, h / density), bottomClearance)
        // 核心 SelectricLayout 的比例与 iOS 共享向量保持一致；容器内横屏单独加高单行候选条。
        val next = if (raw.landscapeCompact) {
            val barH = min(28f, raw.bed.maxY * 0.18f)
            raw.copy(bar = raw.bar.copy(height = barH), bed = raw.bed.copy(y = barH, height = raw.bed.maxY - barH))
        } else raw
        metrics = next
        val showsSide = SelectricSideKey(showsGlobe, showsLanguageKey) != SelectricSideKey.HIDDEN
        keyboardView.compactLandscape = next.landscapeCompact
        val kb = SelectricLayout.Keybed.forDisplay(
            next.bed.size, showsSide, keyboardView.secondRowTen, compactLandscape = next.landscapeCompact,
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
        if (next.landscapeCompact) {
            val bedTopPx = floor(next.bed.minY * density)
            val ph = (h - bedTopPx).coerceAtLeast(0f)
            grid.place(next.bed.minX * density, bedTopPx.toFloat(), next.bed.width * density, ph)
            clips.place(next.bed.minX * density, bedTopPx.toFloat(), next.bed.width * density, ph)
        } else {
            grid.place(next.bed.minX * density, next.bed.minY * density, next.bed.width * density, next.bed.height * density)
            clips.place(next.bed.minX * density, next.bed.minY * density, next.bed.width * density, next.bed.height * density)
        }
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
        candidateBar.updateUndo(
            when {
                original == null -> null
                original.isEmpty() -> context.getString(R.string.undo_insert)
                else -> context.getString(R.string.undo_restore, original)
            }
        )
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

    override val canHoldToSwitch: Boolean get() = keyboardView.onSwitchInputMethod != null
    override fun showBallHint() = candidateBar.showHint(R.string.ball_hint)
    override fun showSwitchHint() = candidateBar.showHint(R.string.switch_hint)
    override fun hideSwitchHint() = candidateBar.hideSwitchHint()

    override fun setRows(rows: List<KeyRow>) {
        val wasTen = keyboardView.secondRowTen
        keyboardView.rows = rows
        if (wasTen != keyboardView.secondRowTen) {
            metrics?.let { chassis.setGeometry(it, SelectricLayout.Keybed.forDisplay(it.bed.size, secondRowTen = keyboardView.secondRowTen)) }
            invalidate()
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
