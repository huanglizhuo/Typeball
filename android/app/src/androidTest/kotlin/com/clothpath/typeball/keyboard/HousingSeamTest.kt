package com.clothpath.typeball.keyboard

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.LayoutSize
import com.clothpath.typeball.core.SelectricLayout
import com.clothpath.typeball.data.TypewriterSkin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.roundToInt

/** R18: no line in the enamel between the shrunk bay and the first key row (twin of the iOS test). */
@RunWith(AndroidJUnit4::class)
class HousingSeamTest {
    @Test
    fun compressedGapBandsHaveNoEnamelSeam() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val skin = TypewriterSkin.selectric(context.assets)
        val density = 3f
        // 375x667 hides the badge; 375x812 keeps it at a reduced gap.
        for ((screenHeight, safe, badge) in listOf(Triple(667f, 0f, false), Triple(812f, 34f, true))) {
            val body = SelectricLayout.phoneHeight(375f, screenHeight)
            val metrics = SelectricLayout(LayoutSize(375f, body + safe), safe)
            val kb = SelectricLayout.Keybed(metrics.bed.size)
            assertEquals(badge, kb.showsBadge)
            val chassis = SelectricChassis(context)
            chassis.setGeometry(metrics, kb)
            val bitmap = Bitmap.createBitmap(
                (375 * density).toInt(), (metrics.casting.height * density).roundToInt(), Bitmap.Config.ARGB_8888
            )
            chassis.draw(Canvas(bitmap), skin, metrics.casting, metrics.bed.maxY, safe > 0, density)
            val bayBottom = (metrics.bar.height + kb.bay.height) * density
            val topCut = (metrics.bar.height + kb.keys[0].minY - 1.6f * metrics.bar.height / 38) * density
            val rows = (ceil(bayBottom).toInt() until ceil(topCut).toInt()).filter { it + 0.5f < topCut }
            assertTrue("gap rows $rows", rows.size >= 3)
            val web = ((kb.keys[0].maxX + kb.keys[1].minX) / 2 * density).roundToInt()
            for ((label, x0) in listOf("left" to 10, "right" to bitmap.width - 18, "web" to web - 4)) {
                val means = rows.map { y ->
                    (x0 until x0 + 8).sumOf { x ->
                        val c = bitmap.getPixel(x, y)
                        Color.red(c) + Color.green(c) + Color.blue(c)
                    } / 24f
                }
                val jump = means.zipWithNext { a, b -> abs(a - b) }.max()
                assertTrue("$label jump $jump at height $screenHeight: $means", jump <= 2f)
            }
        }
    }
}
