package com.clothpath.typeball.keyboard

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.LayoutRect
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.abs

/** 键面单字符主字按实际字墨水平居中，角标不动。 */
@RunWith(AndroidJUnit4::class)
class KeycapLegendTest {
    @Test
    fun fullwidthPunctuationInkIsHorizontallyCenteredOnKeyFace() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val density = 3f
        val face = LayoutRect(12f, 12f, 36f, 44f)
        val width = ((face.width + 20f) * density).toInt()
        val height = ((face.height + 20f) * density).toInt()

        for ((id, mark) in listOf("，" to "，", "。" to "。", "：" to "：", "［" to "［")) {
            val plain = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val withMark = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val capPlain = SelectricKeycap(context, SelectricKeycap.Shape.IVORY)
            val capMark = SelectricKeycap(context, SelectricKeycap.Shape.IVORY)
            capPlain.configure(id, "", null)
            capMark.configure(id, mark, null)
            capPlain.draw(Canvas(plain), face, density)
            capMark.draw(Canvas(withMark), face, density)

            var minX = width
            var maxX = -1
            for (y in 0 until height) {
                for (x in 0 until width) {
                    if (plain.getPixel(x, y) != withMark.getPixel(x, y)) {
                        if (x < minX) minX = x
                        if (x > maxX) maxX = x
                    }
                }
            }
            assertTrue("$mark produced no legend pixels", maxX >= minX)
            val inkCenter = (minX + maxX) / 2f
            val faceCenter = face.midX * density
            assertTrue("$mark ink center $inkCenter vs face center $faceCenter", abs(inkCenter - faceCenter) <= 2.5f)
        }
    }
}
