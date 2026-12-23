package com.clothpath.typeball.keyboard

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import androidx.core.graphics.ColorUtils
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.LayoutSize
import com.clothpath.typeball.core.SelectricLayout
import com.clothpath.typeball.data.TypewriterSkin
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** R26.2: the language on the space bar keeps 4.5:1 on the cap, light and dark, up and down. */
@RunWith(AndroidJUnit4::class)
class SpaceLegendTest {
    @Test
    fun theLanguageIsReadableOnTheSpaceBar() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val density = context.resources.displayMetrics.density
        val face = SelectricLayout.Keybed(LayoutSize(390f, 286f)).keys[SelectricLayout.Keybed.space]
        for (dark in listOf(false, true)) {
            for (depth in listOf(0f, 1f)) {
                val cap = SelectricKeycap(context, SelectricKeycap.Shape.SPACE, TypewriterSkin.selectric(context.assets))
                cap.colors = KeyboardColors.of(dark)
                cap.press(depth)
                fun pixels(legend: String): IntArray {
                    val bitmap = Bitmap.createBitmap((390 * density).toInt(), (300 * density).toInt(), Bitmap.Config.ARGB_8888)
                    cap.configure(FunctionKeyID.space, legend)
                    cap.draw(Canvas(bitmap), face, density)
                    // The middle of the face, where the legend stands.
                    val width = (60 * density).toInt()
                    val height = (16 * density).toInt()
                    return IntArray(width * height).also {
                        bitmap.getPixels(it, 0, width, (face.midX * density).toInt() - width / 2,
                            (face.midY * density).toInt() - height / 2 + (depth * density).toInt(), width, height)
                    }
                }
                val bare = pixels(" ")
                val lettered = pixels("中文")
                val contrasts = lettered.indices.filter { lettered[it] != bare[it] }.map {
                    assertTrue(Color.alpha(bare[it]) == 255)
                    ColorUtils.calculateContrast(lettered[it], bare[it])
                }.sortedDescending()
                assertTrue("dark $dark depth $depth: no ink", contrasts.size > 50)
                // Solid stroke pixels, not the single best one.
                assertTrue("dark $dark depth $depth: ${contrasts[20]}", contrasts[20] >= 4.5)
            }
        }
    }
}
