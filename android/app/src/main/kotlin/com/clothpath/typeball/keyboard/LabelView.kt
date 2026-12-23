package com.clothpath.typeball.keyboard

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.text.TextPaint
import android.text.TextUtils
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import kotlin.math.max

/** A UILabel / title button: UIKit baseline, shrink-to-fit and truncation. */
internal class LabelView(context: Context) : View(context) {
    private val paint = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG)

    var text: String = ""
        set(value) {
            if (field == value) return
            field = value
            contentDescription = value.ifEmpty { null }
            invalidate()
        }
    var color = -0x1000000
        set(value) {
            field = value
            invalidate()
        }
    var font = IosFont.regular

    /** In pixels. */
    var textSize = 0f
        set(value) {
            field = value
            invalidate()
        }
    var minimumScale = 1f
    var truncation = TextUtils.TruncateAt.END
    var centered = true
    var struck = false

    /** Where the text is centred, in pixels from the top; the whole view if null. */
    var textArea: Pair<Float, Float>? = null

    /** UIButton(type: .system) fades while held. */
    var dimsWhenPressed = false

    var resourceId: String? = null

    fun measureText(): Float {
        font.apply(paint, textSize)
        return paint.measureText(text)
    }

    override fun onDraw(canvas: Canvas) {
        if (text.isEmpty()) return
        font.apply(paint, textSize)
        var size = textSize
        var shown = text
        val width = paint.measureText(text)
        val (top, height) = textArea ?: (0f to this.height.toFloat())
        paint.color = color
        paint.isStrikeThruText = struck
        paint.textAlign = if (centered) Paint.Align.CENTER else Paint.Align.LEFT
        val x = if (centered) this.width / 2f else 0f
        if (width > this.width && this.width > 0) {
            size *= max(minimumScale, this.width / width)
            font.apply(paint, size)
            if (paint.measureText(text) > this.width + 0.5f) {
                shown = TextUtils.ellipsize(text, paint, this.width.toFloat(), truncation).toString()
            }
        }
        if (dimsWhenPressed && isPressed) paint.alpha = paint.alpha / 5
        canvas.drawText(shown, x, font.baseline(top + height / 2, size), paint)
    }

    override fun drawableStateChanged() {
        super.drawableStateChanged()
        if (dimsWhenPressed) invalidate()
    }

    override fun getAccessibilityClassName(): CharSequence =
        if (isClickable) "android.widget.Button" else "android.widget.TextView"

    override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
        super.onInitializeAccessibilityNodeInfo(info)
        resourceId?.let { info.viewIdResourceName = it }
    }
}
