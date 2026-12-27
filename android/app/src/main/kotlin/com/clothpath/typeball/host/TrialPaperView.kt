package com.clothpath.typeball.host

import com.clothpath.typeball.keyboard.IosFont
import android.widget.TextView
import com.clothpath.typeball.R
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.Shader
import android.icu.text.Transliterator
import android.os.Build
import android.text.TextUtils
import android.util.TypedValue
import android.view.Choreographer
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.replayKey
import com.clothpath.typeball.core.shareScale
import com.clothpath.typeball.keyboard.reduceMotion
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** The editor and replay copy use the same type measure and fixed printing line. */
class TrialPaperView(context: Context, private val editor: TrialTextView) : ViewGroup(context) {
    var onCaretPosition: ((Float, Boolean) -> Unit)? = null

    private val density = resources.displayMetrics.density
    private val copy = TrialTextView(context)
    private val roll = TrialPaperRoll(context)
    private val hint = TextView(context).apply {
        text = context.getString(R.string.trial_hint)
        typeface = IosFont.regular.typeface
        textScaleX = IosFont.regular.widthScale
        textSize = 16f
        setTextColor(WorkbenchStyle.Trial.hint(context))
        tag = "trial.hint"
        includeFontPadding = false
    }
    var pinyinActive = false
        set(value) {
            field = value
            updateHint()
        }
    private val surface = Surface(context)
    private var feed: Choreographer.FrameCallback? = null
    private var feedStart = 0L
    private var feedDistance = 0f
    private var feedDuration = 0.18
    val isFeeding get() = feed != null
    private val copying get() = copy.visibility == VISIBLE
    private val sheet get() = if (copying) copy else editor
    private var replayCursor = 0
    private var lastLine: Int? = null
    private var rewindSheet: TrialTextView? = null
    private var rewindClock: Choreographer.FrameCallback? = null

    /** A clipped sheet with 12 pt continuous top corners, cut against the stage behind it. */
    private class Surface(context: Context) : ViewGroup(context) {
        val corners = Path()
        val stage = Paint(Paint.ANTI_ALIAS_FLAG)
        override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) = Unit
        override fun dispatchDraw(canvas: Canvas) {
            super.dispatchDraw(canvas)
            if (stage.shader != null) canvas.drawPath(corners, stage)
        }
    }

    init {
        for (view in listOf(roll.stock, editor, copy, hint, roll)) surface.addView(view)
        addView(surface)
        copy.visibility = INVISIBLE
        copy.isFocusable = false
        copy.isCursorVisible = false
        copy.importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        hint.maxLines = 1
        hint.ellipsize = TextUtils.TruncateAt.END
        hint.gravity = Gravity.CENTER_VERTICAL
        hint.setAutoSizeTextTypeUniformWithConfiguration(10, 16, 1, TypedValue.COMPLEX_UNIT_SP) // Whole at large text sizes, too.
        hint.importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        editor.onScroll = { refreshRoll() }
        copy.onScroll = { refreshRoll() }
    }

    /** The page's stage gradient, so the corners cut out exactly. */
    fun setStage(height: Int, top: Int) {
        surface.stage.shader = WorkbenchStyle.Trial.shader(context, -top.toFloat(), (height - top).toFloat())
        surface.invalidate()
    }

    fun restyle() {
        hint.setTextColor(WorkbenchStyle.Trial.hint(context))
        updateHint()
        surface.invalidate()
    }

    private fun updateHint() {
        hint.visibility = if (editor.text.isNotEmpty() || copying || pinyinActive) INVISIBLE else VISIBLE
    }

    private fun exact(view: View, left: Int, top: Int, width: Int, height: Int) {
        view.measure(
            MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY),
        )
        view.layout(left, top, left + width, top + height)
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val side = (SIDE_INSET * density).roundToInt()
        val width = max(0, r - l - 2 * side)
        val height = b - t
        if (!changed && width == surface.width && height == surface.height) return
        settleFeed()
        exact(surface, side, 0, width, height)
        val margin = textMargin(width)
        val line = (TrialTextView.LINE * density).roundToInt()
        val bottom = (16 * density).roundToInt()
        val top = max(0, height - line - bottom)
        for (view in listOfNotNull(editor, copy, rewindSheet)) {
            // Half a pixel of slack: nineteen advances fill the line exactly.
            view.setPadding(margin, top, margin - 1, bottom)
            exact(view, 0, 0, width, height)
        }
        val leading = margin + (5 * density).roundToInt()
        exact(hint, leading, top, max(0, width - leading - margin), line)
        roll.configure(width, height)
        exact(roll.stock, 0, 0, width, height)
        exact(roll, 0, 0, width, roll.radius)
        corners(width, height)
        position(animated = false)
    }

    private fun corners(width: Int, height: Int) {
        val radius = 12 * density
        WorkbenchStyle.continuous(surface.corners, Rect(0, 0, width, height + (4 * radius).roundToInt()), radius)
        val outside = Path().apply { addRect(0f, 0f, width.toFloat(), 2 * radius, Path.Direction.CW) }
        outside.op(surface.corners, Path.Op.DIFFERENCE)
        surface.corners.set(outside)
    }

    fun refreshRoll(inkChanged: Boolean = false) {
        val visible = rewindSheet ?: sheet
        roll.update(visible, visible.scrollY - visible.translationY, inkChanged)
    }

    private fun settleFeed() {
        feed?.let(Choreographer.getInstance()::removeFrameCallback)
        feed = null
        sheet.translationY = 0f
        refreshRoll()
    }

    private fun startFeed() {
        feed?.let(Choreographer.getInstance()::removeFrameCallback)
        feedStart = System.nanoTime()
        feed = object : Choreographer.FrameCallback {
            override fun doFrame(frameTimeNanos: Long) {
                val t = ((frameTimeNanos - feedStart) / 1e9 / feedDuration).coerceIn(0.0, 1.0).toFloat()
                if (t >= 1) return settleFeed()
                sheet.translationY = feedDistance * (1 - t) * (1 - t) * (1 + 1.4f * t)
                sheet.invalidate()
                refreshRoll()
                Choreographer.getInstance().postFrameCallback(this)
            }
        }.also(Choreographer.getInstance()::postFrameCallback)
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        settleFeed()
        endRewind()
    }

    fun finishFeedBeforeSystemInput() {
        if (isFeeding) settleFeed()
    }

    fun prepareStroke(key: String) {
        if (isFeeding && key.length == 1) {
            val remaining = feedDuration - (System.nanoTime() - feedStart) / 1e9
            if (remaining > 0.055) {
                feedDistance = sheet.translationY
                feedDuration = 0.055
                startFeed()
            }
        }
    }

    fun strike(key: String) {
        if (isFeeding && key != FunctionKeyID.`return`) settleFeed()
    }

    fun position(animated: Boolean, edited: Boolean = false) {
        updateHint()
        val sheet = sheet
        val layout = sheet.layout ?: return
        if (height <= 0) return
        val at = (if (copying) replayCursor else sheet.selectionStart).coerceIn(0, sheet.text.length)
        val usable = sheet.width - sheet.paddingLeft - sheet.paddingRight - 14 * density
        if (usable > 0) {
            val middle = layout.getPrimaryHorizontal(at) + density
            onCaretPosition?.invoke((middle / usable).coerceIn(0f, 1f), animated)
        }
        val offset = max(0, layout.getLineTop(layout.getLineForOffset(at)))
        val delta = offset - (lastLine ?: offset)
        lastLine = offset
        val residual = sheet.translationY
        sheet.scrollTo(0, offset)
        sheet.invalidate()
        val moves = animated && !reduceMotion
        if (abs(delta) > 8 * density && moves) {
            feedDistance = (delta + residual).coerceIn(-height.toFloat(), height.toFloat())
            sheet.translationY = feedDistance
            feedDuration = 0.18
            startFeed()
        } else if (!moves) {
            settleFeed()
        }
        refreshRoll(inkChanged = edited || !animated)
    }

    /** Seconds. */
    fun rewind(duration: Double) {
        settleFeed()
        endRewind()
        replayCursor = 0
        copy.load("", 0, 0)
        copy.visibility = VISIBLE
        editor.alpha = 0f
        lastLine = null
        position(animated = true)
        if (duration <= 0) return
        // Scroll the actual manuscript. Even lines above the visible page
        // pass through the printing line on the way back to the beginning.
        val rewind = TrialTextView(context)
        rewind.isFocusable = false
        rewind.isEnabled = false
        rewind.isCursorVisible = false
        rewind.importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        rewind.setPadding(editor.paddingLeft, editor.paddingTop, editor.paddingRight, editor.paddingBottom)
        surface.addView(rewind, surface.indexOfChild(copy))
        exact(rewind, 0, 0, surface.width, surface.height)
        rewind.load(editor.text.toString(), 0, 0)
        copy.alpha = 0f
        val from = editor.scrollY
        rewind.scrollTo(0, from)
        rewind.onScroll = { refreshRoll() }
        rewindSheet = rewind
        refreshRoll()
        val start = System.nanoTime()
        rewindClock = object : Choreographer.FrameCallback {
            override fun doFrame(frameTimeNanos: Long) {
                val t = ((frameTimeNanos - start) / 1e9 / duration).coerceIn(0.0, 1.0).toFloat()
                val progress = t * t * (3 - 2 * t)
                rewind.translationY = 50 * density * progress
                rewind.scrollTo(0, (from * (1 - progress)).roundToInt())
                rewind.invalidate()
                refreshRoll()
                if (t >= 1) endRewind() else Choreographer.getInstance().postFrameCallback(this)
            }
        }.also(Choreographer.getInstance()::postFrameCallback)
    }

    private fun endRewind() {
        rewindClock?.let(Choreographer.getInstance()::removeFrameCallback)
        rewindClock = null
        rewindSheet?.let(surface::removeView)
        rewindSheet = null
        copy.alpha = 1f
        refreshRoll()
    }

    fun loadDraft(text: String, location: Int, length: Int) {
        editor.load(text, location, length)
        position(animated = false)
    }

    fun type(character: String) {
        copy.type(character)
        replayCursor = copy.text.length
        position(animated = true, edited = true)
    }

    fun restore() {
        settleFeed()
        endRewind()
        copy.visibility = INVISIBLE
        copy.load("", 0, 0)
        editor.alpha = 1f
        lastLine = null
        position(animated = false)
    }

    /** The width the shared image is laid out at. */
    internal val sheetWidthDp get() = surface.width / density

    private fun textMargin(width: Int) = min(49 * density, width * 0.135f).roundToInt()

    /**
     * The whole manuscript on its paper, at the sheet's own width, or null when it is too long for
     * one image. Laid out in a view of its own, so the editor is left alone. Paper is paper: the
     * same light sheet in either appearance.
     */
    fun shareBitmap(text: String): Bitmap? {
        val width = surface.width
        if (width <= 0) return null
        val margin = textMargin(width)
        val line = (TrialTextView.LINE * density).roundToInt()
        val top = 2 * line
        val page = TrialTextView(context)
        page.setPadding(margin, top, margin - 1, top)
        fun arrange(height: Int) = exact(page, 0, 0, width, height)
        arrange(4 * line)
        page.load(text, 0, 0)
        val height = (page.layout?.height ?: return null) + 2 * top
        arrange(height)
        val scale = shareScale(width / density, height / density, density) ?: return null
        val ratio = scale / density
        val bitmap = Bitmap.createBitmap((width * ratio).toInt(), (height * ratio).toInt(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.scale(ratio, ratio)
        val tile = TrialPaperRoll.makeTile(width, line.toFloat(), 0f, density)
        val paper = Paint(Paint.FILTER_BITMAP_FLAG)
        paper.shader = BitmapShader(tile, Shader.TileMode.CLAMP, Shader.TileMode.REPEAT)
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), paper)
        page.drawGlyphs(canvas, TrialTextView.INK, 0, height)
        return bitmap
    }

    companion object {
        const val SIDE_INSET = 13f
    }
}

/** The physical key for one printed grapheme; the paper keeps its exact string. */
fun trialReplayKey(character: String): String = replayKey(character, ::pinyin)

private val hanLatin by lazy {
    if (Build.VERSION.SDK_INT >= 29) Transliterator.getInstance("Han-Latin; NFD; [:Nonspacing Mark:] Remove") else null
}

private fun pinyin(character: String): String? =
    if (Build.VERSION.SDK_INT >= 29) hanLatin?.transliterate(character) else null
