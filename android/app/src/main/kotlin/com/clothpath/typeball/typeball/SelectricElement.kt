package com.clothpath.typeball.typeball

import android.content.Context
import android.graphics.Color
import android.graphics.SurfaceTexture
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.icu.text.AlphabeticIndex
import android.icu.util.ULocale
import android.util.TypedValue
import android.view.Gravity
import android.view.TextureView
import android.widget.FrameLayout
import android.widget.TextView
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.SelectricCharacterMap
import com.clothpath.typeball.core.SelectricInk
import com.clothpath.typeball.core.SelectricMotion
import com.clothpath.typeball.core.SelectricSound
import com.clothpath.typeball.core.SelectricStrikeCues
import com.clothpath.typeball.core.TypeWheel
import com.clothpath.typeball.keyboard.Art
import com.clothpath.typeball.keyboard.mediaTime
import com.clothpath.typeball.keyboard.reduceMotion
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Rotating type element. A view-space nickel finish lights the raised type and
 * machined panels independently of the sphere's position on the shaft.
 *
 * Times are seconds on the `System.nanoTime()` clock (the Choreographer's).
 */
class SelectricElement(context: Context, art: String = Art.DIRECTORY) : FrameLayout(context) {
    private val fallback = TextView(context)
    private val surface = TextureView(context)
    internal val renderer = TypeballRenderer(context.assets, art) { post(::showFallback) }

    internal var showsLoupe = true
        set(value) {
            if (field == value) return
            field = value
            applyTransforms()
        }

    // The lens is part of the glass and stays. A password is safe because no die is selected:
    // the ball stays parked, and parks again on leaving the field.
    internal var secure = false
        set(value) {
            if (field == value) return
            field = value
            previousInk = null
            select(FunctionKeyID.`return`, mediaTime(), 0.0)
        }

    private var activeWheel = TypeWheel.LETTERS
    /** What the keyboard's rows ask for; a held symbol may show another wheel for a while. */
    private var pageWheel = TypeWheel.LETTERS
    /** The wheel waiting to come in: for the ribbon to clear, or for an exchange to finish. */
    private var pendingWheel: TypeWheel? = null
    private var readyAt = 0.0
    /** The selection was made for [pendingWheel], so its strike lands when that wheel has arrived. */
    private var pendingSelected = false
    private var ink = SelectricInk()
    // Only one manual stroke is uncommitted. A second finger commits the first.
    private var previousInk: SelectricInk? = null
    private val visibleInk get() = if (previousInk == null) inkAmount else 0f

    /**
     * R58: the live ball and [other] pass end to end. The progress runs from [from] in
     * [direction]: up, the live ball comes in from the top; down, it returns from below.
     */
    private class Exchange(val other: TypeballFrame, val from: Double, val direction: Int, val start: Double) {
        fun progress(at: Double) =
            (from + direction * (at - start) / SelectricMotion.exchangeDuration).coerceIn(0.0, 1.0)
        val end = start + (if (direction > 0) 1 - from else from) * SelectricMotion.exchangeDuration
    }

    private var exchange: Exchange? = null
    private var exchangeProgress = 0.0
    private var awaitingStrike = false
    private var hasSelection = true

    private var yaw = 0f
    private var tilt = 0f
    private var initialYaw = 0f
    private var initialTilt = 0f
    private var destinationYaw = 0f
    private var destinationTilt = 0f
    private var carryYaw = 0f
    private var carryTilt = 0f
    private var startTime = 0.0
    private var travelTime = 0.0
    private var sameKeyKick = 0f

    /** A strike runs out even when the ball turns elsewhere; [inks] while its die is still selected. */
    private class Strike(val start: Double, val strength: Float, var inks: Boolean) {
        val cues = SelectricStrikeCues()
        val printing get() = strength == 1f
    }

    private val strikes = mutableListOf<Strike>()
    /** How strongly the selected die is lit. It stays until another die is selected (R23). */
    private var inkAmount = 0f
    /** Backspace prints nothing: the restored character lights when the ball has aimed. */
    private var inksOnArrival = false
    var strikeDepth: Float = 0f
        private set
    var ribbonLift: Float = 0f
        private set
    var onSound: ((SelectricSound) -> Unit)? = null
    val escapementTime: Double?
        get() = strikes.lastOrNull { it.printing }?.let { it.start + SelectricMotion.escapement }

    val isAnimating: Boolean
        get() = exchange != null || pendingWheel != null || travelTime > 0 || strikes.isNotEmpty()

    internal val currentWheel: TypeWheel get() = activeWheel
    internal val pendingExchangeWheel: TypeWheel? get() = pendingWheel
    internal val isExchanging: Boolean get() = exchange != null

    // What the renderer draws: the equivalent of the SceneKit node transforms and material values.
    private var pose = TypeballFrame(TypeWheel.LETTERS, 0f, 0f, 0f, 0f, 0f, -1)

    /** The frame last sent to the renderer; for tests. */
    internal val shownFrame get() = pose

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        fallback.visibility = GONE
        fallback.background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.rgb(204, 204, 204))
        }
        fallback.setTextColor(Color.BLACK)
        fallback.gravity = Gravity.CENTER
        fallback.typeface = Typeface.DEFAULT_BOLD
        fallback.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 18f)
        addView(fallback)

        surface.isOpaque = false
        surface.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) {
                renderer.attach(texture, width, height)
                preloadWheels() // after the first frame: all four would hold it up
            }
            override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) =
                renderer.resize(width, height)
            override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
                renderer.detach(texture) // released on the GL thread
                return false
            }
            override fun onSurfaceTextureUpdated(texture: SurfaceTexture) {}
        }
        addView(surface, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))

        installWheel(TypeWheel.LETTERS, 0.0)
        applyTransforms()
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        renderer.preload(listOf(activeWheel))
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)
        val side = MeasureSpec.makeMeasureSpec((min(measuredWidth, measuredHeight) * 0.9f).toInt(), MeasureSpec.EXACTLY)
        fallback.measure(side, side)
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        super.onLayout(changed, left, top, right, bottom)
        val x = (right - left - fallback.measuredWidth) / 2
        val y = (bottom - top - fallback.measuredHeight) / 2
        fallback.layout(x, y, x + fallback.measuredWidth, y + fallback.measuredHeight)
    }

    private fun showFallback() {
        surface.visibility = GONE
        fallback.visibility = VISIBLE
    }

    // Wheel switching and key selection

    fun preloadWheels() {
        renderer.preload(preloadWheelsOrder)
    }

    fun setWheel(wheel: TypeWheel, animated: Boolean) {
        // The same rows again must not take back a wheel a held symbol brought in.
        if (animated && wheel == pageWheel) return
        pageWheel = wheel
        val now = mediaTime()
        advance(now)
        if (animated) {
            change(wheel, now)
        } else if (wheel != activeWheel || pendingWheel != null || exchange != null) {
            pendingWheel = wheel
            settle()
        }
    }

    /** Bring [wheel] into the window. The latest request wins. */
    private fun change(wheel: TypeWheel, now: Double) {
        if (wheel == (pendingWheel ?: activeWheel)) return
        pendingSelected = false
        if (reduceMotion) {
            pendingWheel = wheel
            settle()
            return
        }
        if (wheel == activeWheel) {
            pendingWheel = null
            return
        }
        readyAt = exchangeReadyAt(now)
        val current = exchange
        if (current != null && wheel == current.other.wheel && readyAt <= now) {
            // Back to the ball that is leaving: run backwards from where the pair is.
            pendingWheel = null
            val progress = current.progress(now)
            exchange = Exchange(snapshot(), progress, -current.direction, now)
            exchangeProgress = progress
            installWheel(wheel, now, current.other)
            applyTransforms()
        } else {
            pendingWheel = wheel
            advance(now)
        }
    }

    /** 刚选的或正敲的字要等色带离纸才允许旧球离开。 */
    private fun exchangeReadyAt(now: Double): Double {
        var ready = now
        for (strike in strikes) if (strike.printing) ready = max(ready, strike.start + SelectricMotion.clear)
        if (awaitingStrike) ready = max(ready, startTime + travelTime - SelectricMotion.contact + SelectricMotion.clear)
        return ready
    }

    private fun settle() {
        pendingWheel?.let { if (it != activeWheel) installWheel(it, mediaTime()) }
        pendingWheel = null
        exchange = null
        awaitingStrike = false
        applyTransforms()
    }

    private fun snapshot() = pose.copy(
        wheel = activeWheel, spin = yaw, pitch = tilt, ink = visibleInk, leaving = null,
    )

    /** [from] is the pose of a ball that returns: it turns to its die from there. */
    private fun installWheel(wheel: TypeWheel, now: Double, from: TypeballFrame? = null) {
        activeWheel = wheel
        pose = pose.copy(wheel = wheel)
        // Strikes already under way were on the other ball.
        for (strike in strikes) if (strike.start <= now) strike.inks = false
        val selected = ink.cell(wheel)
        val angles = selected ?: SelectricCharacterMap(wheel.home, wheel)
        val lit = ink.lit(wheel)
        // A strike still to come brings the ink itself.
        inkAmount = if (lit && !awaitingStrike && !inksOnArrival &&
            strikes.none { it.inks && it.printing }
        ) 1f else 0f
        inksOnArrival = false
        travelTime = 0.0
        sameKeyKick = 0f
        if (angles == null) return
        yaw = angles.yaw
        tilt = angles.tilt
        highlight(angles, lit)
        if (from != null) {
            yaw = from.spin
            tilt = from.pitch
            turnTo(angles, now, SelectricMotion.turnDuration(travel(angles)), 0f, 0f)
        }
    }

    private fun highlight(cell: SelectricCharacterMap, inked: Boolean = true) {
        fallback.text = if (secure) "" else cell.glyph
        fallback.alpha = if (inked && previousInk == null) 1f else 0.25f
        pose = pose.copy(ink = visibleInk, slot = if (inked) cell.slot else -1)
    }

    /**
     * R56: a held symbol brings in the wheel that carries it. A character on no wheel
     * leaves the ball as it is.
     */
    fun reach(key: String, at: Double) {
        if (secure) return
        val wheels = listOf(pageWheel, pendingWheel ?: activeWheel) + preloadWheelsOrder
        val wheel = wheels.firstOrNull { ink.find(key, it) != null } ?: return
        if (wheel == (pendingWheel ?: activeWheel)) return
        awaitingStrike = false
        advance(at)
        change(wheel, at)
    }

    /** Turn immediately, but keep the old print until the finger chooses its final key. */
    fun preview(key: String, at: Double, duration: Double? = null, speed: Double = 1.0) {
        if (secure) return
        if (previousInk == null) previousInk = ink
        ink = SelectricInk()
        if (!select(key, at, duration, speed)) {
            inkAmount = 0f
            pose = pose.copy(slot = -1)
            applyTransforms()
        }
    }

    fun finishPreview(commit: Boolean, at: Double) {
        val previous = previousInk ?: return
        previousInk = null
        if (commit) {
            fallback.alpha = if (pose.slot >= 0) 1f else 0.25f
            applyTransforms()
        } else {
            ink = previous
            awaitingStrike = false
            advance(at)
            change(pageWheel, at)
            showRestingDie(at)
        }
    }

    fun clearPrintedDie(at: Double) {
        previousInk = null
        ink = SelectricInk()
        showRestingDie(at)
    }

    /** R49 移动光标：不敲击，静默转到光标前字符并点亮。 */
    fun showCursorCharacter(context: String?, at: Double) {
        previousInk = null
        ink = SelectricInk()
        if (!secure) ink.point(context, pendingWheel ?: activeWheel, PinyinInitial::of)
        showRestingDie(at)
    }

    private fun showRestingDie(at: Double) {
        val wheel = pendingWheel ?: activeWheel
        val restored = ink.cell(wheel)
        val target = restored ?: SelectricCharacterMap(wheel.home, wheel) ?: return
        val lit = ink.lit(wheel)
        hasSelection = lit
        awaitingStrike = false
        val duration = if (reduceMotion) 0.0 else 0.086
        val deferred = aim(target, lit, at, duration)
        if (lit && !deferred && duration > 0) inksOnArrival = true
    }

    /**
     * 返回当前（或正在换去的）字球是否有这个字。[duration] 不给就按转角算（R55），
     * [speed] 是连打加速。
     */
    fun select(key: String, at: Double, duration: Double? = null, speed: Double = 1.0): Boolean {
        val home = key == FunctionKeyID.`return`
        // The next letter brings back the page's wheel after a held symbol.
        if (!home && !secure && ink.find(key, pageWheel) != null) {
            advance(at)
            change(pageWheel, at)
        }
        val wheel = pendingWheel ?: activeWheel
        if (home) {
            ink = SelectricInk()
            awaitingStrike = false
            hasSelection = true
            SelectricCharacterMap(wheel.home, wheel)?.let {
                aim(it, inked = false, now = at, duration = duration, speed = speed, stretch = 2.6)
            }
            return false
        }
        if (secure) {
            hasSelection = false
            return false
        }
        val angles = ink.select(key, wheel)
        hasSelection = angles != null
        if (angles == null) return false
        awaitingStrike = duration != 0.0 && !reduceMotion
        aim(angles, inked = true, now = at, duration = duration, speed = speed, audible = true)
        return true
    }

    fun backspace(context: String?, at: Double) {
        val wheel = pendingWheel ?: activeWheel
        onSound?.invoke(SelectricSound.REVERSE)
        val restored = ink.restore(if (secure) null else context, wheel)
        awaitingStrike = false
        hasSelection = true
        val angles = restored ?: SelectricCharacterMap(wheel.home, wheel) ?: return
        val reduced = reduceMotion
        val deferred = aim(angles, inked = restored != null, now = at, duration = if (reduced) 0.0 else 0.086)
        // 换球装上目标字模时恢复的字直接是亮的；不在旧球上再做短冲程，也不留到达标记。
        if (deferred) return
        inksOnArrival = restored != null && inkAmount < 1f
        // A short take-up impulse, with no second print action.
        if (!reduced) strikes.add(Strike(at, 0.44f, inks = false))
    }

    /** Shortest turn to [angles] from where the ball is, in radians. */
    private fun travel(angles: SelectricCharacterMap): Double {
        val delta = angles.yaw - yaw
        return hypot(atan2(sin(delta), cos(delta)), angles.tilt - tilt).toDouble()
    }

    /** 返回 true 表示这次瞄准被并入等待中的换球（换球装上时再对准）。 */
    private fun aim(
        angles: SelectricCharacterMap, inked: Boolean, now: Double, duration: Double?,
        speed: Double = 1.0, stretch: Double = 1.0, audible: Boolean = false,
    ): Boolean {
        advance(now)
        inksOnArrival = false
        if (pendingWheel != null) {
            // 新球换上时按 ink 里的选中字装好；awaitingStrike 由调用方按是否有击打设置。
            pendingSelected = true
            startTime = now
            travelTime = 0.0
            return true
        }
        val time = duration?.let { it * stretch }
            ?: if (reduceMotion) 0.0 else SelectricMotion.turnDuration(travel(angles)) * stretch / speed
        // The same die struck again stays lit; without a turn it is lit at once.
        val held = angles.slot == pose.slot && inkAmount == 1f
        if (!inked || angles.slot != pose.slot) for (strike in strikes) strike.inks = false
        inkAmount = if (inked && (held || time <= 0)) 1f else 0f
        highlight(angles, inked)
        // An interrupted turn goes on with its angular velocity.
        var yawRate = 0.0
        var tiltRate = 0.0
        if (travelTime > 0) {
            val t = ((now - startTime) / travelTime).coerceIn(0.0, 1.0)
            yawRate = SelectricMotion.carriedTurnRate(initialYaw.toDouble(), destinationYaw.toDouble(), carryYaw.toDouble(), t) +
                sameKeyKick * (PI * cos(PI * t) * (1 - t) - sin(PI * t))
            tiltRate = SelectricMotion.carriedTurnRate(initialTilt.toDouble(), destinationTilt.toDouble(), carryTilt.toDouble(), t)
            yawRate /= travelTime
            tiltRate /= travelTime
        }
        turnTo(angles, now, time, (yawRate * time).toFloat(), (tiltRate * time).toFloat())
        val turn = SelectricSound.rotation(destinationYaw - initialYaw, destinationTilt - initialTilt)
        sameKeyKick = if (turn == null) 0.16f else 0f
        if (audible && time > 0 && turn != null) onSound?.invoke(turn)
        if (time <= 0) {
            yaw = destinationYaw
            tilt = destinationTilt
        }
        applyTransforms()
        return false
    }

    private fun turnTo(angles: SelectricCharacterMap, now: Double, duration: Double, yawCarry: Float, tiltCarry: Float) {
        initialYaw = yaw
        initialTilt = tilt
        // Shortest angular path within ±π
        val delta = angles.yaw - yaw
        destinationYaw = yaw + atan2(sin(delta), cos(delta))
        destinationTilt = angles.tilt
        carryYaw = yawCarry
        carryTilt = tiltCarry
        travelTime = duration
        startTime = now
    }

    fun strike(at: Double) {
        if (reduceMotion || !hasSelection) return
        // Input stays immediate. The die must be aligned at contact.
        val arrival = exchange?.end
        val barrier = if (pendingWheel != null && pendingSelected) {
            max(readyAt, arrival ?: readyAt) + SelectricMotion.exchangeDuration
        } else {
            arrival ?: at
        }
        val start = max(at, max(startTime + travelTime, barrier) - SelectricMotion.contact)
        // The same print asked for again before it landed replaces itself.
        strikes.removeAll { it.inks && it.printing && it.start + SelectricMotion.contact > at }
        strikes.add(Strike(start, 1f, inks = true))
        awaitingStrike = false
        // 等这颗字敲完才换球：以真实击打时间重排。
        if (pendingWheel != null && !pendingSelected) readyAt = max(readyAt, start + SelectricMotion.clear)
    }

    fun advance(to: Double) {
        var needsRender = false

        if (strikes.isNotEmpty()) {
            var up = 0f
            var down = 0f
            var lift = 0f
            for (strike in strikes) {
                val elapsed = to - strike.start
                if (strike.printing) {
                    strike.cues.advance(elapsed)?.let { onSound?.invoke(it) }
                    lift = max(lift, SelectricMotion.ribbon(elapsed).toFloat())
                    if (strike.inks && hasSelection) inkAmount = max(inkAmount, SelectricMotion.ink(elapsed).toFloat())
                }
                val depth = strike.strength * SelectricMotion.strike(elapsed).toFloat()
                up = max(up, depth)
                down = min(down, depth)
            }
            strikes.removeAll { to - it.start >= SelectricMotion.end }
            strikeDepth = if (strikes.isEmpty()) 0f else up + down
            ribbonLift = if (strikes.isEmpty()) 0f else lift
            needsRender = true
        }

        if (travelTime > 0) {
            val t = min(1.0, max(0.0, (to - startTime) / travelTime))
            val kick = sameKeyKick * (sin(PI * t) * (1 - t)).toFloat()
            yaw = SelectricMotion.carriedTurn(initialYaw.toDouble(), destinationYaw.toDouble(), carryYaw.toDouble(), t).toFloat() + kick
            tilt = SelectricMotion.carriedTurn(initialTilt.toDouble(), destinationTilt.toDouble(), carryTilt.toDouble(), t).toFloat()
            if (t >= 1) {
                travelTime = 0.0
                sameKeyKick = 0f
                if (inksOnArrival) inkAmount = 1f
                inksOnArrival = false
            }
            needsRender = true
        }

        // A late frame may finish one exchange and be well into the next.
        while (true) {
            val current = exchange
            if (current != null) {
                exchangeProgress = current.progress(to)
                needsRender = true
                if (to < current.end) break
                exchange = null
                readyAt = max(readyAt, current.end)
            }
            val next = pendingWheel
            if (next == null || to < readyAt) break
            val leaving = snapshot()
            pendingWheel = null
            installWheel(next, readyAt)
            exchange = Exchange(leaving, 0.0, 1, readyAt)
            exchangeProgress = 0.0
            needsRender = true
        }

        if (needsRender) applyTransforms()
    }

    private fun applyTransforms() {
        // Orthographic projection needs a visible lift towards the ribbon at impact.
        val offsetY = strikeDepth * 0.048f + ribbonLift * 0.038f
        val offsetZ = -strikeDepth * 0.207f
        val nod = 0.089f * strikeDepth
        val scale = 1 + 0.05f * max(0f, strikeDepth)
        var live = pose.copy(
            wheel = activeWheel, spin = yaw, pitch = tilt - nod, offsetY = offsetY, offsetZ = offsetZ,
            ink = visibleInk, lens = showsLoupe, scale = scale, leaving = null,
        )
        exchange?.let {
            // The ball's radius is one scene unit. The element view's edges clip both balls.
            val spacing = SelectricMotion.exchangeSpacing
            val moved = SelectricMotion.exchange(exchangeProgress) * spacing
            val upper = (moved - spacing).toFloat()
            val lower = moved.toFloat()
            live = live.copy(
                offsetY = offsetY - if (it.direction > 0) upper else lower,
                leaving = it.other.copy(
                    offsetY = offsetY - if (it.direction > 0) lower else upper,
                    offsetZ = offsetZ, lens = showsLoupe, scale = scale,
                ),
            )
        }
        pose = live
        renderer.show(pose)
    }

    companion object {
        /** 预载顺序：先大小写，再数字与符号。 */
        internal val preloadWheelsOrder = listOf(
            TypeWheel.LETTERS, TypeWheel.LOWERCASE, TypeWheel.NUMBERS, TypeWheel.SYMBOLS,
        )
    }
}

/** R49 汉字的拼音首字母：用系统 ICU 的拼音分桶，不带字典。索引第一次用到时才建。 */
internal object PinyinInitial {
    private val index by lazy { AlphabeticIndex<Any>(ULocale("zh@collation=pinyin")).buildImmutableIndex() }

    fun of(point: Int): Char? {
        if (!Character.isIdeographic(point)) return null
        val label = index.getBucket(index.getBucketIndex(String(Character.toChars(point)))).label
        return label.singleOrNull()?.takeIf { it in 'A'..'Z' }
    }
}
