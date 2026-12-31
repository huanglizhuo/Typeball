package com.clothpath.typeball.host

import android.content.Context
import android.view.View
import android.view.ViewGroup
import androidx.lifecycle.Lifecycle
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.DictionaryStatus
import com.clothpath.typeball.core.FuzzyPinyin
import com.clothpath.typeball.data.Engines
import com.clothpath.typeball.data.KeyboardSettings
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith

/** The Chinese rows of the settings page. */
@RunWith(AndroidJUnit4::class)
class SettingsChineseTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext

    private fun find(view: View, description: String): View? {
        // The row's title reads the same as its switch: only the control takes clicks.
        if (view.contentDescription?.toString() == description && view.isClickable) return view
        if (view !is ViewGroup) return null
        return (0 until view.childCount).firstNotNullOfOrNull { find(view.getChildAt(it), description) }
    }

    private fun ActivityScenario<SettingsActivity>.click(description: String) = onActivity {
        val view = find(it.window.decorView, description)
        assertNotNull(description, view)
        view!!.performClick()
    }

    private fun ActivityScenario<SettingsActivity>.shows(description: String) = onActivity {
        assertNotNull(description, find(it.window.decorView, description))
    }

    @Test
    fun clearingTakesTwoTapsAndLeavingDisarms() {
        ActivityScenario.launch(SettingsActivity::class.java).use { page ->
            val end = System.currentTimeMillis() + 60_000
            var ready = false
            while (!ready && System.currentTimeMillis() < end) {
                instrumentation.runOnMainSync { ready = Engines.status == DictionaryStatus.READY }
                Thread.sleep(50)
            }
            page.click("清除已学词语")
            page.shows("再点一次确认清除")
            page.moveToState(Lifecycle.State.CREATED)
            page.moveToState(Lifecycle.State.RESUMED)
            page.shows("清除已学词语")

            page.click("清除已学词语")
            page.click("再点一次确认清除")
            page.shows("已清除")
            Thread.sleep(2500)
            page.shows("清除已学词语")
        }
    }

    @Test
    fun keyPreviewRowSitsBelowHapticsAndIsStored() {
        val settings = KeyboardSettings(context)
        val saved = settings.keyPreviewEnabled
        try {
            settings.keyPreviewEnabled = true
            ActivityScenario.launch(SettingsActivity::class.java).use { page ->
                page.shows("按键预览")
                page.onActivity { activity ->
                    val h = android.graphics.Rect().also(find(activity.window.decorView, "按键震动")!!::getGlobalVisibleRect)
                    val p = android.graphics.Rect().also(find(activity.window.decorView, "按键预览")!!::getGlobalVisibleRect)
                    org.junit.Assert.assertTrue("$h above $p", h.bottom <= p.top + 2 && p.top - h.bottom < h.height())
                }
                page.click("按键预览")
            }
            settings.reload()
            assertEquals(false, settings.keyPreviewEnabled)
        } finally {
            settings.keyPreviewEnabled = saved
        }
    }

    @Test
    fun loupeSwitchPersistsAcrossRecreation() {
        val settings = KeyboardSettings(context)
        val saved = settings.loupeEnabled
        try {
            settings.loupeEnabled = true
            ActivityScenario.launch(SettingsActivity::class.java).use { page ->
                page.click("显示放大镜")
                page.recreate()
                page.onActivity {
                    val toggle = find(it.window.decorView, "显示放大镜") as android.widget.CompoundButton
                    assertEquals(false, toggle.isChecked)
                }
            }
            settings.reload()
            assertEquals(false, settings.loupeEnabled)
        } finally {
            settings.loupeEnabled = saved
        }
    }

    @Test
    fun soundAndHapticsRowsAreAdjacentAndStored() {
        val prefs = context.getSharedPreferences(KeyboardSettings.SUITE_NAME, Context.MODE_PRIVATE)
        val settings = KeyboardSettings(context)
        val sound = settings.soundEnabled
        val haptics = settings.hapticsEnabled
        try {
            settings.soundEnabled = true
            settings.hapticsEnabled = true
            ActivityScenario.launch(SettingsActivity::class.java).use { page ->
                page.shows("按键音")
                page.shows("按键震动")
                page.onActivity { activity ->
                    assertNull(find(activity.window.decorView, "击键音效"))
                    val soundView = find(activity.window.decorView, "按键音")!!
                    val hapticView = find(activity.window.decorView, "按键震动")!!
                    val s = android.graphics.Rect().also(soundView::getGlobalVisibleRect)
                    val h = android.graphics.Rect().also(hapticView::getGlobalVisibleRect)
                    org.junit.Assert.assertTrue(s.bottom <= h.top + 2)
                }
                page.click("按键音")
                page.click("按键震动")
            }
            settings.reload()
            assertEquals(false, settings.soundEnabled)
            assertEquals(false, settings.hapticsEnabled)
            assertEquals(false, prefs.getBoolean("clothtype.soundEnabled", true))
            assertEquals(false, prefs.getBoolean("clothtype.hapticsEnabled", true))
        } finally {
            settings.soundEnabled = sound
            settings.hapticsEnabled = haptics
        }
    }

    @Test
    fun switchesAreStored() {
        val prefs = context.getSharedPreferences(KeyboardSettings.SUITE_NAME, Context.MODE_PRIVATE)
        val settings = KeyboardSettings(context)
        val learns = settings.learnsWords
        val fuzzy = settings.fuzzyPinyin
        try {
            settings.learnsWords = true
            settings.fuzzyPinyin = emptySet()
            ActivityScenario.launch(SettingsActivity::class.java).use { page ->
                page.click("记住选过的词")
                page.click("n / l 不分")
                page.click("平翘舌 z/zh c/ch s/sh")
            }
            assertEquals(false, settings.learnsWords)
            assertEquals("zl", prefs.getString("clothtype.fuzzyPinyin", null))
            assertEquals(setOf(FuzzyPinyin.ZCS, FuzzyPinyin.NL), settings.fuzzyPinyin)
        } finally {
            settings.learnsWords = learns
            settings.fuzzyPinyin = fuzzy
        }
    }
}
