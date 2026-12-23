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
import com.clothpath.typeball.core.KeyboardPage
import com.clothpath.typeball.core.SelectricCharacterMap
import com.clothpath.typeball.core.SelectricSound
import com.clothpath.typeball.data.TypewriterSkin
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
        val element = SelectricElement(root.context, TypewriterSkin.selectric(root.context.assets))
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
        fun page(p: KeyboardPage) = e.setPage(p, animated = false)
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
            6 -> page(KeyboardPage.NUMBERS)
            7 -> { page(KeyboardPage.NUMBERS); strike("1", 0.044) }
            8 -> { page(KeyboardPage.NUMBERS); strike("&", 0.044) }
            9 -> page(KeyboardPage.SYMBOLS)
            10 -> { page(KeyboardPage.SYMBOLS); strike("=", 0.044) }
            11 -> { val t = now(); e.setPage(KeyboardPage.NUMBERS, true); e.advance(t + 0.055) }
            12 -> { val t = now(); e.setPage(KeyboardPage.NUMBERS, true); e.advance(t + 0.195) }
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
            assertTrue("state $i is blank", opaquePixels(image) > image.width * image.height / 3)
            File(directory, "$i.png").outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
        // What SurfaceFlinger actually composites (premultiplied edges over the background).
        val screen = instrumentation.uiAutomation.takeScreenshot()
        File(directory, "screen.png").outputStream().use { screen.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    @Test
    fun fallsBackToTextWhenArtCannotLoad() {
        val element = main {
            val skin = TypewriterSkin.selectric(root.context.assets).copy(artDirectory = "missing")
            SelectricElement(root.context, skin).also { root.addView(it, FrameLayout.LayoutParams(300, 300)) }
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
        run { element.setPage(KeyboardPage.NUMBERS, true) }
        run { element.setPage(KeyboardPage.SYMBOLS, true) }
        run { element.setPage(KeyboardPage.LETTERS, true) }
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

    // R23: what the renderer is told about the ink.

    private fun seconds() = System.nanoTime() / 1e9

    private fun dieSlot(key: String, page: KeyboardPage = KeyboardPage.LETTERS) = SelectricCharacterMap(key, page)!!.slot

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
    fun theStruckCharacterStaysBlackUntilAnotherIsSelected() {
        val element = add(0, 0, 120)
        main {
            val t = seconds()
            element.type("a", t)
            element.assertInk(dieSlot("a"), 1f)
            assertFalse(element.isAnimating)
            element.select("space", t + 2, 0.108)
            element.select("123", t + 2, 0.108)
            element.assertInk(dieSlot("a"), 1f)

            // The same die again: no grey frame.
            element.select("a", t + 2, 0.108)
            element.assertInk(dieSlot("a"), 1f)
            element.strike(t + 2.055)
            element.advance(t + 2.12)
            element.assertInk(dieSlot("a"), 1f)
            element.advance(t + 3)

            // Another: grey while the ball turns, black at contact.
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
    fun withoutAStrikeItIsBlackAtOnceAndReturnLeavesNothingBlack() {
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
    fun backspaceBlackensTheCharacterBeforeTheCaretOnceAimed() {
        val element = add(0, 0, 120)
        main {
            val t = seconds()
            element.type("c", t)
            element.backspace("ab", t + 2)
            element.assertInk(dieSlot("b"), 0f)
            element.advance(t + 2.04)
            element.assertInk(dieSlot("b"), 0f)
            element.advance(t + 3)
            element.assertInk(dieSlot("b"), 1f)
            element.backspace("bb", t + 4)
            element.assertInk(dieSlot("b"), 1f)
            element.advance(t + 5)
            element.backspace(null, t + 6)
            element.advance(t + 7)
            element.assertInk(-1, 0f)
        }
    }

    @Test
    fun aPageWithoutTheCharacterShowsNoneAndComingBackShowsItBlack() {
        val element = add(0, 0, 120)
        main {
            val t = seconds()
            element.type("a", t)
            element.setPage(KeyboardPage.NUMBERS, animated = false)
            element.assertInk(-1, 0f)
            element.setPage(KeyboardPage.LETTERS, animated = false)
            element.assertInk(dieSlot("a"), 1f)

            // Struck while the wheel is still being exchanged: not black before contact.
            element.setPage(KeyboardPage.NUMBERS, animated = true)
            val press = seconds()
            element.select("5", press, 0.108)
            element.strike(press + 0.02)
            element.advance(press + 0.08) // new wheel up, before contact
            element.assertInk(dieSlot("5", KeyboardPage.NUMBERS), 0f)
            element.advance(press + 1)
            element.assertInk(dieSlot("5", KeyboardPage.NUMBERS), 1f)
        }
    }
}
