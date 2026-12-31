package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LandscapeGeometryTest {
    @Test
    fun compactLandscapeKeybedKeepsProportionsAndBallInsideBay() {
        for ((w, h, safe) in listOf(
            Triple(844f, 190f, 12f), Triple(952f, 214f, 24f), Triple(740f, 180f, 0f), Triple(568f, 160f, 0f),
        )) {
            val raw = SelectricLayout(LayoutSize(w, h), safe)
            assertTrue(raw.landscapeCompact)
            val barH = minOf(28f, raw.bed.maxY * 0.18f)
            val layout = raw.copy(
                bar = raw.bar.copy(height = barH),
                bed = raw.bed.copy(y = barH, height = raw.bed.maxY - barH),
            )
            val bed = SelectricLayout.Keybed.forDisplay(layout.bed.size, true, false, layout.landscapeCompact)
            assertTrue(bed.compactLandscape)
            assertFalse(bed.showsBadge)
            assertTrue(bed.usesVerticalBands)
            assertEquals(layout.bed.width / 2f, bed.bay.minX + bed.bay.width / 2f, 0.01f)
            assertTrue(bed.bay.minX >= 0f && bed.bay.maxX <= layout.bed.width + 0.01f)
            assertTrue(bed.bay.maxY < bed.keys[0].minY)
            assertTrue(bed.keys[31].maxY <= layout.bed.height + 0.01f)
            assertTrue("key height ${bed.keys[0].height}", bed.keys[0].height >= 21f)
            assertTrue("key width ${bed.keys[0].width}", bed.keys[0].width <= 62f)
            assertEquals(layout.bed.width / 2f, (bed.keys[0].minX + bed.keys[9].maxX) / 2f, 0.01f)
            assertTrue(kotlin.math.abs(bed.keys[0].width - bed.keys[9].width) < 0.001f)
            for (f in listOf(0f, 0.5f, 1f)) {
                val c = bed.carriage(f)
                val e = bed.elementFrame
                val ballTop = c.minY + e.minY
                val ballBottom = ballTop + e.height
                assertTrue(ballTop >= bed.bay.minY - 0.001f)
                assertTrue(ballBottom <= bed.bay.maxY + 0.001f)
            }
        }
    }
}
