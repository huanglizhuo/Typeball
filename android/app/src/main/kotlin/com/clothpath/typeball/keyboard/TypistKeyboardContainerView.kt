package com.clothpath.typeball.keyboard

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
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyRow
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.core.LayoutSize
import com.clothpath.typeball.core.SelectricLayout
import com.clothpath.typeball.core.SelectricSideKey
import com.clothpath.typeball.core.ShiftState
import com.clothpath.typeball.core.TypingContainer
import com.clothpath.typeball.core.TypingSettings
import com.clothpath.typeball.data.TypewriterSkin
import com.clothpath.typeball.data.style
import kotlin.math.min

class TypistKeyboardContainerView(context: Context, private val skin: TypewriterSkin = TypewriterSkin.selectric(context.assets)) :
    ViewGroup(context), TypingContainer {

    override val keyboardView = MechanicalKeyboardView(context, skin)

    override var onKey: ((String) -> Unit)? = null
        set(value) {
            field = value
            keyboardView.onKey = value
        }
    override var onStrike: ((String) -> Unit)? = null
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
    override var onLanguage: ((InputLanguage) -> Unit)? = null
    override var onSettingsTap: (() -> Unit)? = null
    override var onTheme: ((KeyboardTheme) -> Unit)? = null
    override var onAutoSpace: ((Boolean) -> Unit)? = null
    override var onMode: ((Boolean) -> Unit)? = null
    override var onSound: ((Boolean) -> Unit)? = null
    override var isSettingsPanelVisible = false
        private set

    private val density = resources.displayMetrics.density
    private val candidateBar = CandidateBarView(context)
    private val chassis = SelectricChassis(context)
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

    /** The dark settings panel reaches under the navigation bar; the casting is light in both appearances. */
    val isPanelDark get() = isSettingsPanelVisible && isDark()
    var onPanelDarkChanged: (() -> Unit)? = null

    var replaying = false
        set(value) {
            field = value
            candidateBar.visibility = if (value || isSettingsPanelVisible) INVISIBLE else VISIBLE
            keyboardView.isUserInteractionEnabled = !value
            importantForAccessibility =
                if (value) IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS else IMPORTANT_FOR_ACCESSIBILITY_AUTO
        }

    private val maskPaint = Paint().apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN) }
    private var cornerRadius = 0f

    init {
        setWillNotDraw(false)
        setBackgroundColor(SelectricChassis.ENAMEL)
        addView(keyboardView)
        addView(candidateBar)
        candidateBar.settings.setOnClickListener { onSettingsTap?.invoke() }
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
    override fun setPinyin(preedit: String, candidates: List<String>) = candidateBar.setPinyin(preedit, candidates)

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val w = (r - l).toFloat()
        val h = (b - t).toFloat()
        val next = SelectricLayout(LayoutSize(w / density, h / density), bottomClearance)
        metrics = next
        cornerRadius = min(13f, next.bar.height * 0.4f) * density
        invalidateOutline()
        candidateBar.place(next.bar.minX * density, next.bar.minY * density, next.bar.width * density, next.bar.height * density)
        keyboardView.place(next.bed.minX * density, next.bed.minY * density, next.bed.width * density, next.bed.height * density)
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
        chassis.draw(canvas, skin, m.casting, m.bed.maxY, bottomClearance > 0, density)
    }

    private fun isDark(): Boolean {
        val override = preferences?.theme?.style ?: Configuration.UI_MODE_NIGHT_UNDEFINED
        val night = if (override != Configuration.UI_MODE_NIGHT_UNDEFINED) override
        else resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        return night == Configuration.UI_MODE_NIGHT_YES
    }

    override fun applyAppearance(settings: TypingSettings) {
        preferences = settings
        panel?.dark = isDark()
        if (isSettingsPanelVisible) panel?.display(settings)
        onPanelDarkChanged?.invoke()
        requestLayout()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        panel?.dark = isDark()
        onPanelDarkChanged?.invoke()
    }

    override fun showCandidateUndo(title: String?, perform: () -> Unit) {
        candidateBar.updateUndo(title)
        candidateBar.onUndo = perform
    }

    override fun showCursorMode(active: Boolean) = candidateBar.showCursorMode(active)

    override fun setRows(rows: List<KeyRow>) {
        keyboardView.rows = rows
    }

    override fun setShiftState(state: ShiftState) = keyboardView.setShiftState(state)

    override fun setCandidateItems(items: List<CandidateItem>, currentWord: String?) =
        candidateBar.setItems(items, currentWord)

    override fun setSettingsPanel(visible: Boolean, isShared: Boolean, fullAccess: Boolean?) {
        if (visible) {
            val controls = panel ?: MachineSettingsView(context, inApp = false).also { created ->
                created.back.setOnClickListener { onSettingsTap?.invoke() }
                created.onLanguage = { onLanguage?.invoke(it) }
                created.onTheme = { onTheme?.invoke(it) }
                created.onAutoSpace = { onAutoSpace?.invoke(it) }
                created.onMode = { onMode?.invoke(it) }
                created.onSound = { onSound?.invoke(it) }
                addView(created)
                panel = created
            }
            controls.dark = isDark()
            controls.bottomClearance = bottomClearance
            controls.setHint(if (fullAccess == false) "播放击键音效需要在系统键盘设置中开启完全访问。" else null)
            preferences?.let(controls::display)
            if (!isSettingsPanelVisible) controls.resetScroll()
            keyboardView.cancelPlayback()
        }
        val changed = isSettingsPanelVisible != visible
        isSettingsPanelVisible = visible
        keyboardView.visibility = if (visible) INVISIBLE else VISIBLE
        candidateBar.visibility = if (visible || replaying) INVISIBLE else VISIBLE
        panel?.visibility = if (visible) VISIBLE else GONE
        onPanelDarkChanged?.invoke()
        if (changed) {
            val focus = if (visible) panel?.back else candidateBar.settings
            focus?.post { focus.sendAccessibilityEvent(AccessibilityEvent.TYPE_VIEW_FOCUSED) }
        }
    }

    override fun dismissSettingsPanel() = setSettingsPanel(visible = false, isShared = false, fullAccess = null)
}
