package com.clothpath.typeball.host

import android.view.View
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.test.core.app.ActivityScenario
import com.clothpath.typeball.R
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class GuideStatusTest {
    private fun stateDescriptions(view: View): List<String> {
        val own = ViewCompat.getStateDescription(view)?.toString()?.let { listOf(it) } ?: emptyList()
        return own + if (view is android.view.ViewGroup) (0 until view.childCount).flatMap { stateDescriptions(view.getChildAt(it)) } else emptyList()
    }

    @Test
    fun threeStatusesMapToExpectedStepsAndRenderWithoutFading() {
        assertEquals(
            listOf(StepPhase.CURRENT, StepPhase.UPCOMING, StepPhase.UPCOMING),
            guidePhases(KeyboardStatus.DISABLED),
        )
        assertEquals(
            listOf(StepPhase.DONE, StepPhase.CURRENT, StepPhase.UPCOMING),
            guidePhases(KeyboardStatus.ENABLED),
        )
        assertEquals(
            listOf(StepPhase.DONE, StepPhase.DONE, StepPhase.CURRENT),
            guidePhases(KeyboardStatus.SELECTED),
        )
        assertEquals(
            listOf(StepPhase.DONE, StepPhase.DONE, StepPhase.DONE),
            guidePhases(KeyboardStatus.SELECTED, practiceSucceeded = true),
        )

        ActivityScenario.launch(GuideActivity::class.java).use { page ->
            page.onActivity { activity ->
                val root = activity.window.decorView
                val complete = activity.getString(R.string.guide_done)
                val current = activity.getString(R.string.guide_current)
                val todo = activity.getString(R.string.guide_incomplete)
                val expected = mapOf(
                    KeyboardStatus.DISABLED to Triple(0, 1, 2),
                    KeyboardStatus.ENABLED to Triple(1, 1, 1),
                    KeyboardStatus.SELECTED to Triple(2, 1, 0),
                )
                val expectedBottomText = mapOf(
                    KeyboardStatus.DISABLED to R.string.guide_open_settings,
                    KeyboardStatus.ENABLED to R.string.guide_select_typeball,
                    KeyboardStatus.SELECTED to R.string.guide_step3_title,
                )
                for ((status, counts) in expected) {
                    activity.render(status, succeeded = false)
                    val states = stateDescriptions(root).filter { it in listOf(complete, current, todo) }
                    assertEquals(listOf(complete, current, todo).map { label -> states.count { it == label } }, listOf(counts.first, counts.second, counts.third))
                    val expectedChoose = if (status == KeyboardStatus.ENABLED) View.VISIBLE else View.GONE
                    assertEquals(expectedChoose, root.findViewWithTag<View>("guide.choose").visibility)
                    assertEquals(View.VISIBLE, root.findViewWithTag<View>("guide.openSettings").visibility)
                    val practice = root.findViewWithTag<TextView>("guide.practice")
                    assertEquals(View.VISIBLE, practice.visibility)
                    assertEquals(activity.getString(expectedBottomText.getValue(status)), practice.text.toString())
                }
                activity.render(KeyboardStatus.SELECTED, succeeded = true)
                val doneStates = stateDescriptions(root).filter { it in listOf(complete, current, todo) }
                assertEquals(listOf(3, 0, 0), listOf(complete, current, todo).map { label -> doneStates.count { it == label } })
                assertTrue(root.findViewWithTag<View>("guide.practice.field") is TextView)
            }
        }
    }
}
