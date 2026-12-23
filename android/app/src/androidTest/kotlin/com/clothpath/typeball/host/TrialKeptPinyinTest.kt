package com.clothpath.typeball.host

import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import androidx.lifecycle.Lifecycle
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.DictionaryStatus
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.data.Engines
import com.clothpath.typeball.data.KeyboardSettings
import com.clothpath.typeball.keyboard.LabelView
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** R14 on the trial page: 切去别的 App 再回来恢复拼音；切换系统键盘或清空文稿不留旧拼音。 */
@RunWith(AndroidJUnit4::class)
class TrialKeptPinyinTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val prefs = context.getSharedPreferences(KeyboardSettings.SUITE_NAME, Context.MODE_PRIVATE)
    private var previousLanguage: String? = null
    private var scenario: ActivityScenario<TrialActivity>? = null

    @Before
    fun setUp() {
        previousLanguage = prefs.getString("clothtype.language", null)
        KeyboardSettings(context).language = InputLanguage.CHINESE
        context.deleteDatabase(DRAFT)
    }

    @After
    fun tearDown() {
        scenario?.close()
        scenario = null
        prefs.edit().putString("clothtype.language", previousLanguage).commit()
        context.deleteDatabase(DRAFT)
    }

    private fun open(): ActivityScenario<TrialActivity> {
        val launched = ActivityScenario.launch<TrialActivity>(
            Intent(context, TrialActivity::class.java).putExtra(TrialActivity.DRAFT, DRAFT)
        )
        scenario = launched
        val deadline = SystemClock.uptimeMillis() + 60_000
        var ready = false
        while (!ready && SystemClock.uptimeMillis() < deadline) {
            launched.onActivity { activity ->
                ready = Engines.status == DictionaryStatus.READY && activity.controller.pinyin != null
            }
            if (!ready) SystemClock.sleep(100)
        }
        assertTrue("pinyin engine did not load", ready)
        return launched
    }

    private fun find(view: View, matches: (View) -> Boolean): View? = if (matches(view)) view else
        (view as? ViewGroup)?.let { group -> (0 until group.childCount).firstNotNullOfOrNull { find(group.getChildAt(it), matches) } }

    private fun preedit(activity: TrialActivity): String {
        val label = find(activity.container) { (it as? LabelView)?.resourceId == "pinyin.preedit" } as LabelView
        return label.text.toString()
    }

    private fun compose(page: ActivityScenario<TrialActivity>) {
        page.onActivity { activity ->
            activity.paper.loadDraft("ab", 2, 0)
            activity.controller.handleKey("n")
            activity.controller.handleKey("i")
            assertEquals("ni", preedit(activity))
        }
    }

    private fun roundTripBackground(page: ActivityScenario<TrialActivity>) {
        page.moveToState(Lifecycle.State.CREATED)
        Thread.sleep(500)
        page.moveToState(Lifecycle.State.RESUMED)
        InstrumentationRegistry.getInstrumentation().waitForIdleSync()
    }

    @Test
    fun pinyinReturnsAfterBackgroundingAndResume() {
        val page = open()
        compose(page)
        roundTripBackground(page)
        page.onActivity { activity ->
            assertEquals("ni", preedit(activity))
            assertEquals("ab", activity.editor.text.toString())
            val candidate = find(activity.container) {
                (it as? LabelView)?.resourceId?.startsWith("pinyin.candidate.") == true && it.text.toString() == "你"
            }
            assertTrue("candidate 你 shown for ni", candidate != null)
        }
    }

    @Test
    fun systemKeyboardSwitchDoesNotRestoreStalePinyin() {
        val page = open()
        compose(page)
        page.onActivity { activity ->
            activity.options().first { it.title == "切换系统键盘" }.action()
        }
        roundTripBackground(page)
        page.onActivity { activity ->
            activity.options().first { it.title == "返回打字机键盘" }.action()
        }
        roundTripBackground(page)
        page.onActivity { activity ->
            assertEquals("", preedit(activity))
            assertEquals("ab", activity.editor.text.toString())
        }
    }

    @Test
    fun clearAndUndoDoesNotBringBackStalePinyin() {
        val page = open()
        compose(page)
        page.onActivity { activity ->
            activity.clearManuscript()
            assertEquals("", activity.editor.text.toString())
            activity.undoClearButton.performClick()
            assertEquals("ab", activity.editor.text.toString())
        }
        roundTripBackground(page)
        page.onActivity { activity ->
            assertEquals("", preedit(activity))
            assertEquals("ab", activity.editor.text.toString())
        }
    }

    private companion object {
        const val DRAFT = "trial-keep-pinyin-test.sqlite"
    }
}
