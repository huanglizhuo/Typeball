package com.clothpath.typeball.host

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.DictionaryStatus
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyboardLayout
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.core.ShiftState
import com.clothpath.typeball.data.Engines
import com.clothpath.typeball.data.KeyboardSettings
import com.clothpath.typeball.data.isDark
import com.clothpath.typeball.keyboard.Art
import com.clothpath.typeball.keyboard.CandidateGridView
import com.clothpath.typeball.keyboard.LabelView
import com.clothpath.typeball.keyboard.SelectricKeycap
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** R25: 深色键盘。 */
@RunWith(AndroidJUnit4::class)
class KeyboardDarkTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val prefs = context.getSharedPreferences(KeyboardSettings.SUITE_NAME, Context.MODE_PRIVATE)
    private val saved = HashMap<String, String?>()
    private var scenario: ActivityScenario<TrialActivity>? = null

    @Before
    fun setUp() {
        for (key in listOf("clothtype.theme", "clothtype.language")) saved[key] = prefs.getString(key, null)
        night(false)
        context.deleteDatabase(DRAFT)
    }

    @After
    fun tearDown() {
        scenario?.close()
        night(false)
        for ((key, value) in saved) prefs.edit().putString(key, value).commit()
        context.deleteDatabase(DRAFT)
    }

    private fun night(on: Boolean) {
        val command = "cmd uimode night " + if (on) "yes" else "no"
        ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand(command))
            .use { it.readBytes() }
    }

    private fun open(theme: KeyboardTheme): ActivityScenario<TrialActivity> {
        KeyboardSettings(context).theme = theme
        KeyboardSettings(context).language = InputLanguage.CHINESE
        val intent = Intent(context, TrialActivity::class.java).putExtra(TrialActivity.DRAFT, DRAFT)
        val launched = ActivityScenario.launch<TrialActivity>(intent)
        scenario = launched
        waitFor(launched, "pinyin engine") { Engines.status == DictionaryStatus.READY && controller.pinyin != null }
        return launched
    }

    private fun waitFor(page: ActivityScenario<TrialActivity>, what: String, done: TrialActivity.() -> Boolean) {
        val deadline = SystemClock.uptimeMillis() + 60_000
        var ready = false
        while (!ready && SystemClock.uptimeMillis() < deadline) {
            page.onActivity { ready = it.done() }
            if (!ready) SystemClock.sleep(100)
        }
        assertTrue(what, ready)
    }

    private fun TrialActivity.preedit(): String {
        fun find(view: View): LabelView? = if ((view as? LabelView)?.resourceId == "pinyin.preedit") view as LabelView
        else (view as? ViewGroup)?.let { g -> (0 until g.childCount).firstNotNullOfOrNull { find(g.getChildAt(it)) } }
        return find(container)!!.text
    }

    private fun grid(view: View): CandidateGridView? = view as? CandidateGridView
        ?: (view as? ViewGroup)?.let { group -> (0 until group.childCount).firstNotNullOfOrNull { grid(group.getChildAt(it)) } }

    @Test
    fun themeAndSystemChooseTheLook() {
        val light = Configuration.UI_MODE_NIGHT_NO
        val dark = Configuration.UI_MODE_NIGHT_YES
        assertFalse(KeyboardTheme.SYSTEM.isDark(light))
        assertTrue(KeyboardTheme.SYSTEM.isDark(dark))
        assertFalse(KeyboardTheme.LIGHT.isDark(light))
        assertFalse(KeyboardTheme.LIGHT.isDark(dark))
        assertTrue(KeyboardTheme.DARK.isDark(light))
        assertTrue(KeyboardTheme.DARK.isDark(dark))
    }

    /** The page is kept, so the keyboard keeps everything it holds. */
    @Test
    fun aSystemChangeWhileOpenKeepsTheKeyboard() {
        val page = open(KeyboardTheme.SYSTEM)
        lateinit var activity: TrialActivity
        page.onActivity {
            activity = it
            it.controller.handleKey("n")
            it.controller.handleKey("i")
            assertEquals("ni", it.preedit())
            assertFalse(it.container.colors.dark)
        }
        night(true)
        waitFor(page, "dark") { container.colors.dark }
        page.onActivity {
            assertSame(activity, it)
            assertEquals("ni", it.preedit())
            it.controller.handleKey("numbers")
        }
        var kept: Any? = null
        page.onActivity { kept = KeyboardLayout.rows(it.controller.engine.page, it.controller.engine.shift, it.controller.language) }
        night(false)
        waitFor(page, "light") { !container.colors.dark }
        page.onActivity {
            assertSame(activity, it)
            assertEquals(kept, KeyboardLayout.rows(it.controller.engine.page, it.controller.engine.shift, it.controller.language))
            it.controller.handleKey("letters")
            it.controller.handleKey("shift")
            kept = it.controller.engine.shift
            assertFalse(kept == ShiftState.OFF)
        }
        night(true)
        waitFor(page, "dark again") { container.colors.dark }
        page.onActivity { assertEquals(kept, it.controller.engine.shift) }
    }

    @Test
    fun aChangeInThePanelShowsAtOnce() {
        // The page starts dark by its own override; 跟随系统 must still mean the system's light.
        val page = open(KeyboardTheme.DARK)
        page.onActivity {
            assertTrue(it.container.colors.dark)
            it.container.onSettingsTap!!.invoke()
            for ((theme, dark) in listOf(KeyboardTheme.LIGHT to false, KeyboardTheme.DARK to true, KeyboardTheme.SYSTEM to false)) {
                it.container.actions.onTheme!!.invoke(theme)
                assertEquals(theme.name, dark, it.container.colors.dark)
                assertEquals(theme.name, dark, it.container.panel!!.dark)
                // A new colour must not take the grid's lines away.
                assertTrue(theme.name, grid(it.container)!!.dividerHeight > 0)
            }
        }
        night(true)
        waitFor(page, "follows the system again") { container.colors.dark }
    }

    @Test
    fun everyLightPieceHasADarkOneOfTheSameSize() {
        val directory = Art.DIRECTORY
        fun size(path: String) = BitmapFactory.Options().let { options ->
            options.inJustDecodeBounds = true
            context.assets.open(path).use { BitmapFactory.decodeStream(it, null, options) }
            options.outWidth to options.outHeight
        }
        val names = context.assets.list(directory)!!
            .filter { it.endsWith(".png") && (it.startsWith("housing") || it.startsWith("key-")) }
        assertEquals(4, names.size) // R52：三条键帽和一张素机壳
        for (name in names) assertEquals(name, size("$directory/$name"), size("$directory/dark/$name"))
    }

    @Test
    fun onlyTheSetInUseIsHeld() {
        val page = open(KeyboardTheme.LIGHT)
        fun held() = (Art.cached + SelectricKeycap.cached).filter { "/window-" !in it && "/nameplate" !in it }
        waitFor(page, "light art") { held().any { "/key-ivory" in it } }
        page.onActivity { it.container.actions.onTheme!!.invoke(KeyboardTheme.DARK) }
        waitFor(page, "dark art") { held().any { "/dark/key-ivory" in it } && held().any { "/dark/housing" in it } }
        page.onActivity { assertTrue(held().toString(), held().all { "/dark/" in it }) }
        page.onActivity { it.container.actions.onTheme!!.invoke(KeyboardTheme.LIGHT) }
        waitFor(page, "light art again") { held().any { "/key-ivory" in it } }
        page.onActivity { assertTrue(held().toString(), held().none { "/dark/" in it }) }
    }

    private companion object {
        const val DRAFT = "keyboard-dark-test.sqlite"
    }
}
