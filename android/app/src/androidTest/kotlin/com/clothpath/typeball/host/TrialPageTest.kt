package com.clothpath.typeball.host

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.util.Log
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.roundToInt

@RunWith(AndroidJUnit4::class)
class TrialPageTest {
    private val context: Context = InstrumentationRegistry.getInstrumentation().targetContext
    private val scenarios = ArrayList<ActivityScenario<TrialActivity>>()

    @Before
    @After
    fun deleteDraft() {
        scenarios.forEach { it.close() }
        scenarios.clear()
        context.deleteDatabase(DRAFT)
    }

    private fun open(): ActivityScenario<TrialActivity> {
        val intent = Intent(context, TrialActivity::class.java).putExtra(TrialActivity.DRAFT, DRAFT)
        return ActivityScenario.launch<TrialActivity>(intent).also {
            scenarios.add(it)
            Thread.sleep(800)
        }
    }

    private fun ActivityScenario<TrialActivity>.on(action: TrialActivity.() -> Unit) {
        onActivity { it.action() }
        InstrumentationRegistry.getInstrumentation().waitForIdleSync()
    }

    /** The lines and columns iOS produces for the same text. */
    @Test
    fun wrapsByCharacterAndHangsSpaces() {
        val page = open()
        page.on { paper.loadDraft(WRAPPING, 0, 0) }
        page.on {
            // Nineteen columns are the page of a 390 wide iPhone; a wider screen fits more.
            val width = (390 * resources.displayMetrics.density).roundToInt()
            paper.layout(paper.left, paper.top, paper.left + width, paper.bottom)
            val layout = editor.layout
            val lines = (0 until layout.lineCount).map { editor.text.substring(layout.getLineStart(it), layout.getLineEnd(it)) }
            assertEquals(
                listOf(
                    "The quick brown fox ", "jumps\n", "abcdefghijklmnopqrs   ", "tu\n",
                    "well-known  (ab/cd) ", "12?x yy-zz-wwwwwwww", "wwww\n", "中文换行测试：打字机纸上",
                    "的中文",
                ),
                lines,
            )
            val advance = TrialTextView.ADVANCE * resources.displayMetrics.density
            for (line in listOf(0, 2, 5)) {
                val start = layout.getLineStart(line)
                for (column in 0 until 19) {
                    assertEquals("line $line column $column", column * advance, layout.getPrimaryHorizontal(start + column), 1f)
                }
            }
            val wide = layout.getLineStart(7)
            val step = layout.getPrimaryHorizontal(wide + 2) - layout.getPrimaryHorizontal(wide + 1)
            for (column in 0 until 12) {
                assertEquals("wide column $column", column * step, layout.getPrimaryHorizontal(wide + column), 1f)
            }
        }
    }

    @Test
    fun keepsTheLineHeightAcrossClearAndUndo() {
        val page = open()
        page.on { paper.loadDraft("one\ntwo\nthree", 0, 0) }
        page.on { assertPitch() }
        page.on { clearManuscript() }
        page.on {
            assertEquals("", editor.text.toString())
            undoClearButton.performClick()
        }
        page.on {
            assertEquals("one\ntwo\nthree", editor.text.toString())
            assertPitch()
        }
    }

    @Test
    fun savesTheDraftWhenLeaving() {
        open().also { page -> page.on { paper.loadDraft("kept 中文", 2, 3) } }.close()
        val page = open()
        page.on {
            assertEquals("kept 中文", editor.text.toString())
            assertEquals(2 to 5, editor.selectionStart to editor.selectionEnd)
        }
    }

    @Test
    fun pastesAndCopiesRealText() {
        val page = open()
        page.on {
            val clipboard = getSystemService(ClipboardManager::class.java)
            clipboard.setPrimaryClip(ClipData.newHtmlText(null, "bold\n中文", "<b>bold</b><br>中文"))
            paper.loadDraft("a b", 2, 0)
            editor.onTextContextMenuItem(android.R.id.paste)
            assertEquals("a bold\n中文b", editor.text.toString())
            editor.setSelection(2, editor.text.length)
            editor.onTextContextMenuItem(android.R.id.copy)
            assertEquals("bold\n中文b", clipboard.primaryClip?.getItemAt(0)?.text.toString())
        }
    }

    /** A key on a long draft must stay well inside a frame or two. */
    @Test
    fun typesQuicklyIntoALongDraft() {
        val page = open()
        page.on { paper.loadDraft("The quick brown fox jumps over the lazy dog.\n".repeat(250), 45 * 250, 0) }
        page.on {
            val started = System.nanoTime()
            repeat(20) { editor.type("a") }
            val millis = (System.nanoTime() - started) / 20e6
            Log.i("TrialPageTest", "type on 11k characters: $millis ms")
            assertTrue("$millis ms a key", millis < 32)
        }
    }

    @Test
    fun replaysChineseByPinyin() {
        assumeTrue(Build.VERSION.SDK_INT >= 29)
        assertEquals("z", trialReplayKey("中"))
        assertEquals("w", trialReplayKey("文"))
        assertEquals("n", trialReplayKey("女"))
        assertTrue(trialReplayKey("行").single() in 'a'..'z')
        assertEquals("😀", trialReplayKey("😀"))
    }

    @Test
    fun offersSharingOnlyWithTextAndOutsideReplay() {
        val page = open()
        fun TrialActivity.share() = options().single { it.title == "分享稿纸" }
        page.on {
            assertFalse(share().enabled)
            assertFalse(toolbar.share.isEnabled)
        }
        page.on { paper.loadDraft("中文 text", 0, 0) }
        page.on {
            assertTrue(share().enabled)
            assertTrue(toolbar.share.isEnabled)
            togglePlayback()
            assertFalse(share().enabled)
            assertFalse(toolbar.share.isEnabled)
            togglePlayback()
            assertTrue(share().enabled)
            assertTrue(toolbar.share.isEnabled)
        }
    }

    @Test
    fun rendersTheWholeManuscriptForSharing() {
        val page = open()
        page.on {
            val selection = editor.selectionStart to editor.selectionEnd
            val bitmap = paper.shareBitmap("中文 mixed line，打字机。\n".repeat(60) + "最后一行 END")!!
            // Pixels of one line, after any reduction of scale.
            val line = bitmap.width / paper.sheetWidthDp * TrialTextView.LINE
            assertTrue(bitmap.width.toLong() * bitmap.height <= 16_000_000)
            assertTrue(bitmap.height > 60 * TrialTextView.LINE)
            fun ink(from: Float, to: Float) = (from.toInt() until to.toInt()).sumOf { y ->
                (bitmap.width / 6 until bitmap.width * 5 / 6).count { x -> Color.green(bitmap.getPixel(x, y)) < 90 }
            }
            // Two blank lines below the last printed one.
            assertTrue(ink(bitmap.height - 3 * line, bitmap.height - 2 * line) > 100)
            assertEquals(0, ink(bitmap.height - line, bitmap.height.toFloat()))
            assertEquals(selection, editor.selectionStart to editor.selectionEnd)
            assertNull(paper.shareBitmap("长\n".repeat(600)))
        }
    }

    private fun TrialActivity.assertPitch() {
        val layout = editor.layout
        val pitch = TrialTextView.LINE * resources.displayMetrics.density
        for (line in 1 until layout.lineCount) {
            assertEquals("line $line", pitch, (layout.getLineBaseline(line) - layout.getLineBaseline(line - 1)).toFloat(), 1f)
        }
    }

    private companion object {
        const val DRAFT = "trial-test.sqlite"
        const val WRAPPING = "The quick brown fox jumps\nabcdefghijklmnopqrs   tu\n" +
            "well-known  (ab/cd) 12?x yy-zz-wwwwwwwwwwww\n中文换行测试：打字机纸上的中文"
    }
}
