package com.clothpath.typeball.host

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Paint
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.TextView
import com.clothpath.typeball.R
import com.clothpath.typeball.keyboard.IosFont

/** The iOS 26 navigation bar: 54 pt with 44 pt items at its top;: page coloured, no shadow, a centred title and glass bar buttons. */
class NavigationBar(context: Context, title: String? = null) : FrameLayout(context) {
    init {
        minimumHeight = context.dp(54)
        setPadding(0, 0, 0, context.dp(10))
        clipChildren = false
        clipToPadding = false
        if (title != null) {
            addView(TextView(context).apply {
                text = title
                typeface = IosFont.semibold.typeface
                // Bar titles stay put under large text, as on iOS.
                setTextSize(TypedValue.COMPLEX_UNIT_DIP, 17f)
                setTextColor(WorkbenchStyle.ink(context))
                includeFontPadding = false
                androidx.core.view.ViewCompat.setAccessibilityHeading(this, true)
            }, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT, Gravity.CENTER))
        }
    }

    /** A leading or trailing item, 16 pt from the edge. */
    fun add(view: View, leading: Boolean, width: Int = LayoutParams.WRAP_CONTENT, height: Int = LayoutParams.WRAP_CONTENT) {
        addView(view, LayoutParams(width, height, (if (leading) Gravity.START else Gravity.END) or Gravity.CENTER_VERTICAL).apply {
            marginStart = context.dp(16)
            marginEnd = context.dp(16)
        })
    }

    /** The system back button: closes the activity. */
    fun addBack(action: () -> Unit) =
        add(glass(R.drawable.ic_chevron_backward, context.getString(R.string.back), 23f, -1.3f, action), true, context.dp(44), context.dp(44))

    /** An iOS 26 glass circle holding [icon] drawn [size] points wide. */
    fun glass(icon: Int, label: String, size: Float, shift: Float = 0f, action: () -> Unit): View =
        object : ImageView(context) {
            private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

            override fun onDraw(canvas: Canvas) {
                val dark = WorkbenchStyle.isDark(context)
                val radius = width / 2f - context.dp(0.3f)
                paint.style = Paint.Style.FILL
                paint.color = if (dark) 0xFF353D42.toInt() else 0xFFFEF9EC.toInt()
                paint.setShadowLayer(context.dp(8f), 0f, context.dp(3f), 0x0D000000)
                canvas.drawCircle(width / 2f, height / 2f, radius, paint)
                paint.clearShadowLayer()
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = context.dp(0.6f)
                paint.color = if (dark) 0x33FFFFFF else 0x2E3C3214
                canvas.drawCircle(width / 2f, height / 2f, radius, paint)
                if (isPressed) {
                    paint.style = Paint.Style.FILL
                    paint.color = 0x22808080
                    canvas.drawCircle(width / 2f, height / 2f, radius, paint)
                }
                super.onDraw(canvas)
            }

            override fun drawableStateChanged() {
                super.drawableStateChanged()
                invalidate()
            }
        }.apply {
            setImageResource(icon)
            imageTintList = ColorStateList.valueOf(if (WorkbenchStyle.isDark(context)) -1 else 0xFF0D0B0B.toInt())
            scaleType = ImageView.ScaleType.FIT_CENTER
            val inset = context.dp((44 - size) / 2)
            setPadding(inset.toInt(), inset.toInt(), inset.toInt(), inset.toInt())
            if (shift != 0f) setPadding((inset + context.dp(shift)).toInt(), inset.toInt(), (inset - context.dp(shift)).toInt(), inset.toInt())
            contentDescription = label
            isClickable = true
            isFocusable = true
            setOnClickListener { action() }
        }
}
