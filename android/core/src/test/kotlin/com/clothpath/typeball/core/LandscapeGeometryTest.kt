package com.clothpath.typeball.core

import org.junit.Assert.assertNull
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LandscapeGeometryTest {
    @Test
    fun aTallPhoneLandscapeGivesTheRowFortyAndKeepsRowsAtThirtyFiveAndAHalf() {
        val layout = SelectricLayout(LayoutSize(821f, 190f), 0f).displayed()
        val bed = SelectricLayout.Keybed.forDisplay(layout.bed.size, compactLandscape = true)
        assertEquals(40f, bed.bay.height, 0.01f)
        assertEquals(bed.candidateSlot.width, bed.bay.width, 0.001f)
        assertEquals(SelectricLayout.Keybed.elementRadius * SelectricLayout.Keybed.cameraSpan * bed.bay.height / 56, bed.elementFrame.height, 0.001f)
        assertEquals(35.5f, bed.keys[10].minY - bed.keys[0].minY, 0.01f)
        assertEquals(44f, layout.bar.maxY, 0.01f)
    }

    @Test
    fun compactLandscapeKeybedKeepsProportionsAndBallInsideBay() {
        for ((w, h, safe) in listOf(
            Triple(844f, 190f, 12f), Triple(952f, 214f, 24f), Triple(740f, 180f, 0f), Triple(568f, 160f, 0f),
        )) {
            val raw = SelectricLayout(LayoutSize(w, h), safe)
            assertTrue(raw.landscapeCompact)
            val layout = raw.displayed()
            val bed = SelectricLayout.Keybed.forDisplay(layout.bed.size, true, false, layout.landscapeCompact)
            assertTrue(bed.compactLandscape)
            assertNull(bed.nameplate)
            assertTrue(bed.usesVerticalBands)
            // R49：机芯右缘对齐 P 键、左边是等宽的候选条，两者同排且不重叠。
            val slot = bed.candidateSlot
            assertEquals(bed.keys[9].maxX, bed.bay.maxX, 0.01f)
            assertEquals(slot.width, bed.bay.width, 0.001f)
            assertEquals(SelectricLayout.Keybed.elementRadius * SelectricLayout.Keybed.cameraSpan * bed.bay.height / 56, bed.elementFrame.height, 0.001f)
            assertEquals(0f, bed.pane(0f).minX, 0.001f)
            assertEquals(bed.bay.width, bed.pane(1f).maxX, 0.001f)
            assertEquals(bed.keys[0].minX, slot.minX, 0.01f)
            assertEquals(bed.bay.minX - 6f, slot.maxX, 0.01f)
            assertEquals(bed.bay.height, slot.height, 0.01f)
            assertEquals(layout.bar.maxY, layout.bed.minY + bed.bay.maxY, 0.01f)
            assertTrue("bar width ${slot.width}", slot.width >= 200f)
            assertTrue(bed.bay.minX >= 0f && bed.bay.maxX <= layout.bed.width + 0.01f)
            assertTrue(bed.bay.maxY < bed.keys[0].minY)
            assertTrue(bed.keys[31].maxY <= layout.bed.height + 0.01f)
            assertTrue("key height ${bed.keys[0].height}", bed.keys[0].height >= 21f)
            assertTrue("key width ${bed.keys[0].width}", bed.keys[0].width <= 65f)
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
