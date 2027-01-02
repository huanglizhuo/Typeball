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
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import com.clothpath.typeball.core.replayKey
import com.clothpath.typeball.core.shareScale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** The editor and replay copy share the same type measure and scroll top-down. */
class TrialPaperView(context: Context, private val editor: TrialTextView) : ViewGroup(context) {
    var onCaretPosition: ((Float, Boolean) -> Unit)? = null
    var onFillSample: (() -> Unit)? = null

    private val density = resources.displayMetrics.density
    private val copy = TrialTextView(context)
    private val hint = TextView(context).apply {
        text = context.getString(R.string.trial_hint)
        typeface = IosFont.regular.typeface
        textScaleX = IosFont.regular.widthScale
        textSize = 16f
        setTextColor(WorkbenchStyle.Trial.hint(context))
        tag = "trial.hint"
        includeFontPadding = false
    }
    private val fillSample = TextView(context).apply {
        text = context.getString(R.string.trial_fill_sample)
        textSize = 14f
        typeface = android.graphics.Typeface.DEFAULT_BOLD
        gravity = Gravity.CENTER
        tag = "trial.fillSample"
        isClickable = true
        isFocusable = true
        setPadding((14 * density).roundToInt(), (8 * density).roundToInt(), (14 * density).roundToInt(), (8 * density).roundToInt())
        minHeight = (40 * density).roundToInt()
        setOnClickListener { onFillSample?.invoke() }
    }
    var pinyinActive = false
        set(value) {
            field = value
            updateHint()
        }
    private val surface = Surface(context)
    val isFeeding get() = false
    val isFloatingCursorActive get() = editor.isFloatingCursorActive
    private val copying get() = copy.visibility == VISIBLE
    private val sheet get() = if (copying) copy else editor
    private var replayCursor = 0

    /** A clipped sheet with 12 pt continuous top corners, masked against the page behind it. */
    private class Surface(context: Context) : ViewGroup(context) {
        val corners = Path()
        val stage = Paint(Paint.ANTI_ALIAS_FLAG)
        override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) = Unit
        override fun dispatchDraw(canvas: Canvas) {
            super.dispatchDraw(canvas)
            canvas.drawPath(corners, stage)
        }
    }

    init {
        surface.setBackgroundColor(WorkbenchStyle.Trial.paper)
        surface.stage.color = context.getColor(R.color.workbench_page)
        for (view in listOf(editor, copy, hint, fillSample)) surface.addView(view)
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
        styleFillSample()
    }

    private fun styleFillSample() {
        // Paper is always light (#E9E6DF), so keep crisp light-theme teal contrast in both modes.
        val ink = 0xFF07565D.toInt()
        fillSample.setTextColor(ink)
        fillSample.background = android.graphics.drawable.GradientDrawable().apply {
            setColor(0x1407565D)
            cornerRadius = 10 * density
            setStroke((1 * density).roundToInt().coerceAtLeast(1), 0x4407565D)
        }
    }

    fun restyle() {
        surface.stage.color = context.getColor(R.color.workbench_page)
        hint.setTextColor(WorkbenchStyle.Trial.hint(context))
        styleFillSample()
        updateHint()
        surface.invalidate()
    }

    private fun updateHint() {
        val empty = editor.text.isEmpty() && !copying && !pinyinActive
        hint.visibility = if (empty) VISIBLE else INVISIBLE
        fillSample.visibility = if (empty) VISIBLE else GONE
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
        exact(surface, side, 0, width, height)
        val margin = textMargin(width)
        val line = (TrialTextView.LINE * density).roundToInt()
        val top = (16 * density).roundToInt()
        val bottom = (16 * density).roundToInt()
        for (view in listOf(editor, copy)) {
            // Half a pixel of slack: nineteen advances fill the line exactly.
            view.setPadding(margin, top, margin - 1, bottom)
            exact(view, 0, 0, width, height)
        }
        val leading = margin + (5 * density).roundToInt()
        val maxHintWidth = max(0, width - leading - margin)
        exact(hint, leading, top, maxHintWidth, line)
        fillSample.measure(
            MeasureSpec.makeMeasureSpec(maxHintWidth, MeasureSpec.AT_MOST),
            MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED),
        )
        val buttonTop = top + line + (8 * density).roundToInt()
        fillSample.layout(leading, buttonTop, leading + fillSample.measuredWidth, buttonTop + fillSample.measuredHeight)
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

    fun followFloatingCursor(x: Float) {
        val usable = editor.width - editor.paddingLeft - editor.paddingRight - 14 * density
        if (usable > 0) {
            onCaretPosition?.invoke(((x - editor.paddingLeft) / usable).coerceIn(0f, 1f), false)
        }
    }

    fun position(animated: Boolean, edited: Boolean = false) {
        updateHint()
        val sheet = sheet
        val layout = sheet.layout ?: return
        if (height <= 0) return
        val at = (if (copying) replayCursor else sheet.selectionStart).coerceIn(0, sheet.text.length)
        val usable = sheet.width - sheet.paddingLeft - sheet.paddingRight - 14 * density
        if (usable > 0) {
            val caretX = layout.getPrimaryHorizontal(at)
            onCaretPosition?.invoke((caretX / usable).coerceIn(0f, 1f), animated)
        }
        if (sheet.height > 0) {
            val line = layout.getLineForOffset(at)
            val caretTop = sheet.paddingTop + layout.getLineTop(line)
            val caretBottom = sheet.paddingTop + layout.getLineBottom(line)
            val contentHeight = layout.height + sheet.paddingTop + sheet.paddingBottom
            val maxScroll = max(0, contentHeight - sheet.height)
            val visibleTop = sheet.scrollY + sheet.paddingTop
            val visibleBottom = sheet.scrollY + sheet.height - sheet.paddingBottom
            var target = sheet.scrollY
            if (caretTop < visibleTop) {
                target = caretTop - sheet.paddingTop
            } else if (caretBottom > visibleBottom) {
                target = caretBottom - (sheet.height - sheet.paddingBottom)
            }
            val clamped = target.coerceIn(0, maxScroll)
            if (abs(clamped - sheet.scrollY) > 0) {
                sheet.scrollTo(0, clamped)
            }
        }
        sheet.invalidate()
    }

    /** Seconds. */
    fun rewind(duration: Double) {
        replayCursor = 0
        copy.load("", 0, 0)
        copy.scrollTo(0, 0)
        copy.visibility = VISIBLE
        editor.alpha = 0f
        position(animated = false)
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
        copy.visibility = INVISIBLE
        copy.load("", 0, 0)
        editor.alpha = 1f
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

internal fun pinyin(character: String): String? =
    if (Build.VERSION.SDK_INT >= 29) hanLatin?.transliterate(character) else null
