package com.clothpath.typeball.keyboard

import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import com.clothpath.typeball.core.CandidateItem
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** R59: the candidate bar is one line, with hairlines drawn only between what is there. */
class CandidateLineTest {
    private fun views(view: View): List<View> =
        listOf(view) + if (view is ViewGroup) (0 until view.childCount).flatMap { views(view.getChildAt(it)) } else emptyList()

    private fun left(view: View) = IntArray(2).also(view::getLocationInWindow)[0]

    @Test
    fun pinyinHairlineAndCandidatesNeverOverlap() = KeyboardHost().use { host ->
        val container = host.container()
        val density = container.resources.displayMetrics.density
        val bar = views(container).filterIsInstance<CandidateBarView>().single()
        fun label(id: String) = views(bar).filterIsInstance<LabelView>().single { it.resourceId == id }
        for (width in listOf(320, 390, 440)) {
            host.run {
                container.layoutParams = FrameLayout.LayoutParams((width * density).toInt(), container.height)
                container.setPinyin("zhongguorenminyinhangzhongguore", listOf("中国人民银行", "中国", "种"), false)
            }
            host.idle()
            host.run {
                val preedit = label("pinyin.preedit")
                val first = label("pinyin.candidate.0")
                val line = left(bar) + bar.hairlines().single()
                assertTrue("$width preedit", preedit.width <= 0.45f * 364.6f * bar.width / 390 + 1)
                assertTrue("$width before the line", left(preedit) + preedit.width <= line)
                assertTrue("$width after the line", left(first) >= line)
                assertEquals(View.INVISIBLE, bar.settings.visibility)
                container.setPinyin("", emptyList(), false)
                assertEquals(View.VISIBLE, bar.settings.visibility)
            }
        }
    }

    @Test
    fun noHairlineBesideAnEmptySlot() = KeyboardHost().use { host ->
        val container = host.container()
        val bar = views(container).filterIsInstance<CandidateBarView>().single()
        for ((words, lines) in listOf(emptyList<String>() to 0, listOf("a") to 0, listOf("a", "b") to 1, listOf("a", "b", "c") to 2)) {
            host.run { container.setCandidateItems(words.map { CandidateItem(it, 0, it) }, null) }
            host.idle()
            host.run { assertEquals("$words", lines, bar.hairlines().size) }
        }
    }
}
