package com.clothpath.typeball.keyboard

import android.view.View
import android.view.ViewGroup
import com.clothpath.typeball.R
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** R51: the undo button takes the third slot; the first two words stay where they are. */
class CandidateUndoTest {
    private fun views(view: View): List<View> =
        listOf(view) + if (view is ViewGroup) (0 until view.childCount).flatMap { views(view.getChildAt(it)) } else emptyList()

    @Test
    fun undoTakesTheThirdSlot() = KeyboardHost().use { host ->
        val container = host.container()
        host.run {
            val bar = views(container).filterIsInstance<CandidateBarView>().single()
            fun firstTwo() = bar.words.take(2).map { Triple(it.text, it.left, it.visibility) }
            val before = firstTwo()
            val title = container.context.getString(R.string.undo_restore, "th")
            container.showCandidateUndo("th") {}
            assertEquals(before, firstTwo())
            assertEquals(View.INVISIBLE, bar.words[2].visibility)
            assertTrue(views(bar).any { it.visibility == View.VISIBLE && it.contentDescription == title })
            container.showCandidateUndo(null) {}
            assertEquals(before, firstTwo())
            assertEquals(View.VISIBLE, bar.words[2].visibility)
            assertEquals("this", bar.words[2].text)
        }
    }
}
