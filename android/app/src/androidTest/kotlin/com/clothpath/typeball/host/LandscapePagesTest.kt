package com.clothpath.typeball.host

import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.view.View
import android.view.ViewGroup
import android.widget.ScrollView
import android.widget.TextView
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.R
import com.clothpath.typeball.keyboard.MachineSettingsView
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LandscapePagesTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val draftDb = "landscape-test-draft.sqlite"
    private var scenario: ActivityScenario<TrialActivity>? = null

    @After
    fun tearDown() {
        scenario?.close()
        context.deleteDatabase(draftDb)
    }

    private fun idle(ms: Long = 350) {
        instrumentation.waitForIdleSync()
        Thread.sleep(ms)
        instrumentation.waitForIdleSync()
    }

    @Test
    fun trialRotationKeepsInstanceTextAndCaretAndFitsPaperAboveKeyboard() {
        val intent = Intent(context, TrialActivity::class.java).putExtra(TrialActivity.DRAFT, draftDb)
        val sc = ActivityScenario.launch<TrialActivity>(intent)
        scenario = sc
        var first: TrialActivity? = null
        sc.onActivity { a ->
            first = a
            a.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
        idle()
        sc.onActivity { a ->
            a.editor.setText("你好世界 abcdef")
            a.editor.setSelection(4)
            a.editor.requestFocus()
        }
        idle()
        sc.onActivity { a -> a.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE }
        idle(700)
        sc.onActivity { a ->
            assertSame(first, a)
            assertEquals("你好世界 abcdef", a.editor.text.toString())
            assertEquals(4, a.editor.selectionStart)
            val density = a.resources.displayMetrics.density
            assertTrue("landscape compact toolbar", a.toolbar.compactLandscape)
            assertTrue("paper height ${a.paper.height}px", a.paper.height >= 80 * density)
            val paperLoc = IntArray(2).also { a.paper.getLocationOnScreen(it) }
            val keyLoc = IntArray(2).also { a.container.getLocationOnScreen(it) }
            assertTrue("paper bottom ${paperLoc[1] + a.paper.height} above keyboard top ${keyLoc[1]}",
                paperLoc[1] + a.paper.height <= keyLoc[1] + 3)
        }
        sc.onActivity { a -> a.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT }
        idle(700)
        sc.onActivity { a ->
            assertSame(first, a)
            assertEquals("你好世界 abcdef", a.editor.text.toString())
            assertTrue(!a.toolbar.compactLandscape)
            assertTrue(a.paper.height >= 150 * a.resources.displayMetrics.density)
        }
    }

    @Test
    fun otherPagesLayOutInLandscapeWithoutClipping() {
        for (cls in listOf(RootActivity::class.java, GuideActivity::class.java, SettingsActivity::class.java)) {
            val sc = ActivityScenario.launch(cls)
            sc.onActivity { it.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE }
            idle(500)
            sc.onActivity { activity ->
                val root = activity.window.decorView
                assertTrue(root.width > root.height)
                val texts = walk(root).filterIsInstance<TextView>().map { it.text.toString() }
                when (cls) {
                    RootActivity::class.java -> assertTrue(texts.contains(activity.getString(R.string.home_start)))
                    GuideActivity::class.java -> {
                        assertTrue(walk(root).any { it.tag == "guide.practice.field" })
                        assertTrue((findScrollView(root)?.height ?: 0) > 0)
                    }
                    SettingsActivity::class.java -> assertTrue(walk(root).any { it is MachineSettingsView })
                }
            }
            sc.close()
        }
    }

    private fun walk(v: View): List<View> =
        listOf(v) + if (v is ViewGroup) (0 until v.childCount).flatMap { walk(v.getChildAt(it)) } else emptyList()

    private fun findScrollView(v: View): ScrollView? {
        if (v is ScrollView) return v
        if (v is ViewGroup) for (i in 0 until v.childCount) findScrollView(v.getChildAt(i))?.let { return it }
        return null
    }
}
