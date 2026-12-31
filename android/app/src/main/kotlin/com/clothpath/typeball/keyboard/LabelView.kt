package com.clothpath.typeball.keyboard

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.drawable.Drawable
import android.text.TextPaint
import android.text.TextUtils
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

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
            icon?.setTint(value or OPAQUE)
            invalidate()
        }
    /** Makes a secondary button: a rounded backing of this colour, as wide as the content. 0 is none. */
    var chip = 0
        set(value) {
            field = value
            invalidate()
        }
    /** Leads a [chip]'s text; tinted with [color]. */
    var icon: Drawable? = null
        set(value) {
            field = value
            value?.setTint(color or OPAQUE)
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
        paint.textAlign = if (chip != 0) Paint.Align.LEFT else if (centered) Paint.Align.CENTER else Paint.Align.LEFT
        // A chip keeps clear of its slot's edges, and pads its content.
        val density = resources.displayMetrics.density
        val inset = if (chip != 0) 4 * density else 0f
        val pad = if (chip != 0) 7 * density else 0f
        val iconSize = if (icon != null) textSize * 1.15f else 0f
        val lead = if (icon != null) iconSize + 3 * density else 0f
        val room = this.width - 2 * (inset + pad) - lead
        if (width > room && room > 0) {
            size *= max(minimumScale, room / width)
            font.apply(paint, size)
            if (paint.measureText(text) > room + 0.5f) {
                shown = TextUtils.ellipsize(text, paint, room, truncation).toString()
            }
        }
        val centerY = top + height / 2
        var x = if (centered) this.width / 2f else 0f
        val fade = if (dimsWhenPressed && isPressed) 5 else 1
        if (chip != 0) {
            val content = lead + paint.measureText(shown)
            val left = (this.width - content) / 2f
            val half = min(textSize * 1.9f, height * 0.66f) / 2
            paint.color = chip
            paint.alpha = paint.alpha / fade
            canvas.drawRoundRect(left - pad, centerY - half, left + content + pad, centerY + half, 6 * density, 6 * density, paint)
            paint.color = color
            x = left + lead
            icon?.let {
                val iconTop = (centerY - iconSize / 2).roundToInt()
                it.setBounds(left.roundToInt(), iconTop, (left + iconSize).roundToInt(), iconTop + iconSize.roundToInt())
                it.alpha = paint.alpha / fade
                it.draw(canvas)
            }
        }
        paint.alpha = paint.alpha / fade
        canvas.drawText(shown, x, font.baseline(centerY, size), paint)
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

    private companion object {
        const val OPAQUE = 0xff000000.toInt()
    }
}
