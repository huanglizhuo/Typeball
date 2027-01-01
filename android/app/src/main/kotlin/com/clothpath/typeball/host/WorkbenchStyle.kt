package com.clothpath.typeball.host

import android.app.Activity
import android.content.Context
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Path
import android.graphics.Rect
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toolbar
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import com.clothpath.typeball.R
import com.clothpath.typeball.data.KeyboardSettings
import com.clothpath.typeball.data.style
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Density-independent pixels in pixels. */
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
    /** A dynamic colour of the trial page, which restyles in place: `Trial.title(context)` resolves it to ARGB. */
    class Shade(private val light: Int, private val dark: Int) {
        operator fun invoke(context: Context): Int = opaque(if (isDark(context)) dark else light)
    }

    fun isDark(context: Context) =
        context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES

    private fun opaque(rgb: Int) = rgb or (0xFF shl 24)

    object Trial {
        val undoBackground = opaque(0x14242D)
        val title = Shade(0x172832, 0xF8F4EE)
        val model = Shade(0x52636A, 0xC8D3D7)
        val paper = opaque(0xE9E6DF)
        val hint = Shade(0x52473D, 0x62625D)
        val caret = opaque(0xCB4829)
    }

    /** Page-coloured, edge-to-edge system bars. */
    fun style(activity: Activity) {
        val window = activity.window
        window.setBackgroundDrawable(ColorDrawable(activity.getColor(R.color.workbench_page)))
        WindowCompat.setDecorFitsSystemWindows(window, false)
        @Suppress("DEPRECATION")
        run {
            window.statusBarColor = 0
            window.navigationBarColor = 0
        }
        if (android.os.Build.VERSION.SDK_INT >= 28) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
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
}

// The pages outside the trial sheet are the platform's own controls; these only set them up.

fun Context.label(string: CharSequence, size: Float, color: Int = getColor(R.color.workbench_ink), bold: Boolean = false) =
    TextView(this).apply {
        text = string
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setTextColor(color)
        if (bold) setTypeface(typeface, android.graphics.Typeface.BOLD)
    }

fun View.heading() = ViewCompat.setAccessibilityHeading(this, true)

/** A vertical stack, [gap] dp apart; a view keeps the height its layout params ask for. */
fun Context.column(vararg views: View, gap: Int = 0) = LinearLayout(this).apply {
    orientation = LinearLayout.VERTICAL
    views.forEachIndexed { index, view ->
        addView(view, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, view.layoutParams?.height ?: LinearLayout.LayoutParams.WRAP_CONTENT,
        ).apply { if (index > 0) topMargin = dp(gap) })
    }
}

fun Context.rule(color: Int = getColor(R.color.workbench_rule), height: Int = 1) = View(this).apply {
    setBackgroundColor(color)
    layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(height))
}

/** A paper sheet: [content], a red ribbon [ribbon] dp thick, then [button] on its deck. */
fun Context.deckSheet(content: View, button: View, ribbon: Int, radius: Int): LinearLayout {
    val deck = column(button).apply {
        setPadding(dp(12), dp(10), dp(12), dp(10))
        setBackgroundColor(getColor(R.color.workbench_deck))
    }
    return column(content, rule(getColor(R.color.workbench_ribbon), ribbon), deck).apply {
        background = rounded(getColor(R.color.workbench_paper), radius)
        clipToOutline = true
    }
}

/** A background with [radius] dp corners; set clipToOutline to clip children to it. */
fun Context.rounded(color: Int, radius: Int) = GradientDrawable().apply {
    setColor(color)
    cornerRadius = dp(radius).toFloat()
}

/** A paper card around [content], matching the settings subpages. */
fun Context.paperCard(content: View, radius: Int = 17, padding: Int = 18): LinearLayout {
    val card = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(padding), dp(padding), dp(padding), dp(padding))
        background = rounded(getColor(R.color.workbench_paper), radius)
    }
    card.addView(content, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
    return card
}

/** The full-width key-coloured button: title leading, an icon trailing ([setButtonIcon]). */
fun Context.keyButton(title: String, icon: Int) = Button(this).apply {
    text = title
    isAllCaps = false
    setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
    setTextColor(getColor(R.color.workbench_key_ink))
    backgroundTintList = ColorStateList.valueOf(getColor(R.color.workbench_key_face))
    compoundDrawableTintList = ColorStateList.valueOf(getColor(R.color.workbench_key_ink))
    minHeight = dp(54)
    setPadding(dp(16), dp(10), dp(16), dp(10))
    setButtonIcon(icon)
}

fun Button.setButtonIcon(icon: Int) = setCompoundDrawablesRelativeWithIntrinsicBounds(0, 0, icon, 0)

/** The title is what TalkBack's heading navigation should find. */
fun Toolbar.titleIsHeading() {
    for (i in 0 until childCount) (getChildAt(i) as? TextView)?.takeIf { it.text == title }?.heading()
}

/** A toolbar whose content aligns with the centered 560 dp page column on wide (landscape) screens. */
fun Activity.alignedToolbar() = object : Toolbar(this) {
    private var appliedSide = -1

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        val side = max(dp(24), (w - dp(560)) / 2)
        if (side != appliedSide) {
            appliedSide = side
            setContentInsetsRelative(side, side)
        }
    }
}

/** Keeps [maxWidthDp] content centered in its parent as width or safe-area padding changes. */
fun View.alignCenteredMargins(maxWidthDp: Int) {
    addOnLayoutChangeListener { v, _, _, _, _, _, _, _, _ ->
        val parent = v.parent as? View ?: return@addOnLayoutChangeListener
        val inner = (parent.width - parent.paddingLeft - parent.paddingRight).coerceAtLeast(0)
        val extra = (inner - context.dp(maxWidthDp)).coerceAtLeast(0)
        val lp = v.layoutParams as? android.view.ViewGroup.MarginLayoutParams ?: return@addOnLayoutChangeListener
        if (lp.marginStart != extra / 2 || lp.marginEnd != extra - extra / 2) {
            lp.marginStart = extra / 2
            lp.marginEnd = extra - extra / 2
            v.layoutParams = lp
        }
    }
}

/** A page bar with the system's back button. */
fun Activity.backBar(title: String) = alignedToolbar().apply {
    this.title = title
    titleIsHeading()
    setTitleTextColor(getColor(R.color.workbench_ink))
    addBackButton(this)
}

internal fun Activity.addBackButton(bar: Toolbar) = with(bar) {
    setNavigationIcon(R.drawable.ic_chevron_backward)
    navigationIcon?.setTint(getColor(R.color.workbench_action))
    navigationContentDescription = getString(R.string.back)
    setNavigationOnClickListener { finish() }
}

/** [bar] over a scrolling [content], inside the safe area. */
fun Activity.showPage(bar: Toolbar, content: View, ime: Boolean = false) {
    val scroll = ScrollView(this)
    scroll.addView(ColumnLayout(this).apply { addView(content) })
    setContentView(LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        addView(bar)
        addView(scroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        WorkbenchStyle.fitSafeArea(this, ime)
        // Otherwise the guide's field, the only focusable view in touch mode, takes focus on opening.
        isFocusableInTouchMode = true
    })
}

/** A column at most 560 dp wide with at least 24 dp side margins. */
class ColumnLayout(context: Context) : LinearLayout(context) {
    init {
        orientation = VERTICAL
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val side = max(context.dp(24), (MeasureSpec.getSize(widthMeasureSpec) - context.dp(560)) / 2)
        setPadding(side, context.dp(20), side, context.dp(24))
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)
    }
}
