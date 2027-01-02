package com.clothpath.typeball.ime

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.os.Build
import android.util.DisplayMetrics
import android.view.WindowManager
import android.widget.FrameLayout
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.clothpath.typeball.core.SelectricLayout
import com.clothpath.typeball.keyboard.TypistKeyboardContainerView
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Sizes the keyboard: the iOS phone height for the keys, plus the navigation bar inset below
 * them, which only the housing covers. Honors an AT_MOST height from an embedding parent.
 */
class KeyboardFrame(context: Context, private val keyboard: TypistKeyboardContainerView) : FrameLayout(context) {
    private var bottom = 0
    private var backingColor = 0

    init {
        addView(keyboard)
        ViewCompat.setOnApplyWindowInsetsListener(this) { _, insets ->
            val nav = insets.getInsets(WindowInsetsCompat.Type.navigationBars())
            val bottomBars = insets.getInsets(
                WindowInsetsCompat.Type.navigationBars() or WindowInsetsCompat.Type.displayCutout(),
            )
            bottom = bottomBars.bottom
            keyboard.bottomClearance = bottomBars.bottom / resources.displayMetrics.density
            // 横屏侧边的 displayCutout 矩形常覆盖整条边缘（挖孔其实在顶部状态栏区），不能按它整列内缩键盘。
            setPadding(nav.left, 0, nav.right, 0)
            requestLayout()
            keyboard.requestLayout()
            insets
        }
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        ViewCompat.requestApplyInsets(this)
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        // 仅在横屏侧边导航栏留空（paddingLeft/Right > 0）时垫机身底色；竖屏保持透明，否则会填平键盘左右上角的圆角。
        val desiredBacking = if (paddingLeft > 0 || paddingRight > 0) keyboard.backingColor else Color.TRANSPARENT
        if (backingColor != desiredBacking) {
            backingColor = desiredBacking
            setBackgroundColor(backingColor)
        }
        val width = MeasureSpec.getSize(widthMeasureSpec)
        val available = (width - paddingLeft - paddingRight).toFloat().coerceAtLeast(0f)
        val density = resources.displayMetrics.density
        val (shortSide, longSide) = screenSides()
        val landscape = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE ||
            (available > shortSide && shortSide < 600f * density)
        val screen = if (landscape) shortSide else longSide
        val desiredBody = bodyHeightPx(available, screen, landscape, density)
        val desiredTotal = desiredBody.roundToInt() + bottom
        val height = if (MeasureSpec.getMode(heightMeasureSpec) == MeasureSpec.AT_MOST) {
            minOf(desiredTotal, MeasureSpec.getSize(heightMeasureSpec)).coerceAtLeast(bottom)
        } else desiredTotal
        keyboard.measure(
            MeasureSpec.makeMeasureSpec((width - paddingLeft - paddingRight).coerceAtLeast(0), MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY),
        )
        setMeasuredDimension(width, height)
    }

    private fun screenSides(): Pair<Float, Float> {
        val window = context.getSystemService(WindowManager::class.java)
        val w: Int
        val h: Int
        if (Build.VERSION.SDK_INT >= 30) {
            val bounds = window.currentWindowMetrics.bounds
            w = bounds.width()
            h = bounds.height()
        } else {
            val metrics = DisplayMetrics()
            @Suppress("DEPRECATION") window.defaultDisplay.getRealMetrics(metrics)
            w = metrics.widthPixels
            h = metrics.heightPixels
        }
        val lo = min(w, h).toFloat()
        val hi = max(w, h).toFloat()
        return lo to hi
    }

    companion object {
        /** Desired usable body height (excluding the bottom inset), in pixels. */
        internal fun bodyHeightPx(
            availableWidthPx: Float, screenPx: Float, landscape: Boolean, density: Float,
        ): Float =
            if (landscape) minOf(190f * density, screenPx * 0.515f, availableWidthPx * (324f / 390f))
            else SelectricLayout.phoneHeight(availableWidthPx, screenPx)
    }
}
