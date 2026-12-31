package com.clothpath.typeball.keyboard

import android.view.View
import android.view.ViewGroup
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.roundToInt

class CandidateGridStartTest {
    private fun labels(view: View): List<LabelView> {
        val own = if (view is LabelView && view.visibility == View.VISIBLE) listOf(view) else emptyList()
        return own + if (view is ViewGroup) (0 until view.childCount).flatMap { labels(view.getChildAt(it)) } else emptyList()
    }

    @Test
    fun lastCandidateClearsNavigationControlsWithSmallOrFullInsets() = KeyboardHost().use { host ->
        val container = host.container()
        val grid = findGrid(container)!!
        val words = List(90) { "字$it" }
        var picked = -1
        host.run {
            container.systemDock = true
            container.onPinyinCandidate = { picked = it }
            container.setPinyin("zi", words, false)
            container.setCandidateGrid(true)
        }
        for (inset in listOf(24f, 48f)) {
            host.run { container.bottomClearance = inset }
            host.idle()
            host.run {
                // Scroll the list as a finger does. ListView selection can stay on a
                // focusable row instead of scrolling to the requested adapter index.
                repeat(grid.count) {
                    if (grid.canScrollVertically(1)) grid.scrollListBy(grid.height / 2)
                }
                assertEquals("last row with inset $inset", grid.count - 1, grid.lastVisiblePosition)
                val last = labels(grid).first { it.resourceId == "pinyin.grid.${words.lastIndex}" }
                val bottom = grid.y + (last.parent as View).y + last.bottom
                val clearance = (container.height - bottom) / container.resources.displayMetrics.density
                assertEquals("inset $inset", 48f, clearance, 1f)
                picked = -1
                last.performClick()
                assertEquals(words.lastIndex, picked)
            }
        }
    }

    @Test
    fun gridStartsAtFirstUnshownBarCandidateAndKeepsOriginalIndices() = KeyboardHost().use { host ->
        val words = (0 until 30).map { "candidate word $it" }
        lateinit var container: TypistKeyboardContainerView
        lateinit var grid: CandidateGridView
        container = host.container(324f)
        host.run {
            container.setPinyin("ni", words, false)
        }
        host.idle()
        host.run {
            grid = findGrid(container)!!
            container.setCandidateGrid(true)
        }
        host.idle()

        host.run {
            val start = grid.startIndex
            assertTrue("expected bar overflow, start=$start", start > 0)
            assertTrue("expected bar to scroll back to start", containerScrollX(container) == 0)

            val visible = labels(grid).filter { it.resourceId?.startsWith("pinyin.grid.") == true && it.text.isNotEmpty() }
            val indices = visible.map { it.resourceId!!.removePrefix("pinyin.grid.").toInt() }.sorted()
            assertEquals("visible indices come from $start", (start until start + indices.size).toList(), indices)

            // 左边缘都在 5 等分列线上，第一格不是首选时无高亮。
            val columnWidth = grid.width / 5f
            for (label in visible) {
                val relativeLeft = label.left + (label.parent as View).left
                val columns = relativeLeft / columnWidth
                assertTrue("left $relativeLeft not on column line ($columns)", abs(columns - columns.roundToInt()) < 0.05f)
            }
            val first = visible.first { it.resourceId == "pinyin.grid.$start" }
            assertEquals(false, first.isSelected)

            var picked = -1
            container.onPinyinCandidate = { picked = it }
            val target = visible.first { it.resourceId == "pinyin.grid.${start + 1}" }
            target.performClick()
            assertEquals(start + 1, picked)

            // 加载更多起点不变。
            val more = words + (30 until 45).map { "candidate word $it" }
            container.setPinyin("ni", more, true)
            assertEquals(start, grid.startIndex)

            // 候选栏放得下全部候选时从 0 开始。
            container.setCandidateGrid(false)
            container.setPinyin("ni", listOf("one", "two"), false)
            container.setCandidateGrid(true)
        }
        host.idle()
        host.run {
            assertEquals(0, grid.startIndex)
            val first = labels(grid).first { it.resourceId == "pinyin.grid.0" }
            assertTrue(first.isSelected)
        }
    }

    private fun findGrid(view: View): CandidateGridView? = if (view is CandidateGridView) view
    else if (view is ViewGroup) (0 until view.childCount).firstNotNullOfOrNull { findGrid(view.getChildAt(it)) } else null

    private fun containerScrollX(container: View): Int {
        val row = findHorizontalScroll(container) ?: return -1
        return row.scrollX
    }

    private fun findHorizontalScroll(view: View): android.widget.HorizontalScrollView? =
        if (view is android.widget.HorizontalScrollView) view
        else if (view is ViewGroup) (0 until view.childCount).firstNotNullOfOrNull { findHorizontalScroll(view.getChildAt(it)) } else null
}
