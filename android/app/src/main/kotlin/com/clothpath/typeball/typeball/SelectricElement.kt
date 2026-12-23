package com.clothpath.typeball.typeball

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Color
import android.graphics.SurfaceTexture
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.util.TypedValue
import android.view.Gravity
import android.view.TextureView
import android.widget.FrameLayout
import android.widget.TextView
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.KeyboardPage
import com.clothpath.typeball.core.SelectricCharacterMap
import com.clothpath.typeball.core.SelectricInk
import com.clothpath.typeball.core.SelectricMotion
import com.clothpath.typeball.core.SelectricSound
import com.clothpath.typeball.core.SelectricStrikeCues
import com.clothpath.typeball.data.TypewriterSkin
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
class SelectricElement(context: Context, skin: TypewriterSkin) : FrameLayout(context) {
    private val fallback = TextView(context)
    private val surface = TextureView(context)
    internal val renderer = TypeballRenderer(context.assets, skin) { post(::showFallback) }

    private var activePage = KeyboardPage.LETTERS
    private var pendingPage: KeyboardPage? = null
    private var ink = SelectricInk()

    private class Exchange(
        val start: Double, val stowed: Double, val rise: Double, val end: Double,
        val from: Float, val retract: Boolean,
    )

    private var exchange: Exchange? = null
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
    /** Blackness of the selected die. It stays until another die is selected (R23). */
    private var inkAmount = 0f
    /** Backspace prints nothing: the restored character blackens when the ball has aimed. */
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

    val isAnimating: Boolean get() = exchange != null || travelTime > 0 || strikeActive

    // What the renderer draws: the equivalent of the SceneKit node transforms and material values.
    private var pose = TypeballFrame(KeyboardPage.LETTERS, 0f, 0f, 0f, 0f, 0f, -1)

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

        installPage(KeyboardPage.LETTERS)
        applyTransforms()
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)
        fallback.measure(
            MeasureSpec.makeMeasureSpec((measuredWidth * 0.9f).toInt(), MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec((measuredHeight * 0.9f).toInt(), MeasureSpec.EXACTLY),
        )
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        super.onLayout(changed, left, top, right, bottom)
        val x = ((right - left) * 0.05f).toInt()
        val y = ((bottom - top) * 0.05f).toInt()
        fallback.layout(x, y, x + fallback.measuredWidth, y + fallback.measuredHeight)
    }

    private fun showFallback() {
        surface.visibility = GONE
        fallback.visibility = VISIBLE
    }

    // Page switching and key selection

    fun setPage(page: KeyboardPage, animated: Boolean) {
        val target = pendingPage ?: activePage
        if (page == target) return
        val now = now()
        advance(now)
        strikeActive = false
        strikeDepth = 0f
        ribbonLift = 0f
        inkAmount = 0f
        pendingPage = page
        if (!animated) settle() else scheduleExchange(now)
    }

    private fun scheduleExchange(now: Double, budget: Double? = null) {
        val retract = pendingPage != null
        val down = if (retract) 0.11 * (1 - min(1f, max(0f, dropDepth))) else 0.0
        val latch = if (retract) 0.02 else 0.0
        val up = 0.13 * (if (retract) 1.0 else max(0f, dropDepth).toDouble())
        val total = down + latch + up
        if (total <= 0) {
            settle()
            return
        }
        val speed = min(1.0, (budget ?: total) / total)
        exchange = Exchange(
            now, now + down * speed, now + (down + latch) * speed, now + total * speed, dropDepth, retract,
        )
    }

    private fun settle() {
        pendingPage?.let {
            installPage(it)
            pendingPage = null
        }
        exchange = null
        dropDepth = 0f
        applyTransforms()
    }

    private fun installPage(page: KeyboardPage) {
        activePage = page
        pose = pose.copy(page = page)
        val selected = ink.cell(page)
        val angles = selected ?: SelectricCharacterMap(SelectricCharacterMap.initialGlyph(page), page)
        // A strike still to come brings the ink itself.
        inkAmount = if (selected != null && !(strikeActive && strikeStrength == 1f)) 1f else 0f
        inksOnArrival = false
        if (angles != null) {
            highlight(angles, selected != null)
            yaw = angles.yaw
            tilt = angles.tilt
        }
        travelTime = 0.0
    }

    private fun highlight(cell: SelectricCharacterMap, inked: Boolean = true) {
        fallback.text = cell.glyph
        pose = pose.copy(ink = inkAmount, slot = if (inked) cell.slot else -1)
        renderer.show(pose)
    }

    fun select(key: String, at: Double, duration: Double) {
        val page = pendingPage ?: activePage
        if (key == FunctionKeyID.`return`) {
            ink = SelectricInk()
            SelectricCharacterMap(SelectricCharacterMap.initialGlyph(page), page)?.let {
                aim(it, inked = false, now = at, duration = duration * 2.6)
            }
            return
        }
        val angles = ink.select(key, page) ?: return
        aim(angles, inked = true, now = at, duration = duration, audible = true)
    }

    fun backspace(context: String?, at: Double) {
        val page = pendingPage ?: activePage
        onSound?.invoke(SelectricSound.REVERSE)
        val restored = ink.restore(context, page)
        val angles = restored ?: SelectricCharacterMap(SelectricCharacterMap.initialGlyph(page), page) ?: return
        val reduced = reduceMotion()
        aim(angles, inked = restored != null, now = at, duration = if (reduced) 0.0 else 0.086)
        inksOnArrival = restored != null && inkAmount < 1f
        if (!reduced) {
            // A short take-up impulse, with no second print action.
            strikeStart = at
            strikeStrength = 0.44f
            strikeActive = true
        }
    }

    private fun aim(
        angles: SelectricCharacterMap, inked: Boolean, now: Double, duration: Double, audible: Boolean = false,
    ) {
        advance(now)
        exchange?.let {
            if (duration <= 0) settle()
            else if (now + duration < it.end) scheduleExchange(now, duration)
            if (pendingPage != null) return
        }
        strikeActive = false
        strikeDepth = 0f
        ribbonLift = 0f
        // The same die struck again stays black; without a turn it is black at once.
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
            yaw = destinationYaw
            tilt = destinationTilt
            applyTransforms()
        }
    }

    fun strike(at: Double) {
        if (reduceMotion()) return
        // Input stays immediate. The die must be aligned at contact.
        val alignment = startTime + travelTime
        strikeStrength = 1f
        strikeStart = max(at, max(alignment, exchange?.end ?: at) - SelectricMotion.contact)
        cues = SelectricStrikeCues()
        strikeActive = true
        strikeDepth = 0f
        ribbonLift = 0f
    }

    fun advance(to: Double) {
        var needsRender = false
        exchange?.let { current ->
            fun smooth(t: Double): Float {
                val u = min(1.0, max(0.0, t)).toFloat()
                return u * u * (3 - 2 * u)
            }
            if (to < current.stowed) {
                dropDepth = current.from +
                    (1 - current.from) * smooth((to - current.start) / (current.stowed - current.start))
            } else {
                pendingPage?.let {
                    installPage(it)
                    pendingPage = null
                }
                if (to >= current.end) {
                    exchange = null
                    dropDepth = 0f
                } else {
                    val t = (to - current.rise) / (current.end - current.rise)
                    dropDepth = (if (current.retract) 1f else current.from) * (1 - smooth(t))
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
            if (printing) inkAmount = max(inkAmount, SelectricMotion.ink(elapsed).toFloat())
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
        val offsetY = strikeDepth * 0.048f + ribbonLift * 0.038f - dropDepth * 0.07f
        val offsetZ = -strikeDepth * 0.207f
        val pitch = tilt - 0.089f * strikeDepth
        // Rotate the symbol bank through the rear of the wheel, swapping dies
        // at the halfway detent while keeping the ball inside its saddle.
        val spin = yaw + (if (pendingPage == null) -1f else 1f) * dropDepth * PI.toFloat() / 2
        pose = pose.copy(spin = spin, pitch = pitch, offsetY = offsetY, offsetZ = offsetZ, ink = inkAmount)
        renderer.show(pose)
    }

    private fun now() = System.nanoTime() / 1e9

    /** UIAccessibility.isReduceMotionEnabled: the system "remove animations" switch. */
    private fun reduceMotion() = !ValueAnimator.areAnimatorsEnabled()
}
