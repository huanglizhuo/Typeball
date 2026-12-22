package com.clothpath.typeball.ime

import android.content.Context
import android.os.Build
import android.util.DisplayMetrics
import android.view.WindowManager
import android.widget.FrameLayout
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.clothpath.typeball.core.SelectricLayout
import com.clothpath.typeball.keyboard.TypistKeyboardContainerView
import kotlin.math.roundToInt

/**
 * Sizes the keyboard: the iOS phone height for the keys, plus the navigation bar inset below
 * them, which only the housing covers.
 */
class KeyboardFrame(context: Context, private val keyboard: TypistKeyboardContainerView) : FrameLayout(context) {
    private var bottom = 0

    init {
        addView(keyboard)
        ViewCompat.setOnApplyWindowInsetsListener(this) { _, insets ->
            val bars = insets.getInsets(
                WindowInsetsCompat.Type.navigationBars() or WindowInsetsCompat.Type.displayCutout(),
            )
            bottom = bars.bottom
            keyboard.bottomClearance = bars.bottom / resources.displayMetrics.density
            setPadding(bars.left, 0, bars.right, 0)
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
        val width = MeasureSpec.getSize(widthMeasureSpec)
        val body = SelectricLayout.phoneHeight((width - paddingLeft - paddingRight).toFloat(), screenHeight().toFloat())
        val height = body.roundToInt() + bottom
        keyboard.measure(
            MeasureSpec.makeMeasureSpec(width - paddingLeft - paddingRight, MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY),
        )
        setMeasuredDimension(width, height)
    }

    private fun screenHeight(): Int {
        val window = context.getSystemService(WindowManager::class.java)
        if (Build.VERSION.SDK_INT >= 30) return window.maximumWindowMetrics.bounds.height()
        val metrics = DisplayMetrics()
        @Suppress("DEPRECATION") window.defaultDisplay.getRealMetrics(metrics)
        return metrics.heightPixels
    }
}
