package com.clothpath.typeball.keyboard

import com.clothpath.typeball.R
import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Rect
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Choreographer
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.accessibility.AccessibilityNodeInfo
import androidx.core.view.ViewCompat
import androidx.core.view.accessibility.AccessibilityNodeInfoCompat
import androidx.customview.widget.ExploreByTouchHelper
import com.clothpath.typeball.core.KeyboardLayout
import com.clothpath.typeball.core.KeyboardPerfEvent
import com.clothpath.typeball.core.KeyboardPerfTrace
import com.clothpath.typeball.core.deleteSlideWords
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.Key
import com.clothpath.typeball.core.KeyRow
import com.clothpath.typeball.core.KeyboardPage
import com.clothpath.typeball.core.LayoutPoint
import com.clothpath.typeball.core.LayoutRect
import com.clothpath.typeball.core.NineKey
import com.clothpath.typeball.core.SelectricLayout
import com.clothpath.typeball.core.SelectricMotion
import com.clothpath.typeball.core.SelectricSideKey
import com.clothpath.typeball.core.SelectricSound
import com.clothpath.typeball.core.ShiftState
import com.clothpath.typeball.core.TypingKeyboardView
import com.clothpath.typeball.core.TypeWheel
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round
import kotlin.math.roundToInt

/** Modular mechanical typewriter keybed with a moving type element. */
class MechanicalKeyboardView(context: Context) :
    ViewGroup(context), TypingKeyboardView {

    // Public API

    var rows: List<KeyRow> = emptyList()
        set(value) {
            field = value
            val nextPage = pageName(value)
            val pageChanged = nextPage != currentPage
            currentPage = nextPage
            if (pageChanged) {
                endErase()
                for (stroke in activeStrokes) stroke.previews = false
            }
            // 大小写变化只换字球与键面：不动按住的手指、预览与键帽动作。
            selectricElement.setWheel(wheelName(value), animated = isAttachedToWindow && !reduceMotion)
            if (selectricElement.isAnimating) startDisplayLink()
            configureKeys()
        }

    var onKey: ((String) -> Unit)? = null
    override var onShiftHold: ((Boolean, Boolean) -> Unit)? = null
    override var onKeyContact: ((String) -> Unit)? = null
    override var onLongPress: (() -> Unit)? = null
    /** R24: holding 中/英 opens the system's picker. Only a system keyboard supplies it. */
    var onSwitchInputMethod: (() -> Unit)? = null
        set(value) {
            field = value
            accessibility.invalidateRoot()
        }
    var onStrike: ((String, Boolean) -> Unit)? = null
    var onDeleteRepeat: (() -> Unit)? = null
    var onStrokeBegan: ((String) -> Unit)? = null
    override var onMechanism: ((SelectricSound) -> Unit)? = null
        set(value) {
            field = value
            selectricElement.onSound = value
        }
    override var onManualTouch: (() -> Unit)? = null
    override var onLetterContact: ((String, String?) -> Unit)? = null
    override var onCursorMode: ((Boolean) -> Unit)? = null
    override var onCursorStep: ((Int) -> Unit)? = null
    override var onCursorDrag: ((Float, Float) -> Unit)? = null
    override var usesContinuousCursorDrag = false
    /** R63 删除模式进出；模式里字球的每一步走 onEraseStep（负删、正放回），不走光标回调。 */
    override var onEraseMode: ((Boolean) -> Unit)? = null
    override var onEraseStep: ((Int) -> Unit)? = null
    var isErasing = false
        private set
    internal var eraseIdleDelay = ERASE_IDLE_DELAY
    /** 够格当第一下的那次单点抬起的时间（uptimeMillis）。 */
    private var eraseTapAt: Long? = null
    private val eraseIdle = Runnable { endErase() }
    override var onDeleteSlide: ((Int) -> Unit)? = null
    override var onDeleteSlideEnd: ((Boolean) -> Unit)? = null
    /** R69：'1'…'9' → 球该转到的字符；没给时 '1' 不动球，其余用组内第二个字母。 */
    override var onPredict: ((Char) -> Char?)? = null

    /** R28: the 长按输入符号 setting: the hold and the hints. */
    var holdsForSymbols = true
        set(value) {
            if (field == value) return
            field = value
            configureKeys()
            accessibility.invalidateRoot()
        }

    var numberHintsOnly = false
        set(value) {
            if (field == value) return
            field = value
            configureKeys()
        }

    // MARK: - Key preview (R20)

    /** [previews] may have changed. */
    var onPreviewsChanged: (() -> Unit)? = null

    /** The 按键预览 setting. */
    var showsPreviews = true
        set(value) {
            field = value
            onPreviewsChanged?.invoke()
        }

    /** A password field shows none. */
    var isSecureField = false
        set(value) {
            field = value
            selectricElement.secure = value
            accessibility.invalidateRoot()
            onPreviewsChanged?.invoke()
        }

    /** A character key under a finger; [finger] stays the same for as long as it is that key.
     *  R69.6: a nine-key's [text] is the character its ball turns to, as a capital; [group] is its letters, under it. */
    class Preview(val finger: Any, val face: LayoutRect, val text: String, val group: String? = null)

    val previews: List<Preview>
        get() {
            // R69.6: a nine-key in landscape has wide caps, and a plate would cover the pinyin and candidates.
            if (!showsPreviews || isSecureField || nineKey && compactLandscape == true) return emptyList()
            return activeStrokes.mapNotNull { stroke ->
                // Function keys have word IDs and nothing on the ball; a held symbol shows instead.
                if (!stroke.previews || stroke.released || !stroke.showsOnBall) return@mapNotNull null
                val key = flatKeys.getOrNull(stroke.slot) ?: return@mapNotNull null
                // R69.6: a nine-key's plate shows the character its ball turns to, as a capital, its group under it.
                val nine = NineKey.digit(stroke.keyID) != null
                val ball = stroke.ball?.uppercaseChar()?.toString()
                val character = stroke.symbol ?: if (nine) ball ?: return@mapNotNull null else key.label
                val group = key.label.takeIf { nine && stroke.symbol == null && stroke.keyID != NineKey.id('1') }
                slotRect(stroke.slot)?.let { Preview(stroke, it, character, group) }
            }
        }

    internal var showsLoupe: Boolean
        get() = selectricElement.showsLoupe
        set(value) {
            selectricElement.showsLoupe = value
            selectric.invalidate() // the pane is drawn by the keybed
        }

    /** The glass where the carriage will come to rest, while the lens is on; previews steer clear of it. */
    internal val paneAtRest: LayoutRect?
        get() = if (showsLoupe) selectric.paneAtRest else null

    /** Around the ball: its drag target. */
    internal val loupeBounds: LayoutRect
        get() {
            val e = selectricElement
            val radius = e.height / density * 0.33f + 2f
            return LayoutRect(
                (e.x + e.width / 2f) / density - radius, (e.y + e.height / 2f) / density - radius,
                2 * radius, 2 * radius,
            )
        }

    /** The system switch key. The host handles the switch; only the cap moves here. */
    val inputModeButton = View(context)

    /** UIView.isUserInteractionEnabled; off while a draft replays. */
    var isUserInteractionEnabled = true

    private var sideKey = SelectricSideKey.GLOBE
    private var language = InputLanguage.ENGLISH
    private var returnFace = "⏎"

    fun setReturnFace(face: String) {
        if (returnFace == face) return
        returnFace = face
        configureKeys()
    }

    fun setSideKey(key: SelectricSideKey) {
        if (sideKey == key) return
        sideKey = key
        if (key != SelectricSideKey.GLOBE) releaseInputMode()
        inputModeButton.visibility = if (key == SelectricSideKey.GLOBE) VISIBLE else GONE
        selectric.showsSideKey = key != SelectricSideKey.HIDDEN
        configureKeys()
        requestLayout()
    }

    fun setLanguage(language: InputLanguage) {
        if (this.language == language) return
        this.language = language
        configureKeys()
    }

    // The language key is an ordinary key standing in the globe's slot, so
    // hit testing, travel and accessibility need no special case for it.
    private fun configureKeys() {
        var keys = rows.flatten()
        if (sideKey == SelectricSideKey.LANGUAGE) {
            keys = keys.map {
                // Label the destination. The space bar names the current mode.
                if (it.id != FunctionKeyID.nextKeyboard) it
                else Key(FunctionKeyID.language, context.getString(
                    if (language == InputLanguage.CHINESE) R.string.language_key_en else R.string.language_key_zh,
                ))
            }
        }
        val chinese = language == InputLanguage.CHINESE
        keys = keys.map { it ->
            if (it.id == FunctionKeyID.space) Key(it.id, context.getString(if (chinese) R.string.language_chinese else R.string.language_english)) else it
        }
        keys = keys.map { if (it.id == FunctionKeyID.`return`) Key(it.id, returnFace) else it }
        flatKeys = keys
        selectric.hints = when {
            !holdsForSymbols -> emptyMap()
            numberHintsOnly -> KeyboardLayout.holdSymbols(language).filterValues { it.singleOrNull()?.isDigit() == true }
            else -> KeyboardLayout.holdSymbols(language)
        }
        selectric.configure(keys, secondRowTen = secondRowTen, nineKey = nineKey)
        accessibility.invalidateRoot()
        onPreviewsChanged?.invoke()
    }

    internal val secondRowTen: Boolean get() = rows.getOrNull(3)?.size == 7
    /** R69：首行 4 个键，识别方法同 [secondRowTen]。 */
    internal val nineKey: Boolean get() = rows.getOrNull(0)?.size == 4

    val hasPendingReplayImpact: Boolean
        get() = activeStrokes.any { it.impact != null && !it.strikeFired }

    // Rendering state

    private var currentPage = KeyboardPage.LETTERS
    private var flatKeys: List<Key> = emptyList()

    private val selectric = SelectricKeybedView(context)
    internal var compactLandscape: Boolean?
        get() = selectric.compactLandscape
        set(value) { selectric.compactLandscape = value }
    private val selectricElement get() = selectric.element
    internal var colors by selectric::colors
    private var caretFraction = 0f
    private var shiftState = ShiftState.OFF
    private val density = resources.displayMetrics.density

    fun setShiftState(state: ShiftState) {
        shiftState = state
        selectric.setShiftState(state)
        accessibility.invalidateRoot()
    }

    // Interaction and animation state

    private inner class KeyStroke(
        val slot: Int,
        val keyID: String,
        /** R69.5: a reading of the left column: run instead of the key, and the ball stays. */
        val reading: (() -> Unit)? = null,
    ) {
        /** R69：字球为这根手指转到的字符，落指（先提交按着的键）或滑到别的键时算一次；功能键没有。 */
        val ball: Char? = if (reading == null) ballCharacter(keyID) else null
        /** R69.3: a cap of the left column takes the depth itself; its slot is -1. */
        var cap: ((Float) -> Unit)? = null
        var depth = 0f
        var travelProgress = 0.0
        var releaseOrigin: Float? = null
        var target = 1f
        var released = false
        var strikeFired = false
        var keyCommitted = false
        var repeatFired = false
        var isProgrammatic = false
        var speed = 1.0
        var impact: (() -> Unit)? = null
        var repeatTimer: Runnable? = null
        /** Space: cursor mode. 中/英: the input method picker. */
        var holdTimer: Runnable? = null
        var inCursorMode = false
        var lastCursorX = 0f
        var lastCursorY = 0f
        var lastCursorTime = 0L
        var cursorRemainder = 0f
        var neighborID: String? = null
        /** This finger has already pressed Shift; sliding back must not press it again. */
        var pressedShift = false
        var holdsShift = false
        /** A finger is on this key and the keyboard has stayed on this page. */
        var previews = false
        /** R28: held long enough; this goes in instead of the letter. */
        var symbol: String? = null
        var holdSymbol: String? = null
        /** R69：球上有这根手指的预览（字符或长按出的符号），抬起时要收掉。 */
        val showsOnBall: Boolean get() = ball != null || symbol != null
        /** 按下事件的时间（uptimeMillis），长按按它算。 */
        var pressedAt = 0L
        /** R29: the finger came down on this key, not slid onto it. */
        var direct = false
        /** R29: words selected while ⌫ is dragged left; -1 outside that mode. */
        var slideWords = -1
        /** A held Shift may still slide to another key until a second finger lands. */
        var slidable = false
        /** 球头拖拽移光标：记录起点以让 carriage 1:1 跟手。 */
        var dragsTypeball = false
        var dragStartX = 0f
        var dragStartFraction = 0f
        /** 越出滑轨端点的方向：-1 左、+1 右、0 在滑轨内；非 0 时按这里复用 holdTimer 做光标连步。 */
        var overdragDirection = 0
        /** R63：这根手指在删字；进入模式的那一下；走过格。 */
        var erases = false
        var entersErase = false
        var stepped = false
    }

    private val activeStrokes = ArrayList<KeyStroke>()
    private var inputModeStroke: KeyStroke? = null
    private val touchStrokes = HashMap<Int, KeyStroke>()
    private val timers = Handler(Looper.getMainLooper())
    private var linked = false
    private var lastTick = 0.0
    private var touchPendingFirstFrame = false
    private val frame = Choreographer.FrameCallback { tick(it / 1e9) }

    private val accessibility = Keys()

    init {
        isMotionEventSplittingEnabled = true
        selectricElement.setWheel(TypeWheel.LETTERS, animated = false)
        selectric.followCaret(caretFraction, animated = false)
        addView(selectric)

        inputModeButton.contentDescription = context.getString(R.string.key_next_keyboard)
        inputModeButton.isClickable = true
        inputModeButton.accessibilityDelegate = object : AccessibilityDelegate() {
            override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfo) {
                super.onInitializeAccessibilityNodeInfo(host, info)
                info.viewIdResourceName = "mechanical.key.nextKeyboard"
            }
        }
        @SuppressLint("ClickableViewAccessibility")
        val listener = OnTouchListener { view, event ->
            val inside = event.x >= 0 && event.y >= 0 && event.x < view.width && event.y < view.height
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> pressInputMode(event.eventTime)
                MotionEvent.ACTION_MOVE -> if (inside) pressInputMode(event.eventTime) else releaseInputMode()
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> releaseInputMode()
            }
            false
        }
        inputModeButton.setOnTouchListener(listener)
        addView(inputModeButton)

        selectric.configure(flatKeys)
        ViewCompat.setAccessibilityDelegate(this, accessibility)
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        stopDisplayLink()
        // No up or cancel may follow: drop the fingers, so Shift cannot stay held.
        cancelTouches()
        for (s in activeStrokes) cancelTimers(s)
    }

    /** Hidden (keyboard closed, grid or settings over the keys): the plates go at once. */
    override fun onVisibilityAggregated(isVisible: Boolean) {
        super.onVisibilityAggregated(isVisible)
        if (isVisible) return
        endErase()
        cancelStrip()
        for (stroke in activeStrokes) stroke.previews = false
        onPreviewsChanged?.invoke()
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        if (activeStrokes.isNotEmpty() || selectric.isAnimating) startDisplayLink()
    }

    // Layout

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        selectric.place(0f, 0f, (r - l).toFloat(), (b - t).toFloat())
        slotRect(selectric.keybed.sideKeySlot)?.let {
            inputModeButton.place(it.minX * density, it.minY * density, it.width * density, it.height * density)
        }
        accessibility.invalidateRoot()
        onPreviewsChanged?.invoke()
    }

    private var displayedCaretFraction = 0f

    override fun followCaret(fraction: Float, animated: Boolean) {
        caretFraction = min(1f, max(0f, fraction))
        // 手指拖着球头时 carriage 跟手走，只记录控制器回报的目标比例，不抢走球头。
        if (touchStrokes.values.any { it.dragsTypeball }) return
        displayedCaretFraction = caretFraction
        selectric.followCaret(caretFraction, animated)
        if (selectric.isAnimating) startDisplayLink()
    }

    override fun clearPrintedDie() {
        selectricElement.clearPrintedDie(mediaTime())
        startDisplayLink()
    }

    override fun showCursorCharacter(context: String?) {
        selectricElement.showCursorCharacter(context, mediaTime())
        startDisplayLink()
    }

    override fun backspace(context: String?) {
        selectricElement.backspace(context, at = mediaTime())
        startDisplayLink()
    }

    // Coordinate mapping

    private fun rowRange(slot: Int) = selectric.keybed.slotRanges.first { slot in it }

    private fun slotRect(slot: Int): LayoutRect? = selectric.keybed.keys.getOrNull(slot)

    /** [x] and [y] in points. */
    private fun hitTestSlot(x: Float, y: Float): Pair<Int, String?>? {
        val slot = selectric.keybed.hit(LayoutPoint(x, y)) ?: return null
        return slot to neighbor(slot, x)
    }

    private fun isLetter(id: String) = id.length == 1 && id[0] in 'a'..'z'
    /** R69：九宫格的字母键滑键时与字母同样对待（给按住的 Shift）；邻键纠错仍只算 a–z。 */
    private fun typesLetter(id: String) = isLetter(id) || (NineKey.digit(id)?.let { it > '1' } == true)

    /** R69：这个键落指时字球转到的字符；单字符键是自己，'1' 没有试算结果就没有（组内无字母）。 */
    private fun ballCharacter(keyID: String): Char? {
        val digit = NineKey.digit(keyID) ?: return keyID.singleOrNull()
        return onPredict?.invoke(digit) ?: NineKey.groups[digit]?.get(1)
    }

    private fun neighbor(slot: Int, x: Float): String? {
        val key = flatKeys.getOrNull(slot) ?: return null
        val face = slotRect(slot) ?: return null
        if (!isLetter(key.id)) return null
        val offset = (x - face.midX) / max(1f, face.width / 2)
        val adjacent = slot + if (offset < 0) -1 else 1
        if (abs(offset) <= 0.45f || adjacent !in rowRange(slot)) return null
        return flatKeys.getOrNull(adjacent)?.id?.takeIf(::isLetter)
    }

    // Programmatic playback and completion

    override fun animateCompletionCharacter(character: String) {
        val keyID = when {
            character == "\n" || character == "\r\n" || character == "\r" -> FunctionKeyID.`return`
            character == " " -> FunctionKeyID.space
            else -> character.lowercase()
        }
        animateKey(keyID) {}
    }

    override fun animateKey(id: String, speed: Double, impact: () -> Unit) {
        // R69: a letter of a nine-key group (the strike after space commits) goes through that group's key.
        val slot = flatKeys.indexOfFirst { it.id == id }.let { if (it >= 0) it else groupSlot(id) }
        if (slot < 0) {
            onStrokeBegan?.invoke(id)
            onStrike?.invoke(id, true)
            impact()
            return
        }
        val stroke = KeyStroke(slot, id)
        stroke.isProgrammatic = true
        stroke.speed = max(0.25, speed)
        stroke.impact = impact
        beginStroke(stroke)
    }

    /** R69：字母 [id] 在九宫格里所在的键的槽；这页上没有那个键返回 -1。 */
    private fun groupSlot(id: String): Int {
        val letter = id.lowercase().singleOrNull() ?: return -1
        val key = NineKey.groups.entries.firstOrNull { letter in it.value }?.key ?: return -1
        return flatKeys.indexOfFirst { it.id == NineKey.id(key) }
    }

    /**
     * R69.5: a finger comes down on a cap of the left column, which the keybed does not draw.
     * [id] is the punctuation mark, or for a [reading] a letter of it, for the contact sound.
     * [cap] gets the press depth. Returns what [endStrip] takes.
     */
    fun pressStrip(id: String, cap: (Float) -> Unit, reading: (() -> Unit)? = null): Any {
        val now = SystemClock.uptimeMillis()
        onManualTouch?.invoke()
        commitHeldStrokes(now)
        endErase()
        val stroke = KeyStroke(-1, id, reading)
        stroke.cap = cap
        stroke.pressedAt = now
        stroke.strikeFired = reading != null // a reading is not struck
        onKeyContact?.invoke(id)
        beginStroke(stroke)
        return stroke
    }

    /** The finger lifts ([commit]) or the touch became a scroll; a press already voided does nothing. */
    fun endStrip(press: Any, commit: Boolean) {
        val stroke = press as? KeyStroke ?: return
        if (!stroke.released) releaseStroke(stroke, commit)
    }

    /** The column changes, hides or turns under a finger: nothing is typed and no cap stays down. */
    fun cancelStrip() {
        for (stroke in activeStrokes.toList()) {
            val cap = stroke.cap ?: continue
            if (stroke.released) continue
            stroke.cap = null
            cap(0f)
            releaseStroke(stroke, commit = false)
        }
    }

    private fun beginStroke(stroke: KeyStroke) {
        activeStrokes.add(stroke)
        if (stroke.reading == null) onStrokeBegan?.invoke(stroke.keyID)
        // The ball turns to the stroke's character; a key without one leaves it where it is.
        if (stroke.isProgrammatic) {
            selectricElement.select(stroke.ball?.toString() ?: stroke.keyID, at = mediaTime(), speed = stroke.speed)
        } else if (stroke.ball != null) {
            // R69.5: the column has marks the nine-key's ball lacks; bring one that carries them.
            if (stroke.cap != null) selectricElement.reach(stroke.ball.toString(), mediaTime())
            selectricElement.preview(stroke.ball.toString(), mediaTime(), speed = stroke.speed)
        }
        if (!stroke.isProgrammatic && stroke.cap == null) {
            if (stroke.keyID == FunctionKeyID.delete) scheduleDeleteRepeat(stroke)
            if (stroke.keyID == FunctionKeyID.space) scheduleCursorMode(stroke)
            if (stroke.keyID == FunctionKeyID.language && onSwitchInputMethod != null) scheduleSwitch(stroke)
            if (holdsForSymbols) KeyboardLayout.holdSymbols(language)[stroke.keyID]?.let { scheduleSymbol(stroke, it) }
        }
        startDisplayLink()
    }

    override fun cancelPlayback() {
        var changed = false
        for (stroke in activeStrokes) if (stroke.isProgrammatic) {
            stroke.impact = null
            stroke.target = 0f
            stroke.released = true
            changed = true
        }
        if (changed) startDisplayLink()
    }

    // Touch handling

    private fun pressInputMode(time: Long) {
        if (inputModeStroke != null) return
        val slot = flatKeys.indexOfFirst { it.id == FunctionKeyID.nextKeyboard }
        if (slot < 0) return
        val stroke = KeyStroke(slot, FunctionKeyID.nextKeyboard)
        stroke.keyCommitted = true
        stroke.strikeFired = true
        endErase()
        commitHeldStrokes(time)
        inputModeStroke = stroke
        activeStrokes.add(stroke)
        startDisplayLink()
    }

    private fun releaseInputMode() {
        val stroke = inputModeStroke ?: return
        inputModeStroke = null
        releaseStroke(stroke, commit = false)
    }

    /** Fingers now down will type nothing. */
    fun cancelTouches() {
        endErase()
        cancelStrip()
        for (id in touchStrokes.keys.toList()) touchEnded(id, cancelled = true)
    }

    override fun onInterceptTouchEvent(event: MotionEvent) = false

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (!isUserInteractionEnabled && touchStrokes.isEmpty()) return false
        val index = event.actionIndex
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                // A second finger may still be routed here while the candidate grid covers the keys.
                if (visibility != VISIBLE) return true
                parent?.requestDisallowInterceptTouchEvent(true)
                onManualTouch?.invoke()
                touchBegan(event.getPointerId(index), event.getX(index) / density, event.getY(index) / density, event.eventTime)
            }
            MotionEvent.ACTION_MOVE -> for (i in 0 until event.pointerCount) {
                touchMoved(event.getPointerId(i), event.getX(i) / density, event.getY(i) / density, event.eventTime)
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                touchMoved(event.getPointerId(index), event.getX(index) / density, event.getY(index) / density, event.eventTime)
                touchStrokes[event.getPointerId(index)]?.let { resolveHeldSymbol(it, event.eventTime) }
                val ball = touchStrokes[event.getPointerId(index)]?.takeIf { it.keyID == BALL_KEY && it.inCursorMode }
                touchEnded(event.getPointerId(index), cancelled = false)
                ball?.let { ballLifted(it, event.eventTime) }
            }
            MotionEvent.ACTION_CANCEL -> cancelTouches()
        }
        return true
    }

    /** 球头可抓取热区：球体外沿略外扩并限制在球头槽内，不抢占首行键位（dp）。 */
    private fun typeballGrabRect(): LayoutRect {
        val rect = loupeBounds
        val bay = selectric.keybed.bay
        val x0 = maxOf(rect.minX - 6f, bay.minX)
        val y0 = maxOf(rect.minY - 4f, bay.minY)
        val x1 = minOf(rect.maxX + 6f, bay.maxX)
        val y1 = minOf(rect.maxY + 4f, bay.maxY)
        return if (x1 > x0 && y1 > y0) LayoutRect(x0, y0, x1 - x0, y1 - y0) else LayoutRect.zero
    }

    private fun touchBegan(pointer: Int, x: Float, y: Float, time: Long) {
        // Committing may change the page, so hit testing comes after it.
        commitHeldStrokes(time)
        if (typeballGrabRect().contains(LayoutPoint(x, y))) {
            // 拖拽球头移光标：不进 activeStrokes、不出预览也不击字，直接走光标步进管线。
            val stroke = KeyStroke(0, BALL_KEY)
            stroke.keyCommitted = true
            stroke.strikeFired = true
            stroke.inCursorMode = true
            stroke.dragsTypeball = true
            stroke.dragStartX = x
            stroke.dragStartFraction = displayedCaretFraction
            stroke.lastCursorX = x
            stroke.lastCursorY = y
            stroke.lastCursorTime = time
            stroke.pressedAt = time
            val alone = touchStrokes.isEmpty() && inputModeStroke == null
            if (!alone) endErase()
            // R63.1：单点抬起后 0.3 s 内再按，按下即进入。
            stroke.entersErase = alone && !isErasing && eraseTapAt?.let { time - it <= ERASE_TAP_GAP } == true
            eraseTapAt = null
            stroke.erases = isErasing || stroke.entersErase
            touchStrokes[pointer] = stroke
            selectric.followDragFraction(displayedCaretFraction)
            if (!stroke.erases) {
                onCursorMode?.invoke(true)
                return
            }
            timers.removeCallbacks(eraseIdle)
            if (stroke.entersErase) {
                isErasing = true
                selectric.erasing = true
                onEraseMode?.invoke(true)
            }
            return
        }
        val (slot, neighbor) = hitTestSlot(x, y) ?: return
        val key = flatKeys.getOrNull(slot) ?: return
        if (key.id == FunctionKeyID.nextKeyboard) return
        endErase()
        val stroke = KeyStroke(slot, key.id)
        stroke.neighborID = neighbor
        stroke.lastCursorX = x
        stroke.lastCursorY = y
        stroke.lastCursorTime = time
        stroke.direct = true
        stroke.pressedAt = time
        touchStrokes[pointer] = stroke
        KeyboardPerfTrace.mark(KeyboardPerfEvent.TOUCH)
        touchPendingFirstFrame = true
        onKeyContact?.invoke(stroke.keyID)
        stroke.previews = true
        beginStroke(stroke)
        onPreviewsChanged?.invoke()
        if (stroke.keyID == FunctionKeyID.shift) {
            stroke.slidable = true
            pressShift(stroke)
        }
    }

    private fun touchMoved(pointer: Int, x: Float, y: Float, time: Long) {
        val stroke = touchStrokes[pointer] ?: return
        // 删除模式中途结束后，字球上的手指不再起作用。
        if (stroke.erases && !stroke.inCursorMode) return
        if (stroke.inCursorMode) {
            val dx = x - stroke.lastCursorX
            val dy = y - stroke.lastCursorY
            val dtMs = time - stroke.lastCursorTime
            stroke.lastCursorX = x
            stroke.lastCursorY = y
            stroke.lastCursorTime = time
            if (!stroke.erases && usesContinuousCursorDrag) {
                if (dx != 0f || dy != 0f) {
                    stroke.stepped = true
                    onCursorDrag?.invoke(dx, dy)
                }
            } else if (stroke.erases) {
                stroke.cursorRemainder += dx
                val steps = round((stroke.cursorRemainder / CURSOR_STEP).toDouble()).toInt()
                if (steps != 0) {
                    stroke.cursorRemainder -= steps * CURSOR_STEP
                    ballStep(stroke, steps)
                }
            } else {
                // 慢拖 12 dp 精准逐字，快拖平滑加速（最高 2.5 倍）。
                val gainX = if (dtMs in 3L..149L) {
                    val speed = kotlin.math.abs(dx) / (dtMs / 1000f)
                    val ramp = ((speed - 220f) / 680f).coerceIn(0f, 1f)
                    1f + 1.5f * ramp
                } else {
                    1f
                }
                stroke.cursorRemainder += dx * gainX
                // Keep the fractional displacement so a 32 pt drag snaps to the
                // nearest of the 12 pt caret stops, regardless of event frequency.
                val steps = round((stroke.cursorRemainder / CURSOR_STEP).toDouble()).toInt()
                if (steps != 0) {
                    stroke.cursorRemainder -= steps * CURSOR_STEP
                    ballStep(stroke, steps)
                }
            }
            if (stroke.dragsTypeball) {
                val keybed = selectric.keybed
                val track = (keybed.carriage(1f).midX - keybed.carriage(0f).midX).coerceAtLeast(1f)
                val raw = stroke.dragStartFraction + (x - stroke.dragStartX) / track
                // 端点硬停；越过端点按住仍由下面的连发继续移动光标。
                displayedCaretFraction = raw.coerceIn(0f, 1f)
                selectric.followDragFraction(displayedCaretFraction)
                updateOverdragRepeat(stroke, when {
                    raw > 1f -> 1
                    raw < 0f -> -1
                    else -> 0
                })
            }
            return
        }
        if (slideDelete(stroke, x)) return
        // A Shift that is modifying another finger's letters stays held wherever it drifts.
        if (stroke.holdsShift && !stroke.slidable) return
        val keybed = selectric.keybed
        if (keybed.holds(stroke.slot, LayoutPoint(x, y))) {
            if (stroke.keyID == FunctionKeyID.space) {
                stroke.lastCursorX = x
                stroke.lastCursorY = y
                stroke.lastCursorTime = time
            }
            return
        }
        val hit = hitTestSlot(x, y)
        val key = hit?.let { flatKeys.getOrNull(it.first) }
        if (hit == null || key == null) {
            // 左、右、下方滑出保留最后的键；向上滑进球头区仍取消。
            if (y >= keybed.bay.maxY) return
            releaseStroke(stroke, commit = false)
            touchStrokes.remove(pointer)
            return
        }
        if (hit.first != stroke.slot && (!stroke.keyCommitted || stroke.slidable)) {
            // Retarget to neighbor key
            releaseStroke(stroke, commit = false, slidToLetter = typesLetter(key.id))
            if (key.id == FunctionKeyID.nextKeyboard) {
                touchStrokes.remove(pointer)
                return
            }
            val next = KeyStroke(hit.first, key.id)
            next.neighborID = hit.second
            next.lastCursorX = x
            next.lastCursorY = y
            next.lastCursorTime = time
            next.pressedAt = time
            touchStrokes[pointer] = next
            next.previews = true
            beginStroke(next)
            onPreviewsChanged?.invoke()
            next.pressedShift = stroke.pressedShift
            if (next.pressedShift && next.keyID == FunctionKeyID.shift) {
                next.keyCommitted = true
                next.holdsShift = true
                next.slidable = true
                onShiftHold?.invoke(true, false)
            }
        }
    }

    private fun touchEnded(pointer: Int, cancelled: Boolean) {
        val stroke = touchStrokes.remove(pointer) ?: return
        if (stroke.dragsTypeball) {
            stroke.dragsTypeball = false
            if (touchStrokes.values.none { it.dragsTypeball }) {
                // 正常松手停在手指对应的滑轨位置，取消才回控制器光标位置。
                val target = if (cancelled) caretFraction else displayedCaretFraction
                displayedCaretFraction = target
                selectric.followCaret(target, animated = true)
                if (selectric.isAnimating) startDisplayLink()
            }
        }
        val cursor = stroke.inCursorMode
        if (cursor) {
            stroke.inCursorMode = false
            if (!stroke.erases) onCursorMode?.invoke(false)
        }
        val slid = stroke.slideWords >= 0
        if (slid) onDeleteSlideEnd?.invoke(!cancelled)
        releaseStroke(stroke, commit = !cancelled && !cursor && !slid && !stroke.repeatFired)
    }

    // MARK: R63 删除模式

    /** 唯一的出口：玻璃窗边、计时器、按着的手指和控制器一起复原。 */
    override fun endErase() {
        eraseTapAt = null
        if (!isErasing) return
        isErasing = false
        timers.removeCallbacks(eraseIdle)
        // 还按着字球的手指到抬起前不再起作用。
        for (stroke in touchStrokes.values) {
            if (!stroke.erases) continue
            cancelTimers(stroke)
            stroke.inCursorMode = false
            if (stroke.dragsTypeball) {
                stroke.dragsTypeball = false
                displayedCaretFraction = caretFraction
                selectric.followCaret(caretFraction, animated = true)
                if (selectric.isAnimating) startDisplayLink()
            }
        }
        selectric.erasing = false
        onEraseMode?.invoke(false)
    }

    private fun ballStep(stroke: KeyStroke, steps: Int) {
        stroke.stepped = true
        (if (stroke.erases) onEraseStep else onCursorStep)?.invoke(steps)
    }

    /** 字球上的手指抬起（未作废）：单点备作第一下；删除模式里决定退出还是等 3 s。 */
    private fun ballLifted(stroke: KeyStroke, time: Long) {
        val tap = !stroke.stepped && time - stroke.pressedAt <= ERASE_TAP_DURATION
        if (!stroke.erases) {
            if (tap && touchStrokes.isEmpty() && inputModeStroke == null) eraseTapAt = time
            return
        }
        if (!isErasing) return
        if (stroke.stepped || (tap && !stroke.entersErase)) endErase()
        else timers.postDelayed(eraseIdle, eraseIdleDelay)
    }

    /** R29: true while this finger is selecting words; it then has no other use. */
    private fun slideDelete(stroke: KeyStroke, x: Float): Boolean {
        val entering = stroke.slideWords < 0
        if (entering && (!stroke.direct || stroke.keyID != FunctionKeyID.delete || stroke.repeatFired || stroke.keyCommitted)) return false
        val face = slotRect(stroke.slot) ?: return false
        val words = deleteSlideWords(face.minX - 8 - x)
        if (entering && words == 0) return false
        if (words != stroke.slideWords) {
            cancelTimers(stroke)
            stroke.slideWords = words
            onDeleteSlide?.invoke(words)
        }
        return true
    }

    private fun scheduleSymbol(stroke: KeyStroke, symbol: String) {
        stroke.holdSymbol = symbol
        val timer = Runnable {
            if (stroke.released) return@Runnable
            stroke.symbol = symbol
            onLongPress?.invoke()
            onPreviewsChanged?.invoke()
            if (!stroke.keyCommitted) {
                selectricElement.reach(symbol, mediaTime())
                selectricElement.preview(symbol, mediaTime())
                startDisplayLink()
            }
        }
        stroke.holdTimer = timer
        timers.postAtTime(timer, stroke.pressedAt + ViewConfiguration.getLongPressTimeout())
    }

    private fun fireStrike(stroke: KeyStroke, now: Double) {
        stroke.strikeFired = true
        // R69: a nine-key feeds like a printing key when it has a character on the ball.
        selectric.prepareFeed(stroke.ball?.toString() ?: stroke.keyID)
        onStrike?.invoke(stroke.keyID, stroke.isProgrammatic)
        if (stroke.ball != null) selectricElement.strike(at = now)
    }

    override fun performKeyHaptic() {
        performHapticFeedback(android.view.HapticFeedbackConstants.KEYBOARD_TAP)
    }

    private fun commitKey(stroke: KeyStroke) {
        stroke.keyCommitted = true
        stroke.reading?.let {
            it()
            return
        }
        if (stroke.showsOnBall) selectricElement.finishPreview(true, mediaTime())
        if (stroke.keyID == FunctionKeyID.`return`) {
            selectricElement.select(stroke.keyID, mediaTime())
        }
        stroke.symbol?.let {
            // The hold preview already targeted this symbol. Do not spin a second time.
            selectric.prepareFeed(it)
            selectricElement.strike(mediaTime())
            onKey?.invoke(it)
            return
        }
        if (isLetter(stroke.keyID)) onLetterContact?.invoke(stroke.keyID, stroke.neighborID)
        onKey?.invoke(stroke.keyID)
    }

    private fun pressShift(stroke: KeyStroke) {
        stroke.pressedShift = true
        stroke.holdsShift = true
        commitKey(stroke)
        onShiftHold?.invoke(true, false)
    }

    /**
     * Another key is going down: keys still under earlier fingers are typed first,
     * in press order (the order of [activeStrokes]). Their caps stay down.
     */
    private fun commitHeldStrokes(time: Long) {
        for (stroke in activeStrokes.toList()) {
            if (stroke.released || stroke.isProgrammatic) continue
            stroke.slidable = false
            if (stroke.slideWords >= 0) {
                // R29.7: a second finger drops the selection; this finger types nothing.
                stroke.slideWords = -1
                stroke.direct = false
                stroke.keyCommitted = true
                onDeleteSlideEnd?.invoke(false)
                continue
            }
            if (stroke.inCursorMode || stroke.repeatFired) continue
            cancelTimers(stroke)
            if (stroke.keyCommitted) continue
            if (!stroke.strikeFired) fireStrike(stroke, mediaTime())
            resolveHeldSymbol(stroke, time)
            if (stroke.keyID == FunctionKeyID.shift) pressShift(stroke) else commitKey(stroke)
        }
    }

    // UI stalls can deliver the timer before or after the actual lift. Use the
    // event timestamp in both directions, including a second finger committing us.
    private fun resolveHeldSymbol(stroke: KeyStroke, time: Long) {
        if (stroke.keyCommitted) return
        val held = stroke.holdSymbol ?: return
        val symbol = held.takeIf { time - stroke.pressedAt >= ViewConfiguration.getLongPressTimeout() }
        if (symbol == stroke.symbol) return
        stroke.symbol = symbol
        if (symbol != null) onLongPress?.invoke()
        if (symbol != null) selectricElement.reach(symbol, mediaTime())
        // R69: back to the stroke's character; a key without one gives the ball back.
        val shown = symbol ?: stroke.ball?.toString()
        if (shown != null) selectricElement.preview(shown, mediaTime(), 0.0) else selectricElement.finishPreview(false, mediaTime())
        onPreviewsChanged?.invoke()
    }

    private fun cancelTimers(stroke: KeyStroke) {
        stroke.repeatTimer?.let(timers::removeCallbacks)
        stroke.repeatTimer = null
        stroke.holdTimer?.let(timers::removeCallbacks)
        stroke.holdTimer = null
    }

    private fun releaseStroke(stroke: KeyStroke, commit: Boolean, slidToLetter: Boolean = false) {
        cancelTimers(stroke)
        stroke.released = true
        stroke.target = 0f
        onPreviewsChanged?.invoke()

        if (!commit && !stroke.keyCommitted && stroke.showsOnBall) {
            selectricElement.finishPreview(false, mediaTime())
        }
        if (commit) {
            // A tap shorter than one display interval still depresses the face.
            if (!stroke.strikeFired) {
                stroke.depth = 1f
                fireStrike(stroke, mediaTime())
            } else if (stroke.depth == 0f) {
                stroke.depth = 1f
            }
            if (!stroke.keyCommitted) commitKey(stroke)
        }
        if (stroke.holdsShift) {
            stroke.holdsShift = false
            if (activeStrokes.none { it.holdsShift }) onShiftHold?.invoke(false, slidToLetter)
        }
        startDisplayLink()
    }

    private fun scheduleDeleteRepeat(stroke: KeyStroke) {
        val repeat = object : Runnable {
            override fun run() {
                if (stroke.released) return
                stroke.repeatFired = true
                timers.postDelayed(this, DELETE_REPEAT_INTERVAL)
                onDeleteRepeat?.invoke()
            }
        }
        stroke.repeatTimer = repeat
        timers.postDelayed(repeat, DELETE_REPEAT_DELAY)
    }

    /** 手指越出滑轨端点并保持不动时，光标继续连步；方向切换重新计首次延迟，回到滑轨内即停。 */
    private fun updateOverdragRepeat(stroke: KeyStroke, direction: Int) {
        if (direction == stroke.overdragDirection) return
        stroke.holdTimer?.let(timers::removeCallbacks)
        stroke.holdTimer = null
        stroke.overdragDirection = direction
        if (direction == 0) return
        val repeat = object : Runnable {
            override fun run() {
                if (stroke.released || !stroke.inCursorMode || stroke.overdragDirection == 0) return
                ballStep(stroke, stroke.overdragDirection)
                // R63.4：删字用退格连删的节奏。
                timers.postDelayed(this, if (stroke.erases) DELETE_REPEAT_INTERVAL else OVERDRAG_REPEAT_INTERVAL)
            }
        }
        stroke.holdTimer = repeat
        timers.postDelayed(repeat, OVERDRAG_REPEAT_DELAY)
    }

    private fun scheduleCursorMode(stroke: KeyStroke) {
        val timer = Runnable {
            if (!stroke.released) {
                stroke.inCursorMode = true
                onCursorMode?.invoke(true)
            }
        }
        stroke.holdTimer = timer
        timers.postDelayed(timer, CURSOR_HOLD_DELAY)
    }

    private fun scheduleSwitch(stroke: KeyStroke) {
        val timer = Runnable {
            if (stroke.released) return@Runnable
            // Spent: no toggle on lift or on another finger, and no slide to another key.
            stroke.keyCommitted = true
            onLongPress?.invoke()
            onSwitchInputMethod?.invoke()
        }
        stroke.holdTimer = timer
        timers.postDelayed(timer, ViewConfiguration.getLongPressTimeout().toLong())
    }

    // Frame loop

    private fun startDisplayLink() {
        if (linked) return
        linked = true
        lastTick = mediaTime()
        Choreographer.getInstance().postFrameCallback(frame)
    }

    private fun stopDisplayLink() {
        linked = false
        Choreographer.getInstance().removeFrameCallback(frame)
    }

    private fun tick(now: Double) {
        if (!linked) return
        val dt = min(max(now - lastTick, 1.0 / 240.0), 1.0 / 20.0)
        lastTick = now

        val reduceMotion = reduceMotion
        val pressDur = if (reduceMotion) 0.02 else PRESS_DURATION
        val releaseDur = if (reduceMotion) 0.03 else RELEASE_DURATION

        // Callbacks below may add or remove strokes; iterate a snapshot, as Swift does.
        for (stroke in activeStrokes.toList()) {
            if (!reduceMotion) {
                if (stroke.released) {
                    // Slide-off and cancelled touches can return from part travel.
                    if (stroke.releaseOrigin == null) {
                        stroke.releaseOrigin = stroke.depth
                        stroke.travelProgress = 0.0
                    }
                    val duration = if (stroke.keyID == FunctionKeyID.`return`) 0.23 else RETURN_DURATION
                    stroke.travelProgress += dt * stroke.speed / duration
                    stroke.depth = (stroke.releaseOrigin ?: 0f) * SelectricMotion.release(stroke.travelProgress).toFloat()
                } else {
                    stroke.travelProgress = min(1.0, stroke.travelProgress + dt * stroke.speed / pressDur)
                    stroke.depth = SelectricMotion.ease(stroke.travelProgress).toFloat()
                }
            } else {
                val dur = (if (stroke.target > stroke.depth) pressDur else releaseDur) / stroke.speed
                val step = (dt / dur).toFloat()
                if (stroke.depth < stroke.target) stroke.depth = min(stroke.target, stroke.depth + step)
                else if (stroke.depth > stroke.target) stroke.depth = max(stroke.target, stroke.depth - step)
            }

            if (stroke.depth >= 0.96f && !stroke.strikeFired) {
                fireStrike(stroke, now)
                stroke.impact?.let {
                    stroke.impact = null
                    it()
                }
                if (stroke.isProgrammatic) {
                    stroke.released = true
                    stroke.target = 0f
                }
            }
        }

        val spring = !reduceMotion
        activeStrokes.removeAll {
            val done = it.released && if (spring) it.releaseOrigin != null && it.travelProgress >= 1 else it.depth <= 0.001f
            if (done) it.cap?.invoke(0f)
            done
        }
        // In press order, so a newer press of the same cap wins.
        for (s in activeStrokes) s.cap?.invoke(s.depth)

        val slotDepths = HashMap<Int, Float>()
        for (s in activeStrokes) slotDepths[s.slot] = max(slotDepths[s.slot] ?: s.depth, s.depth)
        selectric.render(slotDepths, now)
        if (touchPendingFirstFrame) {
            touchPendingFirstFrame = false
            KeyboardPerfTrace.mark(KeyboardPerfEvent.KEY_DOWN_FIRST_FRAME)
        }

        // Held keys stay at the lower stop. Release, repeat and caret events
        // wake the loop again when there is something to draw.
        val traveling = activeStrokes.any { it.released || it.depth < 1 }
        if (!traveling && !selectric.isAnimating) stopDisplayLink()
        else Choreographer.getInstance().let {
            it.removeFrameCallback(frame)
            it.postFrameCallback(frame)
        }
    }

    /** Holds keys at [depth] of their travel; for tests and screenshots. */
    internal fun renderDepths(depths: Map<Int, Float>) = selectric.render(depths, mediaTime())

    /** Depth of each live stroke by key ID; for tests. */
    internal val strokeDepths: List<Pair<String, Float>> get() = activeStrokes.map { it.keyID to it.depth }

    internal val strokeSlots: List<Int> get() = activeStrokes.map { it.slot }

    /** What the cap of [slot] is lettered with; for tests. */
    internal fun capLegend(slot: Int) = selectric.legend(slot)
    internal fun capLegendScale(slot: Int) = selectric.legendScale(slot)

    /** Frame of [slot] in this view, in pixels; for tests. */
    internal fun keyFrame(id: String): Rect? = flatKeys.indexOfFirst { it.id == id }.takeIf { it >= 0 }?.let(::pixelRect)

    private fun pixelRect(slot: Int): Rect? = slotRect(slot)?.let {
        Rect(
            floor(it.minX * density).toInt(), floor(it.minY * density).toInt(),
            (it.maxX * density).roundToInt(), (it.maxY * density).roundToInt()
        )
    }

    // Accessibility

    override fun dispatchHoverEvent(event: MotionEvent): Boolean =
        accessibility.dispatchHoverEvent(event) || super.dispatchHoverEvent(event)

    private inner class Keys : ExploreByTouchHelper(this@MechanicalKeyboardView) {
        private fun isKey(slot: Int): Boolean {
            val key = flatKeys.getOrNull(slot) ?: return false
            return key.id != FunctionKeyID.nextKeyboard && slotRect(slot)?.isEmpty == false
        }

        override fun getVirtualViewAt(x: Float, y: Float): Int =
            selectric.keybed.hit(LayoutPoint(x / density, y / density))?.takeIf(::isKey) ?: INVALID_ID

        override fun getVisibleVirtualViews(virtualViewIds: MutableList<Int>) {
            // Left to right, not slot order.
            for (slot in selectric.keybed.slotRanges.flatten()) if (isKey(slot)) virtualViewIds.add(slot)
        }

        @Suppress("DEPRECATION")
        override fun onPopulateNodeForVirtualView(virtualViewId: Int, node: AccessibilityNodeInfoCompat) {
            val key = flatKeys.getOrNull(virtualViewId)
            val rect = pixelRect(virtualViewId)
            if (key == null || rect == null || !isKey(virtualViewId)) {
                node.contentDescription = ""
                node.setBoundsInParent(Rect(0, 0, 1, 1))
                return
            }
            node.setBoundsInParent(rect)
            node.viewIdResourceName = "mechanical.key.${key.id}"
            node.contentDescription = when (key.id) {
                FunctionKeyID.delete -> context.getString(R.string.key_delete)
                FunctionKeyID.shift -> context.getString(R.string.key_shift)
                FunctionKeyID.space -> context.getString(R.string.key_space)
                FunctionKeyID.numbers -> context.getString(R.string.key_numbers)
                FunctionKeyID.letters -> context.getString(R.string.key_letters)
                FunctionKeyID.symbols -> context.getString(R.string.key_symbols)
                FunctionKeyID.nextKeyboard -> context.getString(R.string.key_next_keyboard)
                FunctionKeyID.language -> context.getString(R.string.key_language)
                FunctionKeyID.clear -> context.getString(R.string.key_clear)
                // R69：念键面（如 ABC）；'1' 的键面随组词变，给它一个固定的名字。
                NineKey.id('1') -> context.getString(R.string.key_nine_one)
                FunctionKeyID.`return` -> if (key.label == "⏎") context.getString(R.string.key_return) else key.label
                else -> key.label.ifEmpty { key.id }
            }
            node.className = "android.widget.Button"
            node.addAction(AccessibilityNodeInfoCompat.AccessibilityActionCompat.ACTION_CLICK)
            node.isClickable = true
            val symbol = if (holdsForSymbols) KeyboardLayout.holdSymbols(language)[key.id] else null
            if (symbol != null) {
                node.addAction(AccessibilityNodeInfoCompat.AccessibilityActionCompat(
                    AccessibilityNodeInfoCompat.ACTION_LONG_CLICK, context.getString(R.string.enter_symbol, symbol)
                ))
                node.isLongClickable = true
            }
            if (key.id == FunctionKeyID.space) {
                node.addAction(AccessibilityNodeInfoCompat.AccessibilityActionCompat(
                    R.id.cursor_left, context.getString(R.string.cursor_left)))
                node.addAction(AccessibilityNodeInfoCompat.AccessibilityActionCompat(
                    R.id.cursor_right, context.getString(R.string.cursor_right)))
            }
            if (key.id == FunctionKeyID.delete && !isSecureField) {
                node.addAction(AccessibilityNodeInfoCompat.AccessibilityActionCompat(
                    R.id.delete_word, context.getString(R.string.delete_word)))
            }
            if (key.id == FunctionKeyID.language && onSwitchInputMethod != null) {
                node.addAction(AccessibilityNodeInfoCompat.AccessibilityActionCompat(
                    AccessibilityNodeInfoCompat.ACTION_LONG_CLICK, context.getString(R.string.switch_input_method)
                ))
                node.isLongClickable = true
            }
            if (key.id == FunctionKeyID.language) {
                node.stateDescription = context.getString(if (language == InputLanguage.CHINESE) R.string.language_chinese else R.string.language_english)
            }
            if (key.id == FunctionKeyID.shift) {
                node.isSelected = shiftState != ShiftState.OFF
                node.stateDescription = when (shiftState) {
                    ShiftState.ONE_SHOT -> context.getString(R.string.shift_on)
                    ShiftState.LOCKED -> context.getString(R.string.shift_locked)
                    ShiftState.OFF -> null
                }
            }
        }

        override fun onPerformActionForVirtualView(virtualViewId: Int, action: Int, arguments: Bundle?): Boolean {
            val key = flatKeys.getOrNull(virtualViewId) ?: return false
            if (!isUserInteractionEnabled) return false
            if (key.id == FunctionKeyID.space && (action == R.id.cursor_left || action == R.id.cursor_right)) {
                onManualTouch?.invoke()
                onCursorMode?.invoke(true)
                onCursorStep?.invoke(if (action == R.id.cursor_left) -1 else 1)
                onCursorMode?.invoke(false)
                return true
            }
            if (key.id == FunctionKeyID.delete && action == R.id.delete_word && !isSecureField) {
                onManualTouch?.invoke()
                onDeleteSlide?.invoke(1)
                onDeleteSlideEnd?.invoke(true)
                return true
            }
            if (action == AccessibilityNodeInfoCompat.ACTION_LONG_CLICK && key.id == FunctionKeyID.language) {
                val switch = onSwitchInputMethod ?: return false
                switch()
                return true
            }
            val symbol = if (holdsForSymbols && action == AccessibilityNodeInfoCompat.ACTION_LONG_CLICK) KeyboardLayout.holdSymbols(language)[key.id] else null
            if (action != AccessibilityNodeInfoCompat.ACTION_CLICK && symbol == null) return false
            onManualTouch?.invoke()
            val stroke = KeyStroke(virtualViewId, key.id)
            stroke.pressedAt = android.os.SystemClock.uptimeMillis()
            beginStroke(stroke)
            stroke.symbol = symbol
            if (symbol != null) {
                selectricElement.reach(symbol, mediaTime())
                selectricElement.preview(symbol, mediaTime(), 0.0)
            }
            releaseStroke(stroke, commit = true)
            return true
        }
    }

    private companion object {
        const val PRESS_DURATION = 0.055
        const val RELEASE_DURATION = 0.075
        const val RETURN_DURATION = 0.166
        const val DELETE_REPEAT_DELAY = 420L
        const val DELETE_REPEAT_INTERVAL = 85L
        const val CURSOR_HOLD_DELAY = 340L
        const val CURSOR_STEP = 12f
        const val OVERDRAG_REPEAT_DELAY = 260L
        const val OVERDRAG_REPEAT_INTERVAL = 50L
        const val ERASE_TAP_DURATION = 250L
        const val ERASE_TAP_GAP = 300L
        const val ERASE_IDLE_DELAY = 3000L
        const val BALL_KEY = "typeballCursor"

        fun pageName(rows: List<KeyRow>) = when (rows.firstOrNull()?.firstOrNull()?.id) {
            // R69: the nine-key rows are the letters page.
            null, "q", NineKey.id('1') -> KeyboardPage.LETTERS
            "1" -> KeyboardPage.NUMBERS
            else -> KeyboardPage.SYMBOLS
        }

        fun wheelName(rows: List<KeyRow>): TypeWheel {
            val first = rows.firstOrNull()?.firstOrNull() ?: return TypeWheel.LETTERS
            return when (first.id) {
                "1" -> TypeWheel.NUMBERS
                "q" -> if (first.label == "Q") TypeWheel.LETTERS else TypeWheel.LOWERCASE
                NineKey.id('1') -> TypeWheel.NINE_KEY
                else -> TypeWheel.SYMBOLS
            }
        }
    }
}
