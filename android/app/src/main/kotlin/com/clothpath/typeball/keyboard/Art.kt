package com.clothpath.typeball.keyboard

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.fonts.Font
import android.graphics.fonts.FontFamily
import android.graphics.fonts.FontStyle
import android.os.Build
import android.view.View
import com.clothpath.typeball.R
import com.clothpath.typeball.core.LayoutRect
import com.clothpath.typeball.data.TypewriterSkin
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.floor
import kotlin.math.roundToInt

/** iOS `rgb` literals. */
internal fun rgb(value: Int, alpha: Float = 1f): Int = (value and 0xffffff) or ((alpha * 255).roundToInt() shl 24)

/** The shared artwork. Decoded once per process, at its own pixel size. */
internal object Art {
    private val cache = ConcurrentHashMap<String, Bitmap>()

    /** R25: the dark set is in `dark/`; the carriage window is the same art in both. */
    fun path(skin: TypewriterSkin, name: String, dark: Boolean): String =
        skin.artwork(if (dark && !name.startsWith("window-")) "dark/$name" else name, "png")

    fun load(context: Context, skin: TypewriterSkin, name: String, dark: Boolean = false): Bitmap {
        val path = path(skin, name, dark)
        return cache.computeIfAbsent(path) {
            context.assets.open(path).use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inScaled = false })!! }
        }
    }

    /** The paths in [paths] that belong to the set of the other mode. */
    fun otherSet(paths: Collection<String>, dark: Boolean) =
        paths.filter { "/window-" !in it && ("/dark/" in it) != dark }

    /**
     * R25: only the art of the mode in use stays. Nothing is recycled: a view may still
     * draw a bitmap it holds.
     */
    fun keep(dark: Boolean) {
        for (path in otherSet(cache.keys.toList(), dark)) cache.remove(path)
        SelectricKeycap.keep(dark)
    }

    val cached: Set<String> get() = cache.keys.toSet()

    /** Decodes off the main thread what the first frame draws, so that a cold keyboard does not wait for it. */
    fun preload(context: Context, dark: Boolean) {
        Thread({
            Paint().measureText("中") // the CJK font file, read on first use
            val skin = TypewriterSkin.selectric(context.assets)
            for (name in FIRST_FRAME) load(context, skin, name, dark).prepareToDraw()
        }, "keyboard-art").start()
    }

    // ponytail: a list by hand; a piece missing from it is only decoded late, on the main thread.
    private val FIRST_FRAME = listOf(
        "key-ivory", "housing", "key-home", "key-shift", "key-mode", "key-globe", "key-space", "key-return",
        "window-carrier", "window-ribbon"
    )
}

internal fun bitmapPaint() = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)

internal fun RectF.set(rect: LayoutRect, density: Float) =
    set(rect.minX * density, rect.minY * density, rect.maxX * density, rect.maxY * density)

/**
 * A UIKit font: our typeface with the iOS line metrics, so that centred text keeps the
 * iOS baseline whatever the substitute font says about itself.
 */
internal class IosFont(val typeface: Typeface, private val ascender: Float, private val descender: Float, val widthScale: Float = 1f) {
    /** Baseline for a line centred on [centerY]. */
    fun baseline(centerY: Float, size: Float) = centerY + (ascender - descender) / 2 * size

    fun apply(paint: Paint, size: Float) {
        paint.typeface = typeface
        paint.textSize = size
        paint.textScaleX = widthScale
    }

    companion object {
        private var legendFace: Typeface? = null

        /** Helvetica Neue Medium. */
        fun legend(context: Context) = IosFont(
            legendFace ?: mediumArimo(context).also { legendFace = it }, 0.975f, 0.217f
        )

        // Arimo at 500 draws visibly lighter than Helvetica Neue Medium. Calibrated by ink
        // coverage against the iOS screenshots; the weight is the knob.
        private fun mediumArimo(context: Context): Typeface {
            val axis = "'wght' 640"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val font = Font.Builder(context.resources, R.font.arimo).setFontVariationSettings(axis).setWeight(640).build()
                return Typeface.CustomFallbackBuilder(FontFamily.Builder(font).build())
                    .setStyle(FontStyle(640, FontStyle.FONT_SLANT_UPRIGHT)).build()
            }
            return Paint().run {
                typeface = context.resources.getFont(R.font.arimo)
                fontVariationSettings = axis
                typeface
            }
        }

        // San Francisco. widthScale calibrates Roboto's advance widths to it.
        val regular = IosFont(Typeface.create("sans-serif", Typeface.NORMAL), 0.952f, 0.241f)
        // Small Roboto Latin runs narrower than SF Text.
        val preedit = IosFont(regular.typeface, 0.952f, 0.241f, 1.08f)
        val semibold = IosFont(Typeface.create("sans-serif-medium", Typeface.NORMAL), 0.952f, 0.241f)
        val bold = IosFont(Typeface.create("sans-serif", Typeface.BOLD), 0.952f, 0.241f, 1.04f)
    }
}

/** UIAccessibility.isReduceMotionEnabled: the system's "remove animations". */
internal val reduceMotion: Boolean get() = !ValueAnimator.areAnimatorsEnabled()

/** CACurrentMediaTime(): monotonic seconds, the clock of Choreographer frame times. */
internal fun mediaTime(): Double = System.nanoTime() / 1e9

/** Lays a child out on a fractional-pixel frame, as UIKit would. */
internal fun View.place(left: Float, top: Float, width: Float, height: Float) {
    val l = floor(left).toInt()
    val t = floor(top).toInt()
    val w = width.roundToInt()
    val h = height.roundToInt()
    measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
    layout(l, t, l + w, t + h)
    translationX = left - l
    translationY = top - t
}

internal fun Canvas.drawArt(bitmap: Bitmap, into: RectF, paint: Paint) = drawBitmap(bitmap, null, into, paint)
