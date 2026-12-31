package com.clothpath.typeball.keyboard

import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.clothpath.typeball.ime.KeyboardFrame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.roundToInt

@RunWith(AndroidJUnit4::class)
class LandscapeKeyboardTest {
    @Test
    fun landscapeBodyHeightStaysCompactAndRespectsAtMost() {
        val density = 3f
        val body427 = KeyboardFrame.bodyHeightPx(952f * density, 427f * density, true, density) / density
        assertTrue("$body427", body427 in 170f..190.5f && body427 <= 427f * 0.515f + 0.5f)
        val body390 = KeyboardFrame.bodyHeightPx(844f * density, 390f * density, true, density) / density
        assertTrue("$body390", body390 in 170f..190.5f && body390 <= 390f * 0.515f + 0.5f)

        KeyboardHost().use { host ->
            lateinit var frame: KeyboardFrame
            host.run {
                frame = KeyboardFrame(host.activity, TypistKeyboardContainerView(host.activity))
                val maxH = (150 * density).roundToInt()
                frame.measure(
                    View.MeasureSpec.makeMeasureSpec((952 * density).toInt(), View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(maxH, View.MeasureSpec.AT_MOST),
                )
            }
            assertTrue("AT_MOST honored: ${frame.measuredHeight}", frame.measuredHeight <= (150 * density).roundToInt())
        }
    }

    @Test
    fun landscapeGridSettingsAndKeycapsUseProportionsAndSingleBottomInset() {
        KeyboardHost().use { host ->
            val container = host.container(190f)
            val density = container.resources.displayMetrics.density
            host.run {
                // 与 KeyboardFrame 一致：容器总高 = 可用主体高 190dp + 底部 inset 24dp。
                container.layoutParams = FrameLayout.LayoutParams((844 * density).toInt(), (214 * density).toInt())
                container.systemDock = true
                container.bottomClearance = 24f
                container.setPinyin("ni", (0 until 40).map { "词$it" }, false)
            }
            host.idle()
            val q = container.keyboardView.keyFrame("q")!!
            assertTrue("key height ${q.height()}px", q.height() / density >= 22f)
            assertTrue("key aspect ${q.width().toFloat() / q.height()}", q.width().toFloat() / q.height() < 2.4f)
            val pinyinFirst = findAll(container).filterIsInstance<LabelView>()
                .first { it.visibility == View.VISIBLE && it.text == "词0" }
            assertTrue("landscape candidate text size ${pinyinFirst.textSize}", pinyinFirst.textSize >= 13f * density)

            host.run { container.setCandidateGrid(true) }
            host.idle()
            val grid = findAll(container).filterIsInstance<CandidateGridView>().first()
            val rows = findAll(grid).filterIsInstance<LabelView>().mapNotNull { it.parent as? View }.toSet()
            assertTrue("at least two grid rows visible, got ${rows.size}", rows.size >= 2)
            val viewportBottom = grid.bottom - grid.paddingBottom
            val clearanceDp = (container.height - viewportBottom) / density
            assertTrue("grid viewport clears nav bar by paddingBottom (no double inset): $clearanceDp dp",
                grid.paddingBottom >= 24 * density && clearanceDp >= 24f)

            host.run {
                container.setCandidateGrid(false)
                container.setSettingsPanel(true)
                container.panel!!.bottomClearance = 24f
            }
            host.idle()
            val panel = container.panel!!
            val padded = findAll(panel).any { it.paddingBottom >= (20 * density + 24 * density) - 3f }
            assertTrue("settings list bottom padding converts bottomClearance dp to px", padded)
        }
    }

    private fun findAll(view: View): List<View> {
        val own = if (view.visibility == View.VISIBLE) listOf(view) else emptyList()
        return own + if (view is ViewGroup) (0 until view.childCount).flatMap { findAll(view.getChildAt(it)) } else emptyList()
    }
}
