package com.clothpath.typeball.host

import android.content.Context
import android.content.Intent
import android.view.View
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class TrialHintTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context: Context = instrumentation.targetContext

    @After
    fun clean() {
        context.deleteDatabase(DRAFT)
    }

    @Test
    fun emptyDraftHintHidesDuringPinyinAndReturnsAfterCancel() {
        context.deleteDatabase(DRAFT)
        val intent = Intent(context, TrialActivity::class.java).putExtra(TrialActivity.DRAFT, DRAFT)
        ActivityScenario.launch<TrialActivity>(intent).use { page ->
            page.onActivity {
                val hint = it.paper.findViewWithTag<View>("trial.hint")!!
                val fill = it.paper.findViewWithTag<View>("trial.fillSample")!!
                it.paper.loadDraft("", 0, 0)
                it.container.setPinyin("", emptyList(), false)
                assertEquals(View.VISIBLE, hint.visibility)
                assertEquals(View.VISIBLE, fill.visibility)
                it.container.setPinyin("gpy", listOf("更高"), false)
                assertEquals(View.INVISIBLE, hint.visibility)
                assertEquals(View.GONE, fill.visibility)
                it.container.setPinyin("", emptyList(), false)
                assertEquals(View.VISIBLE, hint.visibility)
                assertEquals(View.VISIBLE, fill.visibility)
                it.paper.loadDraft("a", 1, 0)
                assertEquals(View.INVISIBLE, hint.visibility)
                assertEquals(View.GONE, fill.visibility)
            }
        }
    }

    private companion object {
        const val DRAFT = "trial-hint-test.sqlite"
    }
}
