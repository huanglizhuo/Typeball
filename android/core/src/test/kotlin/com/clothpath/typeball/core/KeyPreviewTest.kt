package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.min

class KeyPreviewTest {
    private fun frame(x: Float, y: Float, w: Float, h: Float, bar: Float = 38f) =
        SelectricLayout.keyPreviewFrame(LayoutRect(x, y, w, h), 390f, bar)

    private fun same(expected: LayoutRect, actual: LayoutRect) {
        assertEquals("$actual", expected.minX, actual.minX, 0.001f)
        assertEquals("$actual", expected.minY, actual.minY, 0.001f)
        assertEquals("$actual", expected.width, actual.width, 0.001f)
        assertEquals("$actual", expected.height, actual.height, 0.001f)
    }

    @Test
    fun sizePlacementAndTheStepsWhenShortOfRoom() {
        // Room to spare: 1.3 × the width, 1.15 × the height, centred, 4 above.
        same(LayoutRect(95.5f, 150f, 52f, 46f), frame(101.5f, 200f, 40f, 40f))
        // Both caps: at least 40 wide, at most 52 high.
        same(LayoutRect(90f, 144f, 40f, 52f), frame(100f, 200f, 20f, 60f))
        // Moved inside the edges without resizing.
        assertEquals(3f, frame(4f, 200f, 30f, 40f).minX, 0.001f)
        assertEquals(390f - 3f - 40f, frame(360f, 200f, 30f, 40f).minX, 0.001f)
        // The gap shrinks first, then the height, not below 32, then the key is covered.
        same(LayoutRect(95.5f, 38f, 52f, 46f), frame(101.5f, 86f, 40f, 40f))
        same(LayoutRect(95.5f, 38f, 52f, 40f), frame(101.5f, 78f, 40f, 40f))
        same(LayoutRect(95.5f, 38f, 52f, 32f), frame(101.5f, 60f, 40f, 40f))
    }

    @Test
    fun everyKeyStaysInsideAndOffTheCandidateBar() {
        val screens = listOf(320f to 568f, 360f to 800f, 375f to 667f, 390f to 844f, 430f to 932f)
            .map { (w, h) -> LayoutSize(w, SelectricLayout.phoneHeight(w, h)) } + LayoutSize(844f, 164f)
        for (size in screens) for (sideKey in listOf(true, false)) {
            val layout = SelectricLayout(size, 0f)
            for (key in SelectricLayout.Keybed(layout.bed.size, sideKey).keys.filter { !it.isEmpty }) {
                val face = LayoutRect(key.minX + layout.bed.minX, key.minY + layout.bed.minY, key.width, key.height)
                val plate = SelectricLayout.keyPreviewFrame(face, size.width, layout.bar.maxY)
                val case = "$size $face -> $plate"
                assertTrue(case, plate.minX >= 3 - 0.001f && plate.maxX <= size.width - 3 + 0.001f)
                assertTrue(case, plate.minY >= layout.bar.maxY - 0.001f && plate.maxY <= size.height)
                // Landscape keys are so low that the unreduced plate is already under 32.
                assertTrue(case, plate.height >= min(32f, 1.15f * face.height) - 0.001f)
                // It covers its own key only when 32 does not fit between the bar and the key.
                if (face.minY - layout.bar.maxY >= 32) assertTrue(case, plate.maxY <= face.minY + 0.001f)
            }
        }
    }
}
