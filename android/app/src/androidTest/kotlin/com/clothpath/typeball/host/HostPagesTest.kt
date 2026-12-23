package com.clothpath.typeball.host

import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.TextView
import androidx.test.core.app.ActivityScenario
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HostPagesTest {

    @Test
    fun pagesShowTheirTitles() {
        assertShows(RootActivity::class.java, "试打台", "中文拼音 · 英文", "启用键盘")
        assertShows(GuideActivity::class.java, "启用指南", "启用键盘", "切换到 Typeball", "试一试")
        // The section titles are drawn, not TextViews (MachineSettingsView).
        assertShows(SettingsActivity::class.java, "设置")
    }

    @Test
    fun guidePracticeFieldReportsSuccess() {
        ActivityScenario.launch(GuideActivity::class.java).use { scenario ->
            scenario.onActivity {
                val root = it.window.decorView
                val success = root.findViewWithTag<View>("guide.success")
                assertEquals(View.GONE, success.visibility)
                root.findViewWithTag<EditText>("guide.practice.field").setText("你好")
                assertEquals(View.VISIBLE, success.visibility)
            }
        }
    }

    private fun assertShows(page: Class<out android.app.Activity>, vararg wanted: String) {
        ActivityScenario.launch(page).use { scenario ->
            scenario.onActivity { activity ->
                val shown = texts(activity.window.decorView)
                wanted.forEach { assertTrue("${page.simpleName} lacks $it in $shown", it in shown) }
            }
        }
    }

    private fun texts(view: View): List<String> = when (view) {
        is TextView -> listOf(view.text.toString())
        is ViewGroup -> (0 until view.childCount).flatMap { texts(view.getChildAt(it)) }
        else -> emptyList()
    }
}
