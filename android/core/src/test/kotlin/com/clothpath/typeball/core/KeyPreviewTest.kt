package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyPreviewTest {
    private fun frame(x: Float, y: Float, pane: LayoutRect? = null) =
        SelectricLayout.keyPreviewFrame(LayoutRect(x, y, 30f, 40f), 390f, pane)

    private fun same(expected: LayoutRect, actual: LayoutRect) {
        assertEquals("$actual", expected.minX, actual.minX, 0.001f)
        assertEquals("$actual", expected.minY, actual.minY, 0.001f)
        assertEquals("$actual", expected.width, actual.width, 0.001f)
        assertEquals("$actual", expected.height, actual.height, 0.001f)
    }

    @Test
    fun oneSizeAboveTheKeyInsideTheEdges() {
        same(LayoutRect(93f, 147f, 44f, 50f), frame(100f, 200f))
        assertEquals(3f, frame(4f, 200f).minX, 0.001f)
        assertEquals(390f - 3 - 44, frame(360f, 200f).minX, 0.001f)
        assertEquals(0f, frame(100f, 20f).minY, 0.001f)
    }

    @Test
    fun movesOffTheGlassToTheNearerSideOrElseTheOther() {
        // Pane 70 wide: centres must be (70 + 44) / 2 + 1 = 58 apart.
        fun pane(mid: Float) = LayoutRect(mid - 35, 40f, 70f, 40f)
        // Key centre 115, plate top 47: over the glass.
        assertEquals(130f - 58 - 22, frame(100f, 100f, pane(130f)).minX, 0.001f)
        assertEquals(100f + 58 - 22, frame(100f, 100f, pane(100f)).minX, 0.001f)
        // No room on the nearer side: the other one.
        assertEquals(40f + 58 - 22, frame(10f, 100f, pane(40f)).minX, 0.001f)
        assertEquals(350f - 58 - 22, frame(350f, 100f, pane(350f)).minX, 0.001f)
        // Below the glass, or well aside, it stays over its key.
        assertEquals(93f, frame(100f, 200f, pane(115f)).minX, 0.001f)
        assertEquals(93f, frame(100f, 100f, pane(300f)).minX, 0.001f)
    }

    @Test
    fun everyKeyStaysInside() {
        val screens = listOf(320f to 568f, 360f to 800f, 375f to 667f, 390f to 844f, 430f to 932f)
            .map { (w, h) -> LayoutSize(w, SelectricLayout.phoneHeight(w, h)) } + LayoutSize(844f, 164f)
        for (size in screens) for (sideKey in listOf(true, false)) {
            val layout = SelectricLayout(size, 0f)
            val bed = SelectricLayout.Keybed(layout.bed.size, sideKey)
            for (key in bed.keys.filter { !it.isEmpty }) for (at in listOf(0f, 0.5f, 1f)) {
                val face = LayoutRect(key.minX + layout.bed.minX, key.minY + layout.bed.minY, key.width, key.height)
                val glass = bed.pane(at)
                val pane = LayoutRect(glass.minX + layout.bed.minX, glass.minY + layout.bed.minY, glass.width, glass.height)
                val plate = SelectricLayout.keyPreviewFrame(face, size.width, pane)
                val case = "$size $face $at -> $plate"
                assertTrue(case, plate.minX >= 3 - 0.001f && plate.maxX <= size.width - 3 + 0.001f)
                assertTrue(case, plate.minY >= 0 && plate.maxY <= size.height)
                assertTrue(case, plate.width == 44f && plate.height == 50f)
            }
        }
    }
}
