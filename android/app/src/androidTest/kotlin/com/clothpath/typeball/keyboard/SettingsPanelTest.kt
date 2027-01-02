package com.clothpath.typeball.keyboard

import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.Switch
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.R
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class SettingsPanelTest {
    private fun views(view: View): List<View> {
        val own = listOf(view)
        return own + if (view is ViewGroup) (0 until view.childCount).flatMap { views(view.getChildAt(it)) } else emptyList()
    }

    private fun shown(view: View): Boolean {
        var at: View? = view
        while (at != null) {
            if (at.visibility != View.VISIBLE) return false
            at = at.parent as? View
        }
        return true
    }

    @Test
    fun hiddenClipboardGroupHidesItsHeaderTooAndClearButtonIsLive() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val clipboardTitle = context.getString(R.string.clipboard)
        var error: Throwable? = null
        instrumentation.runOnMainSync {
            try {
                val trialPanel = MachineSettingsView(context, inApp = false, clipboardList = false)
                val trialClipboard = views(trialPanel).filter { it is TextView && it.text.toString() == clipboardTitle }
                assertTrue("trial panel shows clipboard header", trialClipboard.none(::shown))

                val keyboardPanel = MachineSettingsView(context, inApp = false, clipboardList = true)
                val headers = views(keyboardPanel).filter {
                    it is TextView && it.text.toString() == clipboardTitle && ViewCompat.isAccessibilityHeading(it)
                }
                assertEquals(1, headers.size)
                assertTrue(shown(headers.first()))
                assertTrue(keyboardPanel.findViewWithTag<View>("quick.clipboard") != null)
                assertTrue(trialPanel.findViewWithTag<View>("quick.clipboard") == null)
                assertTrue(trialPanel.findViewWithTag<View>("quick.sound") != null)
                val appPanel = MachineSettingsView(context, inApp = true)
                assertTrue(appPanel.findViewWithTag<View>("quick.sound") == null)

                val clear = views(trialPanel).filterIsInstance<Button>()
                    .single { it.contentDescription?.toString() == context.getString(R.string.clear_learned) }
                assertEquals(View.ACCESSIBILITY_LIVE_REGION_POLITE, clear.accessibilityLiveRegion)

                val switches = views(trialPanel).filterIsInstance<Switch>()
                assertTrue(switches.isNotEmpty())
                val density = context.resources.displayMetrics.density
                for (sw in switches) {
                    assertEquals((22 * density).toInt(), sw.thumbDrawable.intrinsicWidth)
                    assertEquals(sw.thumbDrawable.intrinsicWidth, sw.thumbDrawable.intrinsicHeight)
                    assertEquals((38 * density).toInt(), sw.trackDrawable.intrinsicWidth)
                    assertEquals((22 * density).toInt(), sw.trackDrawable.intrinsicHeight)
                }
                val sw = switches.first().apply { isChecked = true }
                val w = (120 * density).toInt()
                val h = (60 * density).toInt()
                sw.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
                sw.layout(0, 0, w, h)
                val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                sw.draw(Canvas(bmp))
                val fromX = w - (50 * density).toInt()
                val nonClear = ArrayList<Pair<Int, Int>>()
                val white = ArrayList<Pair<Int, Int>>()
                for (y in 0 until h) for (x in fromX until w) {
                    val c = bmp.getPixel(x, y)
                    if (android.graphics.Color.alpha(c) > 0) nonClear.add(x to y)
                    if (c == android.graphics.Color.WHITE) white.add(x to y)
                }
                assertTrue(nonClear.isNotEmpty() && white.isNotEmpty())
                val trackTop = nonClear.minOf { it.second }
                val trackBottom = nonClear.maxOf { it.second }
                val whiteTop = white.minOf { it.second }
                val whiteBottom = white.maxOf { it.second }
                val whiteW = white.maxOf { it.first } - white.minOf { it.first } + 1
                val whiteH = whiteBottom - whiteTop + 1
                assertEquals((18 * density).toFloat(), whiteW.toFloat(), 3f)
                assertEquals((18 * density).toFloat(), whiteH.toFloat(), 3f)
                assertEquals((2 * density).toFloat(), (whiteTop - trackTop).toFloat(), 2f)
                assertEquals((2 * density).toFloat(), (trackBottom - whiteBottom).toFloat(), 2f)
            } catch (t: Throwable) {
                error = t
            }
        }
        error?.let { throw AssertionError("panel assertions failed", it) }
    }

    @Test
    fun switchThumbRestsEightDpFromTrackCenter() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        var error: Throwable? = null
        instrumentation.runOnMainSync {
            try {
                val panel = MachineSettingsView(context, inApp = false, clipboardList = false)
                val switches = ArrayList<Switch>()
                fun collect(view: View) {
                    if (view is Switch) switches.add(view)
                    if (view is ViewGroup) for (i in 0 until view.childCount) collect(view.getChildAt(i))
                }
                collect(panel)
                val density = context.resources.displayMetrics.density
                for (sw in switches.take(1)) {
                    val w = (200 * density).toInt()
                    val h = (60 * density).toInt()
                    sw.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
                    sw.layout(0, 0, w, h)
                    for (on in listOf(false, true)) {
                        sw.isChecked = on
                        sw.jumpDrawablesToCurrentState()
                        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                        sw.draw(Canvas(bmp))
                        val track = sw.trackDrawable.bounds
                        val trackCx = track.exactCenterX()
                        val y = track.exactCenterY().toInt()
                        // 手绘轨道宽 38dp：左内侧 (cx-17.75dp) 处必为轨道底色，内侧其余与底色不同的像素即滑块圆。
                        val trackFill = bmp.getPixel((trackCx - 17.75f * density).toInt(), y)
                        val xs = ((trackCx - 18f * density).toInt()..(trackCx + 18f * density).toInt())
                            .filter { bmp.getPixel(it, y) != trackFill }
                        val thumbCx = (xs.min() + xs.max()) / 2f
                        val expected = if (on) trackCx + 8f * density else trackCx - 8f * density
                        assertEquals("isChecked=$on 滑块圆心", expected, thumbCx, 1.5f)
                    }
                }
            } catch (t: Throwable) {
                error = t
            }
        }
        error?.let { throw AssertionError("switch thumb assertions failed", it) }
    }
}
