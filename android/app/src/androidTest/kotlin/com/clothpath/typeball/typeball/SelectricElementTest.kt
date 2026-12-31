package com.clothpath.typeball.typeball

import android.graphics.Bitmap
import android.graphics.Color
import android.util.Log
import android.view.TextureView
import android.view.View
import android.widget.FrameLayout
import android.widget.TextView
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.TypeWheel
import com.clothpath.typeball.core.SelectricInk
import com.clothpath.typeball.core.SelectricCharacterMap
import com.clothpath.typeball.core.SelectricSound
import com.clothpath.typeball.host.RootActivity
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import kotlin.math.abs

@RunWith(AndroidJUnit4::class)
class SelectricElementTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private lateinit var scenario: ActivityScenario<RootActivity>
    private lateinit var root: FrameLayout
    private var density = 1f

    @Before
    fun open() {
        scenario = ActivityScenario.launch(RootActivity::class.java)
        scenario.onActivity {
            density = it.resources.displayMetrics.density
            root = FrameLayout(it)
            root.setBackgroundColor(Color.rgb(192, 184, 172))
            it.setContentView(root)
        }
    }

    @After
    fun close() = scenario.close()

    private fun <T> main(block: () -> T): T {
        var result: T? = null
        instrumentation.runOnMainSync { result = block() }
        @Suppress("UNCHECKED_CAST")
        return result as T
    }

    private fun add(x: Int, y: Int, side: Int): SelectricElement = main {
        val element = SelectricElement(root.context)
        element.renderer.measure = true
        val params = FrameLayout.LayoutParams((side * density).toInt(), (side * density).toInt())
        params.leftMargin = (x * density).toInt()
        params.topMargin = (y * density).toInt()
        root.addView(element, params)
        element
    }

    private fun await(what: String, condition: () -> Boolean) {
        val end = System.currentTimeMillis() + 15_000
        while (!condition()) {
            check(System.currentTimeMillis() < end) { "Timed out: $what" }
            Thread.sleep(20)
        }
    }

    private fun settle(vararg elements: SelectricElement) {
        await("first frames") { elements.all { it.renderer.frames > 0 } }
        var last = -1
        await("quiet") {
            val now = elements.sumOf { it.renderer.frames }
            (now == last).also { last = now; Thread.sleep(200) }
        }
    }

    private fun bitmap(element: SelectricElement): Bitmap = main {
        (0 until element.childCount).map(element::getChildAt).filterIsInstance<TextureView>().single().bitmap!!
    }

    private fun opaquePixels(bitmap: Bitmap): Int {
        val pixels = IntArray(bitmap.width * bitmap.height)
        bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
        return pixels.count { Color.alpha(it) == 255 }
    }

    private fun assertSame(what: String, expected: Bitmap, actual: Bitmap, tolerance: Int = 0) {
        var differing = 0
        var worst = 0
        for (y in 0 until expected.height) for (x in 0 until expected.width) {
            val a = expected.getPixel(x, y)
            val b = actual.getPixel(x, y)
            if (a != b) differing++
            for (shift in 0..24 step 8) worst = maxOf(worst, abs((a ushr shift and 255) - (b ushr shift and 255)))
        }
        assertTrue("$what: $differing pixels differ, worst $worst", worst <= tolerance)
    }

    private fun now() = System.nanoTime() / 1e9

    // The same states, in the same order, as the iOS reference harness.
    private fun apply(state: Int, e: SelectricElement) {
        fun page(w: TypeWheel) = e.setWheel(w, animated = false)
        fun strike(key: String, elapsed: Double) {
            val t = now()
            e.select(key, t, 0.0)
            e.strike(t)
            e.advance(t + elapsed)
        }
        when (state) {
            1 -> strike("A", 0.044)
            2 -> strike("A", 0.096)
            3 -> strike("A", 0.180)
            4 -> e.select("Q", now(), 0.0)
            5 -> strike("M", 0.044)
            6 -> page(TypeWheel.NUMBERS)
            7 -> { page(TypeWheel.NUMBERS); strike("1", 0.044) }
            8 -> { page(TypeWheel.NUMBERS); strike("&", 0.044) }
            9 -> page(TypeWheel.SYMBOLS)
            10 -> { page(TypeWheel.SYMBOLS); strike("=", 0.044) }
            11 -> { val t = now(); e.setWheel(TypeWheel.NUMBERS, true); e.advance(t + 0.055) }
            12 -> { val t = now(); e.setWheel(TypeWheel.NUMBERS, true); e.advance(t + 0.195) }
            13 -> { val t = now(); e.select("A", t, 0.1); e.advance(t + 0.05) }
            14 -> { val t = now(); e.select("A", t, 0.0); e.backspace("XP", t); e.advance(t + 0.044) }
            15 -> strike("P", 0.044)
        }
    }

    /** Writes one PNG per state to files/typeball for comparison with iOS. */
    @Test
    fun rendersEveryState() {
        val count = 16
        val small = listOf(0, 1, 6, 7, 9, 10)
        val elements = (0 until count).map { add(7 + it % 3 * 128, 50 + it / 3 * 122, 120) } +
            small.indices.map { add(8 + it * 62, 780, 52) }
        settle(*elements.toTypedArray())
        main { elements.forEachIndexed { i, e -> apply(if (i < count) i else small[i - count], e) } }
        settle(*elements.toTypedArray())
        Thread.sleep(500)

        val directory = File(instrumentation.targetContext.filesDir, "typeball").apply { mkdirs() }
        elements.forEachIndexed { i, element ->
            assertEquals("GL errors in $i", 0, element.renderer.errors)
            val image = bitmap(element)
            // 11、12 是换球途中旧球已沉下去的画面，球在机芯窗下沿之下，画面大面积透明是正常的。
            if (i != 11 && i != 12) assertTrue("state $i is blank", opaquePixels(image) > image.width * image.height / 3)
            File(directory, "$i.png").outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
        // What SurfaceFlinger actually composites (premultiplied edges over the background).
        val screen = instrumentation.uiAutomation.takeScreenshot()
        File(directory, "screen.png").outputStream().use { screen.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    @Test
    fun bareWheelSeparatesBlueSteelFromWarmType() {
        val element = add(0, 50, 120)
        main { element.showsLoupe = false }
        settle(element)
        assertEquals(0, element.renderer.errors)
        val image = bitmap(element)
        val directory = File(instrumentation.targetContext.filesDir, "typeball").apply { mkdirs() }
        File(directory, "bare.png").outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }

        // Sample the type rows, excluding the cap. Check area, not exact texels,
        // so this also catches a build that overlays the neutral shared probes.
        var steel = 0
        var nickel = 0
        for (y in image.height / 3 until image.height * 2 / 3) {
            for (x in image.width / 5 until image.width * 4 / 5) {
                val pixel = image.getPixel(x, y)
                val warmth = Color.red(pixel) - Color.blue(pixel)
                if (warmth < -10) steel++
                if (warmth > 10 && Color.red(pixel) > 120) nickel++
            }
        }
        val area = image.width * image.height / 5
        assertTrue("steel area: $steel / $area", steel > area / 3)
        assertTrue("nickel area: $nickel / $area", nickel > area / 16)
    }

    @Test
    fun fallsBackToTextWhenArtCannotLoad() {
        val element = main {
            SelectricElement(root.context, "missing").also { root.addView(it, FrameLayout.LayoutParams(300, 300)) }
        }
        fun label() = (0 until element.childCount).map(element::getChildAt).filterIsInstance<TextView>().single()
        await("fallback") { main { label().visibility == View.VISIBLE } }
        main {
            assertEquals("T", label().text)
            element.select("Q", now(), 0.0)
            assertEquals("Q", label().text)
        }
    }

    @Test
    fun animatesOnDemandAndSurvivesSurfaceAndContextLoss() {
        val added = System.nanoTime()
        val element = add(20, 100, 52)
        await("first frame") { element.renderer.frames > 0 }
        Log.i("TypeballTest", "first frame after ${(System.nanoTime() - added) / 1_000_000} ms")
        settle(element)
        val renderer = element.renderer

        // Idle: nothing is drawn.
        val idle = renderer.frames
        Thread.sleep(500)
        assertEquals(idle, renderer.frames)

        // A keystroke, a page exchange and a backspace, driven like the keyboard's display link.
        val sounds = ArrayList<SelectricSound>()
        val times = ArrayList<Long>()
        fun run(action: () -> Unit) {
            main { action() }
            val start = now()
            while (main { element.advance(now()); element.isAnimating }) {
                Thread.sleep(16)
                times.add(renderer.lastDrawNanos)
                check(now() - start < 2) { "Never settled" }
            }
        }
        main { element.onSound = { sounds.add(it) } }
        run {
            val t = now()
            element.select("A", t, 0.04)
            element.strike(t)
            assertNotNull(element.escapementTime)
        }
        assertNull(element.escapementTime)
        assertTrue(sounds.toString(), SelectricSound.IMPACT in sounds)
        run { element.setWheel(TypeWheel.NUMBERS, true) }
        run { element.setWheel(TypeWheel.SYMBOLS, true) }
        run { element.setWheel(TypeWheel.LETTERS, true) }
        run { element.backspace("", now()) }
        assertEquals(0f, element.dropDepth)
        settle(element)
        val before = bitmap(element)
        times.sort()
        Log.i(
            "TypeballTest",
            "draw ms over ${times.size} samples: median ${times[times.size / 2] / 1e6} " +
                "p90 ${times[times.size * 9 / 10] / 1e6} max ${times.last() / 1e6}",
        )

        // Surface destroyed and created again.
        var frames = renderer.frames
        main { root.removeView(element) }
        Thread.sleep(300)
        main { root.addView(element) }
        await("new surface") { renderer.frames > frames }
        settle(element)
        assertSame("surface", before, bitmap(element))

        // Background and foreground.
        frames = renderer.frames
        scenario.moveToState(androidx.lifecycle.Lifecycle.State.CREATED)
        Thread.sleep(500)
        scenario.moveToState(androidx.lifecycle.Lifecycle.State.RESUMED)
        settle(element)
        assertSame("surface", before, bitmap(element))

        // Lost context.
        frames = renderer.frames
        renderer.loseContextForTest()
        await("rebuilt context") { renderer.frames > frames }
        Thread.sleep(200)
        // A new context may round a few scattered pixels differently on some drivers.
        assertSame("context loss", before, bitmap(element), tolerance = 16)
        assertEquals(0, renderer.errors)
    }

    @Test
    fun resizingWhileIdleRedrawsAtTheNewSize() {
        val resized = add(0, 0, 52)
        val fresh = add(0, 250, 120)
        settle(resized, fresh)
        val frames = resized.renderer.frames
        main {
            val side = (120 * density).toInt()
            resized.layoutParams = FrameLayout.LayoutParams(side, side)
        }
        await("resized frame") { resized.renderer.frames > frames }
        settle(resized, fresh)
        assertSame("resize", bitmap(fresh), bitmap(resized), tolerance = 16)
        assertEquals(0, resized.renderer.errors)
    }

    // R23: what the renderer is told about the ink.

    private fun seconds() = System.nanoTime() / 1e9

    private fun dieSlot(key: String, wheel: TypeWheel = TypeWheel.LETTERS) = SelectricInk().select(key, wheel)!!.slot

    /** A tap as the keyboard makes it: aim at contact, strike when the key bottoms out. */
    private fun SelectricElement.type(key: String, at: Double) {
        select(key, at, 0.108)
        strike(at + 0.055)
        advance(at + 1)
    }

    private fun SelectricElement.assertInk(slot: Int, ink: Float) {
        assertEquals(slot, shownFrame.slot)
        assertEquals(ink, shownFrame.ink, 0f)
    }

    @Test
    fun cancelledPreviewRestoresLastPrintAndMissingSymbolParksTheWheel() {
        val e = add(0, 0, 100)
        main {
            val t = seconds()
            e.setWheel(TypeWheel.LETTERS, animated = false)
            e.type("a", t)
            e.preview("e", t + 2, 0.108)
            e.strike(t + 2.055)
            e.advance(t + 3)
            e.assertInk(dieSlot("e"), 0f)
            e.finishPreview(false, t + 3)
            e.advance(t + 4)
            e.assertInk(dieSlot("a"), 1f)
            e.preview("d", t + 5, 0.0)
            e.preview("$", t + 6, 0.0)
            e.finishPreview(true, t + 7)
            e.advance(t + 8)
            e.assertInk(-1, 0f)
            e.preview("1", t + 9, 0.0)
            e.finishPreview(true, t + 9)
            e.assertInk(dieSlot("1"), 1f)
        }
    }

    @Test
    fun loupeMagnifiesTheInkedDie() {
        val e = add(0, 0, 100)
        main { e.setWheel(TypeWheel.LOWERCASE, false) }

        // Lighting the die brightens its ivory face and nothing else, so the difference is the type.
        fun inkedRows(lens: Boolean): Int {
            main {
                e.showsLoupe = lens
                e.preview("d", now(), 0.0)
            }
            settle(e)
            val unlit = bitmap(e)
            main { e.finishPreview(true, now()) }
            settle(e)
            val lit = bitmap(e)
            assertEquals(lens, e.shownFrame.lens)
            fun brightness(pixel: Int) = (Color.red(pixel) + Color.green(pixel) + Color.blue(pixel)) / 3
            val half = lit.height / 4
            return (lit.height / 2 - half..lit.height / 2 + half).count { y ->
                (lit.width / 2 - half..lit.width / 2 + half).any { x ->
                    brightness(lit.getPixel(x, y)) - brightness(unlit.getPixel(x, y)) > 30
                }
            }
        }
        val bare = inkedRows(lens = false)
        val magnified = inkedRows(lens = true)
        assertTrue("inked rows: $bare bare, $magnified through the lens", bare > 0 && magnified > bare * 1.6f)
        main {
            val t = now()
            e.strike(t)
            e.advance(t + 0.044)
            assertTrue(e.shownFrame.lens)
        }
        assertEquals(0, e.renderer.errors)
    }

    @Test
    fun secureFieldNeverShowsOrRestoresItsLastDie() {
        val e = add(0, 0, 52)
        main {
            val t = now()
            e.type("a", t)
            e.secure = true
            e.assertInk(-1, 0f)
            val parked = e.shownFrame
            e.type("b", t + 2)
            e.backspace("c", t + 4)
            e.advance(t + 5)
            e.assertInk(-1, 0f)
            assertEquals(parked, e.shownFrame)
            e.secure = false
            e.assertInk(-1, 0f)
            e.type("d", t + 6)
            e.assertInk(dieSlot("d"), 1f)
        }
    }

    @Test
    fun theStruckCharacterStaysLitUntilAnotherIsSelected() {
        val element = add(0, 0, 120)
        main {
            val t = seconds()
            element.type("a", t)
            element.assertInk(dieSlot("a"), 1f)
            assertFalse(element.isAnimating)
            element.select("space", t + 2, 0.108)
            element.select("123", t + 2, 0.108)
            element.assertInk(dieSlot("a"), 1f)

            // The same die again: no unlit frame.
            element.select("a", t + 2, 0.108)
            element.assertInk(dieSlot("a"), 1f)
            element.strike(t + 2.055)
            element.advance(t + 2.12)
            element.assertInk(dieSlot("a"), 1f)
            element.advance(t + 3)

            // Another: unlit while the ball turns, lit at contact.
            element.select("b", t + 4, 0.108)
            element.assertInk(dieSlot("b"), 0f)
            element.strike(t + 4.055)
            element.advance(t + 4.06)
            element.assertInk(dieSlot("b"), 0f)
            element.advance(t + 4.108 + 0.001)
            element.assertInk(dieSlot("b"), 1f)
            element.advance(t + 5)
            element.assertInk(dieSlot("b"), 1f)
        }
    }

    @Test
    fun withoutAStrikeItIsLitAtOnceAndReturnLeavesNothingLit() {
        val element = add(0, 0, 120)
        main {
            val t = seconds()
            element.select("a", t, 0.0)
            element.assertInk(dieSlot("a"), 1f)
            element.select(FunctionKeyID.`return`, t + 1, 0.108)
            element.advance(t + 2)
            element.assertInk(-1, 0f)
        }
    }

    @Test
    fun backspaceLightsTheCharacterBeforeTheCaretOnceAimed() {
        val element = add(0, 0, 120)
        main {
            val t = seconds()
            element.type("C", t)
            element.backspace("AB", t + 2)
            element.assertInk(dieSlot("B"), 0f)
            element.advance(t + 2.04)
            element.assertInk(dieSlot("B"), 0f)
            element.advance(t + 3)
            element.assertInk(dieSlot("B"), 1f)
            element.backspace("BB", t + 4)
            element.assertInk(dieSlot("B"), 1f)
            element.advance(t + 5)
            // restore 精确区分大小写：大写球找不到小写 b，回 home 且不上墨。
            element.backspace("ab", t + 6)
            element.advance(t + 7)
            element.assertInk(-1, 0f)
        }
    }

    @Test
    fun aPageWithoutTheCharacterShowsNoneAndComingBackShowsItLit() {
        val element = add(0, 0, 120)
        main {
            val t = seconds()
            element.type("a", t)
            element.setWheel(TypeWheel.NUMBERS, animated = false)
            element.assertInk(-1, 0f)
            element.setWheel(TypeWheel.LETTERS, animated = false)
            element.assertInk(dieSlot("a"), 1f)

            // Struck while the wheel is still being exchanged: not lit before contact.
            element.setWheel(TypeWheel.NUMBERS, animated = true)
            val press = seconds()
            element.select("5", press, 0.108)
            element.strike(press + 0.02)
            element.advance(press + 0.08) // new wheel up, before contact
            element.assertInk(dieSlot("5", TypeWheel.NUMBERS), 0f)
            element.advance(press + 1)
            element.assertInk(dieSlot("5", TypeWheel.NUMBERS), 1f)
        }
    }

    // 约定 D：换球动画与刚打完的字。

    private fun SelectricElement.advanceUntilIdle(timeoutSec: Double = 2.0) {
        val start = now()
        while (isAnimating && now() - start < timeoutSec) {
            advance(now())
            Thread.sleep(8)
        }
        advance(now())
    }

    @Test
    fun oneShotStrikeLandsInkBeforeWheelDropsAndKeepsOldInkWhileSinking() {
        val element = add(0, 0, 120)
        main {
            val cell = SelectricInk().select("a", TypeWheel.LETTERS)!!
            val t = now()
            element.select("a", t, 0.108)
            element.strike(t + 0.055)
            element.advance(t + 0.06)
            element.setWheel(TypeWheel.LOWERCASE, animated = true)

            // 击打接触在 t+0.108、色带离纸约 strikeStart+0.14（t+0.204）：此前不下沉。
            element.advance(t + 0.17)
            assertEquals(0f, element.dropDepth, 0.0001f)
            assertEquals(TypeWheel.LETTERS, element.currentWheel)
            assertEquals(cell.slot, element.shownFrame.slot)
            assertEquals(1f, element.shownFrame.ink, 0.001f)
            assertTrue(element.shownFrame.offsetY > -0.01f)

            // 下沉途中仍是旧球且保持墨色；去掉随下沉的 ±90° 自转（spin 只随瞄准角变）。
            element.advance(t + 0.29)
            assertTrue(element.dropDepth > 0f)
            assertTrue(element.dropDepth < 1f)
            assertEquals(TypeWheel.LETTERS, element.shownFrame.wheel)
            assertEquals(cell.yaw, element.shownFrame.spin, 0.001f)
            assertEquals(1f, element.shownFrame.ink, 0.001f)

            // 上升段单调从沉底回到 0，不来回弹跳。
            element.advance(t + 0.34)
            val d1 = element.dropDepth
            element.advance(t + 0.38)
            val d2 = element.dropDepth
            element.advance(t + 0.42)
            val d3 = element.dropDepth
            assertTrue("$d1 $d2 $d3", d1 > d2 && d2 > d3 && d1 <= 1f && d3 >= 0f)

            element.advanceUntilIdle()
            assertEquals(TypeWheel.LOWERCASE, element.currentWheel)
            assertEquals(0f, element.dropDepth)
            assertEquals(0f, element.shownFrame.ink)
        }
    }

    @Test
    fun keyDuringExchangeCompressesItAndAlignsBeforeContact() {
        val element = add(0, 0, 120)
        main {
            element.setWheel(TypeWheel.NUMBERS, animated = false)
            val cell = SelectricCharacterMap("π", TypeWheel.SYMBOLS)!!
            val t = now()
            element.setWheel(TypeWheel.SYMBOLS, animated = true)
            element.advance(t + 0.04)
            assertTrue(element.dropDepth > 0f)

            val press = now()
            assertTrue(element.select("π", press, 0.108))
            element.strike(press + 0.01)
            // 压缩后在转动时间内完成换球并对准新字；对准（exchange.end）前不落墨。
            element.advance(press + 0.06)
            assertEquals(TypeWheel.SYMBOLS, element.currentWheel)
            assertEquals(0f, element.shownFrame.ink, 0.0001f)
            element.advanceUntilIdle()
            assertEquals(0f, element.dropDepth, 0.0001f)
            assertEquals(TypeWheel.SYMBOLS, element.shownFrame.wheel)
            assertEquals(cell.yaw, element.shownFrame.spin, 0.001f)
            assertEquals(cell.tilt, element.shownFrame.pitch, 0.001f)
            assertEquals(1f, element.shownFrame.ink, 0.001f)
        }
    }

    @Test
    fun revertingTargetBeforeSwapCancelsExchangeAndRisesInPlace() {
        val element = add(0, 0, 120)
        main {
            val t = now()
            element.setWheel(TypeWheel.NUMBERS, animated = true)
            element.advance(t + 0.06)
            assertTrue(element.dropDepth > 0.01f)
            element.setWheel(TypeWheel.LETTERS, animated = true)
            assertNull(element.pendingExchangeWheel)
            // 原地升回：dropDepth 不再涨到 1，也不换球。
            element.advance(t + 0.2)
            assertTrue(element.dropDepth < 0.5f)
            assertEquals(TypeWheel.LETTERS, element.currentWheel)
            element.advanceUntilIdle()
            assertEquals(0f, element.dropDepth)
            assertEquals(TypeWheel.LETTERS, element.currentWheel)
        }
    }

    @Test
    fun keyWithoutDieOnCurrentWheelDoesNotMoveOrStrike() {
        val element = add(0, 0, 120)
        main {
            val t = now()
            assertFalse(element.select("'", t, 0.108))
            element.strike(t + 0.01)
            element.advance(t + 0.2)
            assertEquals(0f, element.strikeDepth)
            assertFalse(element.isAnimating)
        }
    }

    @Test
    fun keyDuringRiseCompressesRiseMonotonicallyWithoutBounce() {
        val element = add(0, 0, 120)
        main {
            val t = now()
            element.setWheel(TypeWheel.NUMBERS, animated = true)
            // 已装上 numbers 球且正在升起（过了 stowed，pendingWheel 已清空）。
            element.advance(t + 0.20)
            assertEquals(TypeWheel.NUMBERS, element.currentWheel)
            assertNull(element.pendingExchangeWheel)
            val before = element.dropDepth
            assertTrue("expected mid-rise, got $before", before in 0.05f..0.95f)

            val press = t + 0.20
            assertTrue(element.select("5", press, 0.108))
            element.strike(press + 0.01)
            var prev = before
            for (step in 1..9) {
                element.advance(press + 0.012 * step)
                val d = element.dropDepth
                assertTrue("rise must not bounce back up at step $step: $prev -> $d", d <= prev + 0.0005f)
                prev = d
            }
            element.advance(press + 0.11)
            assertEquals(0f, element.dropDepth, 0.0005f)
        }
    }

    @Test
    fun backspaceDuringExchangeLeavesRestoredCharacterBlackOnNewBall() {
        val element = add(0, 0, 120)
        main {
            val t = now()
            element.setWheel(TypeWheel.NUMBERS, animated = true)
            element.advance(t + 0.05)
            assertEquals(TypeWheel.NUMBERS, element.pendingExchangeWheel)
            val cell = SelectricCharacterMap("5", TypeWheel.NUMBERS)!!
            element.backspace("a5", t + 0.06)
            element.advance(t + 1.0)
            assertEquals(cell.slot, element.shownFrame.slot)
            assertEquals(1f, element.shownFrame.ink, 0f)
            assertFalse(element.isAnimating)
        }
    }

    @Test
    fun preloadsAllFourWheelsLettersFirst() {
        assertEquals(
            listOf(TypeWheel.LETTERS, TypeWheel.LOWERCASE, TypeWheel.NUMBERS, TypeWheel.SYMBOLS),
            SelectricElement.preloadWheelsOrder,
        )
        val element = add(0, 0, 120)
        main { element.preloadWheels() }
    }
}

