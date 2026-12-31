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
    private var pendingWheel: TypeWheel? = null
    private var ink = SelectricInk()
    // Only one manual stroke is uncommitted. A second finger commits the first.
    private var previousInk: SelectricInk? = null
    private val visibleInk get() = if (previousInk == null) inkAmount else 0f

    // start..stowed sinks to 1; stowed..rise holds and swaps; rise..end rises from upFrom to 0.
    private class Exchange(
        val start: Double, val stowed: Double, val rise: Double, val end: Double,
        val from: Float, val upFrom: Float, var swapped: Boolean,
    )

    private var exchange: Exchange? = null
    private var awaitingStrike = false
    private var hasSelection = true
    var dropDepth: Float = 0f
        private set

    private var yaw = 0f
    private var tilt = 0f
    private var initialYaw = 0f
    private var initialTilt = 0f
    private var destinationYaw = 0f
    private var destinationTilt = 0f
    private var startTime = 0.0
    private var travelTime = 0.0
    private var sameKeyKick = 0f

    private var strikeStart = 0.0
    private var strikeActive = false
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
        get() = if (strikeActive && strikeStrength == 1f) strikeStart + SelectricMotion.escapement else null
    private var cues = SelectricStrikeCues()
    private var strikeStrength = 1f

    val isAnimating: Boolean
        get() = exchange != null || pendingWheel != null || travelTime > 0 || strikeActive

    internal val currentWheel: TypeWheel get() = activeWheel
    internal val pendingExchangeWheel: TypeWheel? get() = pendingWheel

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
            override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) =
                renderer.attach(texture, width, height)
            override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) =
                renderer.resize(width, height)
            override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
                renderer.detach(texture) // released on the GL thread
                return false
            }
            override fun onSurfaceTextureUpdated(texture: SurfaceTexture) {}
        }
        addView(surface, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))

        installWheel(TypeWheel.LETTERS)
        applyTransforms()
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        preloadWheels()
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
        val target = pendingWheel ?: activeWheel
        if (wheel == target) return
        val now = mediaTime()
        advance(now)
        if (!animated || reduceMotion) {
            pendingWheel = wheel
            settle()
            return
        }
        if (wheel == activeWheel) {
            // 目标变回还没沉没/换上的球：取消换球，原地升回，不再多换一次。
            pendingWheel = null
            if (dropDepth > 0f || exchange != null) scheduleExchange(now, riseOnly = true) else applyTransforms()
            return
        }
        pendingWheel = wheel
        scheduleExchange(now, readyAt = exchangeReadyAt(now))
    }

    /** 刚选的或正敲的字要等色带离纸（击打开始后约 0.14 s）才允许旧球下沉。 */
    private fun exchangeReadyAt(now: Double): Double = when {
        strikeActive && strikeStrength == 1f -> maxOf(now, strikeStart + 0.14)
        awaitingStrike -> maxOf(now, startTime + travelTime - SelectricMotion.contact + 0.14)
        else -> now
    }

    private fun scheduleExchange(now: Double, budget: Double? = null, readyAt: Double = now, riseOnly: Boolean = false) {
        val from = dropDepth.coerceIn(0f, 1f)
        val down = if (riseOnly) 0.0 else 0.13 * (1 - from)
        val latch = if (riseOnly) 0.0 else 0.02
        val up = if (riseOnly) 0.16 * from else 0.16
        val total = down + latch + up
        if (total <= 0.0001 || (budget != null && budget <= 0)) {
            settle()
            return
        }
        val scale = budget?.let { minOf(1.0, it / total) } ?: 1.0
        val start = if (budget != null) now else maxOf(now, readyAt)
        val d = down * scale
        val l = latch * scale
        val u = up * scale
        exchange = Exchange(
            start = start, stowed = start + d, rise = start + d + l, end = start + d + l + u,
            from = from, upFrom = if (riseOnly) from else 1f, swapped = riseOnly || pendingWheel == null,
        )
    }

    private fun settle() {
        pendingWheel?.let {
            installWheel(it)
            pendingWheel = null
        }
        exchange = null
        dropDepth = 0f
        awaitingStrike = false
        applyTransforms()
    }

    private fun installWheel(wheel: TypeWheel) {
        activeWheel = wheel
        pose = pose.copy(wheel = wheel)
        val selected = ink.cell(wheel)
        val angles = selected ?: SelectricCharacterMap(wheel.home, wheel)
        // A strike still to come brings the ink itself.
        inkAmount = if (selected != null && !awaitingStrike && !inksOnArrival &&
            !(strikeActive && strikeStrength == 1f)
        ) 1f else 0f
        inksOnArrival = false
        if (angles != null) {
            yaw = angles.yaw
            tilt = angles.tilt
            highlight(angles, selected != null)
        }
        travelTime = 0.0
    }

    private fun highlight(cell: SelectricCharacterMap, inked: Boolean = true) {
        fallback.text = if (secure) "" else cell.glyph
        fallback.alpha = if (inked && previousInk == null) 1f else 0.25f
        pose = pose.copy(ink = visibleInk, slot = if (inked) cell.slot else -1)
        renderer.show(pose)
    }

    /** Turn immediately, but keep the old print until the finger chooses its final key. */
    fun preview(key: String, at: Double, duration: Double) {
        if (secure) return
        if (previousInk == null) previousInk = ink
        ink = SelectricInk()
        if (!select(key, at, duration)) showRestingDie(at)
    }

    fun finishPreview(commit: Boolean, at: Double) {
        val previous = previousInk ?: return
        previousInk = null
        if (commit) {
            fallback.alpha = if (pose.slot >= 0) 1f else 0.25f
            applyTransforms()
        } else {
            ink = previous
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
        hasSelection = restored != null
        awaitingStrike = false
        val duration = if (reduceMotion) 0.0 else 0.086
        val deferred = aim(target, restored != null, at, duration)
        if (restored != null && !deferred && duration > 0) inksOnArrival = true
    }

    /** 返回当前（或正在换去的）字球是否有这个字。 */
    fun select(key: String, at: Double, duration: Double): Boolean {
        val wheel = pendingWheel ?: activeWheel
        if (key == FunctionKeyID.`return`) {
            ink = SelectricInk()
            awaitingStrike = false
            hasSelection = true
            SelectricCharacterMap(wheel.home, wheel)?.let {
                aim(it, inked = false, now = at, duration = duration * 2.6)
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
        awaitingStrike = duration > 0
        aim(angles, inked = true, now = at, duration = duration, audible = true)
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
        if (deferred) {
            // 换球装上目标字模时恢复的字直接是亮的；不在旧球上再做短冲程，也不留到达标记。
            strikeActive = false
            strikeDepth = 0f
            ribbonLift = 0f
            inksOnArrival = false
            return
        }
        inksOnArrival = restored != null && inkAmount < 1f
        if (!reduced) {
            // A short take-up impulse, with no second print action.
            strikeStart = at
            strikeStrength = 0.44f
            strikeActive = true
        }
    }

    /** 返回 true 表示这次瞄准被并入进行中的换球（换球装上时再对准）。 */
    private fun aim(
        angles: SelectricCharacterMap, inked: Boolean, now: Double, duration: Double, audible: Boolean = false,
    ): Boolean {
        advance(now)
        inksOnArrival = false
        exchange?.let {
            if (duration <= 0) settle()
            else if (now + duration < it.end || it.start > now) {
                scheduleExchange(now, budget = duration, riseOnly = it.swapped || pendingWheel == null)
            }
            if (pendingWheel != null) {
                // 新球在沉到底时按 ink 里的选中字装好；awaitingStrike 由调用方按是否有击打设置。
                startTime = now
                travelTime = 0.0
                return true
            }
        }
        strikeActive = false
        strikeDepth = 0f
        ribbonLift = 0f
        // The same die struck again stays lit; without a turn it is lit at once.
        val held = angles.slot == pose.slot && inkAmount == 1f
        inkAmount = if (inked && (held || duration <= 0)) 1f else 0f
        inksOnArrival = false
        highlight(angles, inked)
        initialYaw = yaw
        initialTilt = tilt
        // Shortest angular path within ±π
        val delta = angles.yaw - yaw
        val wrapped = atan2(sin(delta), cos(delta))
        destinationYaw = yaw + wrapped
        destinationTilt = angles.tilt
        val turn = SelectricSound.rotation(wrapped, destinationTilt - initialTilt)
        sameKeyKick = if (turn == null) 0.16f else 0f
        if (audible && duration > 0 && turn != null) onSound?.invoke(turn)
        // Allow the selector to pass its detent slightly, then settle at impact.
        travelTime = duration
        startTime = now
        if (duration == 0.0) {
            if (inked) inkAmount = 1f
            highlight(angles, inked)
            yaw = destinationYaw
            tilt = destinationTilt
            applyTransforms()
        }
        return false
    }

    fun strike(at: Double) {
        if (reduceMotion || !hasSelection) return
        // Input stays immediate. The die must be aligned at contact.
        val alignment = startTime + travelTime
        strikeStrength = 1f
        // 尚未开始下沉的换球是在等这颗字敲完，不能把它的 end 当作击打的等待屏障。
        val barrier = exchange?.takeIf { it.swapped || at >= it.start }?.end ?: at
        strikeStart = max(at, max(alignment, barrier) - SelectricMotion.contact)
        cues = SelectricStrikeCues()
        strikeActive = true
        awaitingStrike = false
        strikeDepth = 0f
        ribbonLift = 0f
        // 正在等这颗字色带离纸才开始下沉的换球，以真实击打时间重排起点。
        exchange?.let { current ->
            if (!current.swapped && pendingWheel != null && current.start > at) {
                scheduleExchange(now = at, readyAt = strikeStart + 0.14)
            }
        }
    }

    fun advance(to: Double) {
        var needsRender = false
        exchange?.let { current ->
            if (!current.swapped && to < current.stowed) {
                val span = (current.stowed - current.start).coerceAtLeast(0.0001)
                val u = ((to - current.start) / span).coerceIn(0.0, 1.0).toFloat()
                // 先慢后快：平方缓入。
                dropDepth = current.from + (1f - current.from) * (u * u)
            } else {
                if (!current.swapped) {
                    current.swapped = true
                    pendingWheel?.let { installWheel(it) }
                    pendingWheel = null
                }
                if (to >= current.end) {
                    exchange = null
                    dropDepth = 0f
                } else {
                    val span = (current.end - current.rise).coerceAtLeast(0.0001)
                    val t = ((to - current.rise) / span).coerceIn(0.0, 1.0)
                    // 先快后慢：剩余行程 (1-u)^2，从 upFrom 单调降到 0。
                    dropDepth = current.upFrom * ((1.0 - t) * (1.0 - t)).toFloat()
                }
            }
            needsRender = true
        }

        if (strikeActive) {
            val elapsed = to - strikeStart
            val printing = strikeStrength == 1f
            if (printing) cues.advance(elapsed)?.let { onSound?.invoke(it) }
            strikeDepth = strikeStrength * SelectricMotion.strike(elapsed).toFloat()
            ribbonLift = if (printing) SelectricMotion.ribbon(elapsed).toFloat() else 0f
            if (printing && hasSelection) inkAmount = max(inkAmount, SelectricMotion.ink(elapsed).toFloat())
            if (elapsed >= 0.212) strikeActive = false
            needsRender = true
        }

        if (travelTime > 0) {
            val t = min(1.0, max(0.0, (to - startTime) / travelTime)).toFloat()
            val k = SelectricMotion.turn(t.toDouble()).toFloat()
            val kick = sameKeyKick * sin(PI.toFloat() * t) * (1 - t)
            yaw = initialYaw + (destinationYaw - initialYaw) * k + kick
            tilt = initialTilt + (destinationTilt - initialTilt) * k
            if (t >= 1) {
                travelTime = 0.0
                sameKeyKick = 0f
                if (inksOnArrival) inkAmount = 1f
                inksOnArrival = false
            }
            needsRender = true
        }

        if (needsRender) applyTransforms()
    }

    private fun applyTransforms() {
        // Orthographic projection needs a visible lift towards the ribbon at impact.
        // Drop straight down by 2.25 scene units: the element view's bottom is the bay window's bottom,
        // so the sunk ball is clipped by the view itself, never over the key caps.
        val offsetY = strikeDepth * 0.048f + ribbonLift * 0.038f - dropDepth * 2.25f
        val offsetZ = -strikeDepth * 0.207f
        val nod = 0.089f * strikeDepth
        pose = pose.copy(
            wheel = activeWheel, spin = yaw, pitch = tilt - nod, offsetY = offsetY, offsetZ = offsetZ,
            ink = visibleInk, lens = showsLoupe,
        )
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
