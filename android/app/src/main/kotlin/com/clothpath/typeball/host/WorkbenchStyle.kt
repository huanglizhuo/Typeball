package com.clothpath.typeball.host

import android.app.Activity
import android.content.Context
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Outline
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.os.Bundle
import android.text.SpannableString
import android.text.Spanned
import android.text.style.LineHeightSpan
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import com.clothpath.typeball.R
import com.clothpath.typeball.data.KeyboardSettings
import com.clothpath.typeball.data.style
import com.clothpath.typeball.keyboard.IosFont
import kotlin.math.min
import kotlin.math.roundToInt

/** iOS points in pixels. */
fun Context.dp(value: Float): Float = value * resources.displayMetrics.density
fun Context.dp(value: Int): Int = (value * resources.displayMetrics.density).roundToInt()

/**
 * Base of every host page: applies the keyboard theme to the activity (UIWindow's
 * overrideUserInterfaceStyle) and draws edge to edge with matching system bar icons.
 */
open class WorkbenchActivity : Activity() {
    private var appliedStyle = 0

    override fun attachBaseContext(newBase: Context) {
        super.attachBaseContext(newBase)
        appliedStyle = KeyboardSettings(newBase).theme.style
        if (appliedStyle != Configuration.UI_MODE_NIGHT_UNDEFINED) {
            // A new Configuration says font scale 1, which would override the user's text size.
            applyOverrideConfiguration(Configuration().apply { uiMode = appliedStyle; fontScale = 0f })
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WorkbenchStyle.style(this)
    }

    /** A theme changed on a page above this one. */
    override fun onStart() {
        super.onStart()
        if (KeyboardSettings(this).theme.style != appliedStyle) recreate()
    }
}

/** Visual treatment for the containing app. Keyboard views get their styling independently. */
object WorkbenchStyle {
    /** A dynamic colour: `WorkbenchStyle.page(context)` resolves it to ARGB. */
    class Shade(private val light: Int, private val dark: Int) {
        operator fun invoke(context: Context): Int = opaque(if (isDark(context)) dark else light)
    }

    fun isDark(context: Context) =
        context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES

    private fun opaque(rgb: Int) = rgb or (0xFF shl 24)

    val page = Shade(0xFFF9EB, 0x171F23)
    val paper = Shade(0xF7EFDC, 0x302C28)
    val ink = Shade(0x211D2E, 0xFAF0DF)
    val muted = Shade(0x52473D, 0xC9BCAB)
    val line = Shade(0xDCCCA8, 0x51493F)
    val deck = Shade(0x103B40, 0x123C41)
    val action = Shade(0x07565D, 0xAEE5DF)
    val keyFace = Shade(0xC1E1DD, 0xAEE5DF)
    val keyInk = opaque(0x103B40)
    private val inactiveKey = opaque(0x285154)
    private val inactiveInk = opaque(0xC6DADC)
    val tile = Shade(0xEAE5FA, 0x39364B)
    val ribbon = opaque(0xE44734)
    val redInk = Shade(0xAC3324, 0xFF9A89)
    val paperInk = Shade(0x29221D, 0xFAF0DF)

    object Trial {
        val stageTop = Shade(0xEFEAE1, 0x172831)
        val stageBottom = opaque(0x14242D)
        val title = Shade(0x172832, 0xF8F4EE)
        val model = Shade(0x52636A, 0xC8D3D7)
        val paper = opaque(0xE9E6DF)
        val hint = opaque(0x62625D)
        val caret = opaque(0xCB4829)
    }

    /** UIFont.Weight; the system font with the iOS line metrics. */
    enum class Weight { REGULAR, SEMIBOLD, BOLD }

    private fun face(weight: Weight) = when (weight) {
        Weight.REGULAR -> IosFont.regular
        Weight.SEMIBOLD -> IosFont.semibold
        Weight.BOLD -> IosFont.bold
    }

    /** A large page title, an accessibility heading. */
    // iOS draws 39 pt Chinese titles on a narrower pitch than Noto does at that size. 36 sp at
    // textScaleX 1.02 gives the measured ink, inside the 39 pt line box.
    fun title(context: Context, text: String): Label = text(context, text, 36f, Weight.BOLD).also {
        it.textScaleX = 1.02f
        it.lineMultiple = 1.193f * 39f / 36f
        it.translationY = context.dp(2f) // back onto the 39 pt baseline
        ViewCompat.setAccessibilityHeading(it, true)
    }

    /** A multi-line UILabel. [size] is in points and follows the system font scale. */
    fun text(
        context: Context, string: String, size: Float, weight: Weight = Weight.REGULAR, color: Int = ink(context),
    ): Label = Label(context).apply {
        val font = face(weight)
        typeface = font.typeface
        textScaleX = font.widthScale
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setTextColor(color)
        includeFontPadding = false
        this.string = string
    }

    /** TextView laid out on UIKit's line box: SF's ascender .952 and descender .241 of the size. */
    class Label(context: Context) : TextView(context) {
        var string: String = ""
            set(value) {
                field = value
                apply()
            }

        /** Line height as a multiple of the text size. */
        var lineMultiple = 1.193f
            set(value) {
                field = value
                apply()
            }

        private fun apply() {
            text = SpannableString(string).also { lineBox(it, lineMultiple) }
        }
    }

    /** Gives every line of [span] UIKit's height, [lineMultiple] times the text size. */
    fun lineBox(span: SpannableString, lineMultiple: Float) {
        span.setSpan(object : LineHeightSpan.WithDensity {
            override fun chooseHeight(
                text: CharSequence, start: Int, end: Int, spanstartv: Int, lineHeight: Int,
                fm: Paint.FontMetricsInt, paint: android.text.TextPaint,
            ) {
                val height = (paint.textSize * lineMultiple).roundToInt()
                fm.ascent = -(paint.textSize * (0.952f + (lineMultiple - 1.193f) / 2)).roundToInt()
                fm.descent = height + fm.ascent
                fm.top = fm.ascent
                fm.bottom = fm.descent
            }

            override fun chooseHeight(
                text: CharSequence, start: Int, end: Int, spanstartv: Int, lineHeight: Int,
                fm: Paint.FontMetricsInt,
            ) = Unit
        }, 0, span.length, Spanned.SPAN_INCLUSIVE_INCLUSIVE)
    }

    /**
     * Vertical UIStackView. [padding] is leading, top, trailing, bottom in points; a [corner]
     * radius clips the children to continuous corners.
     */
    fun column(
        context: Context, views: List<View>, spacing: Float = 12f, padding: FloatArray? = null, corner: Float = 0f,
    ): LinearLayout =
        (if (corner > 0) ContinuousColumn(context, context.dp(corner)) else LinearLayout(context)).apply {
            orientation = LinearLayout.VERTICAL
            padding?.let {
                setPadding(context.dp(it[0]).roundToInt(), context.dp(it[1]).roundToInt(),
                    context.dp(it[2]).roundToInt(), context.dp(it[3]).roundToInt())
            }
            views.forEachIndexed { index, view ->
                val params = view.layoutParams as? LinearLayout.LayoutParams ?: LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    view.layoutParams?.height ?: LinearLayout.LayoutParams.WRAP_CONTENT,
                )
                if (index > 0) params.topMargin = context.dp(spacing).roundToInt()
                addView(view, params)
            }
        }

    private class ContinuousColumn(context: Context, private val radius: Float) : LinearLayout(context) {
        private val outside = Path()
        private val erase = Paint(Paint.ANTI_ALIAS_FLAG).apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR) }

        override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
            continuous(outside, Rect(0, 0, w, h), radius)
            outside.fillType = Path.FillType.INVERSE_WINDING
        }

        override fun draw(canvas: Canvas) {
            val save = canvas.saveLayer(0f, 0f, width.toFloat(), height.toFloat(), null)
            super.draw(canvas)
            canvas.drawPath(outside, erase)
            canvas.restoreToCount(save)
        }

        init {
            setWillNotDraw(false)
        }
    }

    fun paperCard(context: Context, content: List<View>, spacing: Float = 10f, padding: Float = 18f): LinearLayout =
        column(context, content, spacing, floatArrayOf(padding, padding, padding, padding)).apply {
            background = Rounded(paper(context), context.dp(17f))
        }

    fun rule(context: Context, color: Int = line(context), height: Float = 1f): View = View(context).apply {
        setBackgroundColor(color)
        layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, context.dp(height).roundToInt())
    }

    /**
     * A bouncing scroll view of [content]: at most 560 wide with 24 side margins, 20 above and
     * 24 below. Apply window insets to the parent it is added to.
     */
    fun place(content: View, view: ViewGroup): ScrollView {
        val context = view.context
        val column = object : FrameLayout(context) {
            override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
                val width = MeasureSpec.getSize(widthMeasureSpec)
                val inner = min(context.dp(560), width - context.dp(48))
                val side = (width - inner) / 2
                setPadding(side, context.dp(20), width - inner - side, context.dp(24))
                super.onMeasure(widthMeasureSpec, heightMeasureSpec)
            }
        }
        column.addView(content, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT))
        val scroll = ScrollView(context)
        scroll.isVerticalScrollBarEnabled = false
        scroll.addView(column)
        view.addView(scroll, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        return scroll
    }

    /** The full-width key-coloured button: title leading, [icon] (a drawable resource) trailing. */
    fun primary(context: Context, title: String, icon: Int = R.drawable.ic_arrow_right): PrimaryButton =
        PrimaryButton(context, title, icon)

    class PrimaryButton internal constructor(context: Context, title: String, icon: Int) : LinearLayout(context) {
        var title: String = title
            set(value) {
                field = value
                (label as Label).string = value
                contentDescription = value
            }
        private val label = text(context, title, 17f, Weight.SEMIBOLD, keyInk)
        private val image = ImageView(context).apply { setImageResource(icon) }

        fun setIcon(resource: Int) = image.setImageResource(resource)

        init {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER
            minimumHeight = context.dp(54)
            setPadding(context.dp(17), context.dp(14), context.dp(17), context.dp(14))
            addView(label, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f))
            val side = context.dp(24.5f).roundToInt()
            addView(image, LayoutParams(side, side).apply { marginStart = context.dp(12) })
            isClickable = true
            isFocusable = true
            contentDescription = title
            refresh()
        }

        private fun refresh() {
            val face = if (!isEnabled) inactiveKey
            else keyFace(context).let { if (isPressed) it and 0xffffff or (0xD4 shl 24) else it }
            background = Rounded(face, context.dp(13f))
            val foreground = if (isEnabled) keyInk else inactiveInk
            label.setTextColor(foreground)
            image.imageTintList = ColorStateList.valueOf(foreground)
        }

        override fun drawableStateChanged() {
            super.drawableStateChanged()
            // Called from the View constructor, before the fields exist.
            @Suppress("SENSELESS_COMPARISON")
            if (label != null) refresh()
        }

        override fun getAccessibilityClassName(): CharSequence = "android.widget.Button"
    }

    /** UINavigationController styling: page-coloured, edge-to-edge system bars. */
    fun style(activity: Activity) {
        val window = activity.window
        window.setBackgroundDrawable(ColorDrawable(page(activity)))
        WindowCompat.setDecorFitsSystemWindows(window, false)
        @Suppress("DEPRECATION")
        run {
            window.statusBarColor = 0
            window.navigationBarColor = 0
        }
        if (android.os.Build.VERSION.SDK_INT >= 29) window.isNavigationBarContrastEnforced = false
        WindowCompat.getInsetsController(window, window.decorView).run {
            isAppearanceLightStatusBars = !isDark(activity)
            isAppearanceLightNavigationBars = !isDark(activity)
        }
    }

    /** Pads [view] by the safe area: system bars and display cutout. */
    fun fitSafeArea(view: View, ime: Boolean = false) {
        ViewCompat.setOnApplyWindowInsetsListener(view) { target, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout() or
                if (ime) WindowInsetsCompat.Type.ime() else 0)
            target.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }
        ViewCompat.requestApplyInsets(view)
    }

    /**
     * A rounded rectangle with Core Animation's continuous corner curve.
     */
    class Rounded(color: Int, private val radius: Float) : Drawable() {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
        private val path = Path()

        override fun onBoundsChange(bounds: Rect) {
            continuous(path, bounds, radius)
        }

        override fun draw(canvas: Canvas) = canvas.drawPath(path, paint)
        override fun getOutline(outline: Outline) = outline.setRoundRect(bounds, radius)
        override fun setAlpha(alpha: Int) {
            paint.alpha = alpha
        }

        override fun setColorFilter(filter: ColorFilter?) {
            paint.colorFilter = filter
        }

        @Deprecated("Deprecated in Java")
        override fun getOpacity() = PixelFormat.TRANSLUCENT
    }

    /** UIBezierPath(roundedRect:cornerRadius:), whose corners start 1.528665 radii from the edge. */
    fun continuous(path: Path, bounds: Rect, radius: Float) {
        path.reset()
        val w = bounds.width().toFloat()
        val h = bounds.height().toFloat()
        val r = min(radius, min(w, h) / 2 / 1.528665f)
        // One corner, as (distance along the incoming edge, distance along the outgoing edge).
        val curve = floatArrayOf(
            1.528665f, 0f, 1.088493f, 0f, 0.868407f, 0f, 0.631494f, 0.074911f,
            0.372824f, 0.16906f, 0.16906f, 0.372824f, 0.074911f, 0.631494f,
            0f, 0.868407f, 0f, 1.088493f, 0f, 1.528665f,
        )
        fun corner(cx: Float, cy: Float, inX: Float, inY: Float, outX: Float, outY: Float) {
            fun x(i: Int) = cx + (curve[i] * inX + curve[i + 1] * outX) * r
            fun y(i: Int) = cy + (curve[i] * inY + curve[i + 1] * outY) * r
            if (path.isEmpty) path.moveTo(x(0), y(0)) else path.lineTo(x(0), y(0))
            for (i in intArrayOf(2, 8, 14)) path.cubicTo(x(i), y(i), x(i + 2), y(i + 2), x(i + 4), y(i + 4))
        }
        val l = bounds.left.toFloat()
        val t = bounds.top.toFloat()
        corner(l + w, t, -1f, 0f, 0f, 1f)
        corner(l + w, t + h, 0f, -1f, -1f, 0f)
        corner(l, t + h, 1f, 0f, 0f, -1f)
        corner(l, t, 0f, 1f, 1f, 0f)
        path.close()
    }

    /** Plain cornerRadius + clipsToBounds. */
    fun clip(view: View, radius: Float) {
        view.outlineProvider = object : ViewOutlineProvider() {
            override fun getOutline(target: View, outline: Outline) =
                outline.setRoundRect(0, 0, target.width, target.height, radius)
        }
        view.clipToOutline = true
    }
}

/** A navigation row: tinted icon tile, title over detail, chevron. */
class WorkbenchRow(context: Context, private val title: String, detail: String, icon: Int) : LinearLayout(context) {
    val detailLabel = WorkbenchStyle.text(context, detail, 13f, color = WorkbenchStyle.muted(context))

    init {
        orientation = HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(0, context.dp(12), 0, context.dp(12))
        val titleLabel = WorkbenchStyle.text(context, title, 16f, WorkbenchStyle.Weight.SEMIBOLD)
        val copy = WorkbenchStyle.column(context, listOf(titleLabel, detailLabel), 4f)
        val tile = ImageView(context).apply {
            setImageResource(icon)
            imageTintList = ColorStateList.valueOf(WorkbenchStyle.action(context))
            background = WorkbenchStyle.Rounded(WorkbenchStyle.tile(context), context.dp(10f))
            scaleType = ImageView.ScaleType.FIT_CENTER
        }
        val arrow = ImageView(context).apply {
            setImageResource(R.drawable.ic_chevron_right)
            imageTintList = ColorStateList.valueOf(WorkbenchStyle.action(context))
        }
        for (child in listOf(tile, copy, arrow)) child.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        copy.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        val inset = context.dp(8.5f).roundToInt()
        tile.setPadding(inset, inset, inset, inset)
        arrow.translationX = context.dp(2.4f)
        addView(tile, LayoutParams(context.dp(40), context.dp(40)))
        addView(copy, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f).apply {
            marginStart = context.dp(12)
            marginEnd = context.dp(12)
        })
        addView(arrow, LayoutParams(context.dp(14), context.dp(14)))
        isClickable = true
        isFocusable = true
        setDetail(detail)
    }

    fun setDetail(detail: String) {
        detailLabel.string = detail
        contentDescription = "$title, $detail"
    }

    override fun dispatchDraw(canvas: Canvas) {
        if (!isPressed) return super.dispatchDraw(canvas)
        canvas.saveLayerAlpha(0f, 0f, width.toFloat(), height.toFloat(), (0.62f * 255).toInt())
        super.dispatchDraw(canvas)
        canvas.restore()
    }

    override fun drawableStateChanged() {
        super.drawableStateChanged()
        invalidate()
    }

    override fun getAccessibilityClassName(): CharSequence = "android.widget.Button"
}
