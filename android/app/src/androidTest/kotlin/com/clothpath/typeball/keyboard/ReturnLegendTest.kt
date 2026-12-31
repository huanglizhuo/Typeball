package com.clothpath.typeball.keyboard

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.LayoutSize
import com.clothpath.typeball.core.SelectricLayout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * R19.2: every R12 legend fits the narrower return key on a 320 dp screen. R53 caps the legend's room at
 * 0.72 of the key, as iOS does, so only the three-character ones may shrink, and only a little.
 */
@RunWith(AndroidJUnit4::class)
class ReturnLegendTest {
    @Test
    fun everyLegendFitsAt320Dp() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val cap = SelectricKeycap(context, SelectricKeycap.Shape.ENTER)
        val density = context.resources.displayMetrics.density
        val canvas = Canvas(Bitmap.createBitmap((320 * density).toInt(), (300 * density).toInt(), Bitmap.Config.ARGB_8888))
        for (screenHeight in listOf(568f, 640f)) {
            val height = SelectricLayout.phoneHeight(320f, screenHeight)
            val bed = SelectricLayout(LayoutSize(320f, height), 0f).bed.size
            val face = SelectricLayout.Keybed(bed).keys[31]
            for (legend in listOf("发送", "搜索", "前往", "完成", "下一项", "上一项", "加入", "路线", "继续", "呼叫")) {
                cap.configure(FunctionKeyID.`return`, legend)
                cap.draw(canvas, face, density, unit = 320f / 390)
                val on = "$legend on ${face.width} x ${face.height} dp: ${cap.legendScale}"
                if (legend.length < 3) assertEquals(on, 1f, cap.legendScale) else assertTrue(on, cap.legendScale >= 0.9f)
            }
        }
    }
}
