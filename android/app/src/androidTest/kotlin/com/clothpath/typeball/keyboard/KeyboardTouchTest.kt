package com.clothpath.typeball.keyboard

import android.graphics.Rect
import android.os.SystemClock
import android.view.MotionEvent
import android.view.MotionEvent.PointerCoords
import android.view.MotionEvent.PointerProperties
import android.view.View
import android.view.ViewGroup
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyboardInputEngine
import com.clothpath.typeball.core.KeyboardLayout
import com.clothpath.typeball.core.KeyboardPage
import com.clothpath.typeball.core.ShiftState
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** Injected touches against the real view: multi-touch, slide, cancel, repeat, cursor mode. */
@RunWith(AndroidJUnit4::class)
class KeyboardTouchTest {
    private lateinit var host: KeyboardHost
    private lateinit var keyboard: MechanicalKeyboardView
    private val events = ArrayList<String>()
    private val engine = KeyboardInputEngine()
    private var downTime = 0L
    private val points = LinkedHashMap<Int, Pair<Float, Float>>()

    @Before
    fun setUp() {
        host = KeyboardHost()
        keyboard = host.container().keyboardView
        host.run {
            keyboard.onKey = { events.add("key $it") }
            keyboard.onStrike = { events.add("strike $it") }
            keyboard.onLetterContact = { key, neighbor -> events.add("contact $key $neighbor") }
            keyboard.onDeleteRepeat = { events.add("repeat") }
            keyboard.onCursorMode = { events.add("cursor $it") }
            keyboard.onCursorStep = { events.add("step $it") }
        }
    }

    @After
    fun tearDown() = host.close()

    /** Laid out at both heights, so landscape needs no rotation. */
    @Test
    fun theOpenGridLeavesTheBarAFingerTall() {
        for ((height, touch, rowDp) in listOf(Triple(324f, 40, 46), Triple(164f, 32, 40))) {
            val view = host.container(height)
            host.run {
                view.setPinyin("ni", listOf("你", "尼"), false)
                view.setCandidateGrid(true)
            }
            host.idle()
            host.run {
                val density = view.resources.displayMetrics.density
                val collapse = bounds(find(view) { it.contentDescription == "收起候选" }!!)
                val candidate = bounds(find(view) { (it as? LabelView)?.resourceId == "pinyin.candidate.0" }!!)
                val firstView = find(view) { it.contentDescription == "你" && it.parent.parent is CandidateGridView }!!
                val first = bounds(firstView)
                assertTrue("$height: collapse key $collapse", collapse.height() >= (touch * density).toInt())
                assertTrue("$height: candidate $candidate", candidate.height() >= (touch * density).toInt())
                assertTrue("$height: first row $first under $collapse", first.top >= collapse.bottom)
                assertEquals("$height: row height", (rowDp * density).toInt(), (firstView.parent as View).height)
                assertEquals((height * density).toInt(), view.height)
            }
        }
    }

    @Test
    fun aReopenedGridStartsAtTheTopBelowTheBar() {
        for (height in listOf(324f, 164f)) {
            val view = host.container(height)
            host.run {
                view.setPinyin("ci", (0 until 80).map { "词$it" }, false)
                view.setCandidateGrid(true)
            }
            host.idle()
            val grid = find(view) { it is CandidateGridView } as CandidateGridView
            host.run { grid.setSelection(15) }
            host.idle()
            host.run {
                view.setCandidateGrid(false)
                view.setCandidateGrid(true)
            }
            host.idle()
            host.run {
                val collapse = bounds(find(view) { it.contentDescription == "收起候选" }!!)
                assertEquals(0, grid.firstVisiblePosition)
                assertTrue("$height: row top ${grid.getChildAt(0).top}, padding ${grid.paddingTop}", grid.getChildAt(0).top >= grid.paddingTop)
                val first = bounds(grid.getChildAt(0))
                assertTrue("$height: first row $first under $collapse", first.top >= collapse.bottom)
            }
        }
    }

    private fun find(v: View, matches: (View) -> Boolean): View? = if (matches(v)) v else
        (v as? ViewGroup)?.let { g -> (0 until g.childCount).firstNotNullOfOrNull { find(g.getChildAt(it), matches) } }

    private fun bounds(v: View) = Rect().also { v.getGlobalVisibleRect(it) }

    private fun center(id: String) = keyboard.keyFrame(id)!!.let { it.exactCenterX() to it.exactCenterY() }

    private fun send(action: Int, pointer: Int) = host.run {
        val ids = points.keys.toList()
        val properties = ids.map { id -> PointerProperties().apply { this.id = id; toolType = MotionEvent.TOOL_TYPE_FINGER } }
        val coords = ids.map { id -> PointerCoords().apply { x = points.getValue(id).first; y = points.getValue(id).second } }
        val code = action or (ids.indexOf(pointer) shl MotionEvent.ACTION_POINTER_INDEX_SHIFT)
        val event = MotionEvent.obtain(
            downTime, SystemClock.uptimeMillis(), code, ids.size, properties.toTypedArray(), coords.toTypedArray(),
            0, 0, 1f, 1f, 0, 0, 0, 0
        )
        keyboard.dispatchTouchEvent(event)
        event.recycle()
    }

    private fun down(pointer: Int, at: Pair<Float, Float>) {
        if (points.isEmpty()) downTime = SystemClock.uptimeMillis()
        points[pointer] = at
        send(if (points.size == 1) MotionEvent.ACTION_DOWN else MotionEvent.ACTION_POINTER_DOWN, pointer)
    }

    private fun move(pointer: Int, to: Pair<Float, Float>) {
        points[pointer] = to
        send(MotionEvent.ACTION_MOVE, points.keys.first())
    }

    private fun up(pointer: Int) {
        send(if (points.size == 1) MotionEvent.ACTION_UP else MotionEvent.ACTION_POINTER_UP, pointer)
        points.remove(pointer)
    }

    private fun keys() = events.filter { it.startsWith("key ") }.map { it.removePrefix("key ") }

    /** Waits for every key to come back up; the headless emulator renders few frames. */
    private fun settle() {
        val end = SystemClock.uptimeMillis() + 5_000
        do host.idle(100) while (keyboard.strokeDepths.isNotEmpty() && SystemClock.uptimeMillis() < end)
    }

    @Test
    fun aShortTapStrikesThenReportsContactBeforeTheKey() {
        down(0, center("q"))
        up(0)
        assertEquals(listOf("strike q", "contact q null", "key q"), events)
    }

    @Test
    fun overlappingFingersCommitInPressOrder() {
        down(0, center("q"))
        down(1, center("p"))
        up(0)
        up(1)
        assertEquals(listOf("q", "p"), keys())
        down(0, center("a"))
        down(1, center("l"))
        up(1)
        up(0)
        assertEquals(listOf("q", "p", "a", "l"), keys())
    }

    @Test
    fun aThreeFingerRollCommitsEachKeyOnce() {
        down(0, center("a"))
        down(1, center("s"))
        down(2, center("d"))
        assertEquals(listOf("a", "s"), keys())
        up(1)
        up(2)
        up(0)
        assertEquals(listOf("a", "s", "d"), keys())
        for (key in keys()) {
            assertEquals(listOf("strike $key", "contact $key null", "key $key"), events.filter { key in it.split(" ") })
        }
    }

    @Test
    fun anEarlyCommittedKeyNoLongerSlidesAndSurvivesCancel() {
        down(0, center("q"))
        down(1, center("p"))
        move(0, center("w"))
        send(MotionEvent.ACTION_CANCEL, 0)
        points.clear()
        assertEquals(listOf("q"), keys())
    }

    /** Wires the view to the real input rules, as TypingSession does; returns what was typed. */
    private fun typing(): StringBuilder {
        val typed = StringBuilder()
        host.run {
            keyboard.onShiftHold = { held, slid -> engine.holdShift(held, slid) }
            keyboard.onKey = { key ->
                events.add("key $key")
                val event = engine.handleKey(key)
                event.insertedText?.let(typed::append)
                if (event.pageChanged) keyboard.rows = engine.rows()
            }
        }
        return typed
    }

    private fun tap(id: String, pointer: Int = 1) {
        down(pointer, center(id))
        up(pointer)
    }

    @Test
    fun heldShiftCapitalisesEveryLetterThenReleases() {
        val typed = typing()
        down(0, center(FunctionKeyID.shift))
        assertEquals(ShiftState.ONE_SHOT, engine.shift)
        tap("a")
        tap("b")
        up(0)
        tap("c")
        assertEquals("ABc", typed.toString())
        assertEquals(ShiftState.OFF, engine.shift)
    }

    @Test
    fun aHeldShiftThatDriftsWhileTypingStaysAModifier() {
        val typed = typing()
        down(0, center(FunctionKeyID.shift))
        down(1, center("a"))
        move(0, center("z"))
        up(1)
        tap("b")
        up(0)
        assertEquals("AB", typed.toString())
        assertEquals(ShiftState.OFF, engine.shift)
    }

    @Test
    fun slidingFromShiftTypesOneCapital() {
        val typed = typing()
        down(0, center(FunctionKeyID.shift))
        move(0, center("g"))
        up(0)
        tap("h")
        assertEquals("Gh", typed.toString())
    }

    @Test
    fun slidingAwayFromShiftAndBackDoesNotPressItTwice() {
        typing()
        down(0, center(FunctionKeyID.shift))
        move(0, center("z"))
        move(0, center(FunctionKeyID.shift))
        up(0)
        assertEquals(listOf(FunctionKeyID.shift), keys())
        assertEquals(ShiftState.ONE_SHOT, engine.shift)
    }

    @Test
    fun aCancelledShiftDoesNotStayHeld() {
        val typed = typing()
        down(0, center(FunctionKeyID.shift))
        send(MotionEvent.ACTION_CANCEL, 0)
        points.clear()
        tap("a")
        tap("b")
        assertEquals("Ab", typed.toString())
    }

    @Test
    fun heldDeleteAndSpaceAreTypedBeforeTheNextLetter() {
        down(0, center(FunctionKeyID.delete))
        down(1, center("a"))
        Thread.sleep(600)
        up(0)
        up(1)
        down(0, center(FunctionKeyID.space))
        down(1, center("b"))
        Thread.sleep(500)
        host.idle(50)
        up(1)
        up(0)
        assertEquals(listOf(FunctionKeyID.delete, "a", FunctionKeyID.space, "b"), keys())
        assertTrue("$events", "repeat" !in events && "cursor true" !in events)
    }

    @Test
    fun aHeldPageKeyOpensItsPageBeforeTheNextFingerHits() {
        val typed = typing()
        val q = center("q")
        down(0, center(FunctionKeyID.numbers))
        down(1, q)
        up(0)
        up(1)
        assertEquals(listOf(FunctionKeyID.numbers, "1"), keys())
        assertEquals("1", typed.toString())
    }

    @Test
    fun slidingRetargetsAndLeavingTheKeybedCancels() {
        down(0, center("q"))
        move(0, center("w"))
        up(0)
        assertEquals(listOf("w"), keys())
        events.clear()
        down(0, center("q"))
        move(0, center("q").first to 1f)
        up(0)
        assertEquals(emptyList<String>(), keys())
    }

    @Test
    fun offCentreTouchNamesTheNeighbour() {
        val frame = keyboard.keyFrame("w")!!
        down(0, frame.right - 2f to frame.exactCenterY())
        up(0)
        assertTrue(events.toString(), "contact w e" in events)
    }

    @Test
    fun cancelCommitsNothing() {
        down(0, center("q"))
        send(MotionEvent.ACTION_CANCEL, 0)
        points.clear()
        settle()
        assertEquals(emptyList<String>(), keys())
        assertEquals(emptyList<Pair<String, Float>>(), keyboard.strokeDepths)
    }

    @Test
    fun heldDeleteRepeatsAndDoesNotDeleteAgainOnRelease() {
        down(0, center(FunctionKeyID.delete))
        Thread.sleep(800)
        up(0)
        host.idle(200)
        val repeats = events.count { it == "repeat" }
        assertTrue("$events", repeats in 4..7)
        assertEquals(emptyList<String>(), keys())
        assertEquals(repeats, events.count { it == "repeat" })
    }

    @Test
    fun heldSpaceMovesTheCursorInTwelvePointStops() {
        val (x, y) = center(FunctionKeyID.space)
        down(0, x to y)
        Thread.sleep(500)
        host.idle(50)
        val density = keyboard.resources.displayMetrics.density
        for (i in 1..8) move(0, x + 4 * i * density to y)
        move(0, x to y)
        up(0)
        assertTrue("$events", "cursor true" in events && "cursor false" in events)
        val steps = events.filter { it.startsWith("step ") }.map { it.removePrefix("step ").toInt() }
        assertEquals("$events", 3, steps.filter { it > 0 }.sum())
        assertEquals("$events", 0, steps.sum())
        assertEquals(emptyList<String>(), keys())
    }

    @Test
    fun confirmsAtImpactCommitsWhileHeld() {
        host.run { keyboard.confirmsAtImpact = true }
        down(0, center("q"))
        val end = SystemClock.uptimeMillis() + 5_000
        do host.idle(100) while (keys().isEmpty() && SystemClock.uptimeMillis() < end)
        assertEquals(listOf("q"), keys())
        // The commit fires at impact (depth 0.96); the cap is still travelling to its stop.
        while (keyboard.strokeDepths != listOf("q" to 1f) && SystemClock.uptimeMillis() < end) host.idle(20)
        assertEquals(listOf("q" to 1f), keyboard.strokeDepths)
        up(0)
        settle()
        assertEquals(listOf("q"), keys())
        assertEquals(emptyList<Pair<String, Float>>(), keyboard.strokeDepths)
    }

    @Test
    fun accessibilityExposesEveryKeyAndClicksIt() {
        val provider = keyboard.accessibilityNodeProvider!!
        host.run {
            val ids = (0 until 32).mapNotNull { provider.createAccessibilityNodeInfo(it)?.viewIdResourceName }
                .filter { it.startsWith("mechanical.key.") }
            // The globe is its own view, so the host can hand it to the system.
            assertEquals(31, ids.size)
            assertEquals("mechanical.key.nextKeyboard", keyboard.inputModeButton.createAccessibilityNodeInfo().viewIdResourceName)
            provider.performAction(0, android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK, null)
        }
        assertEquals(listOf("q"), keys())
    }

    @Test
    fun chineseNamesTheEllipsisAndDashKeys() = host.run {
        fun names() = (0 until 32).mapNotNull { keyboard.accessibilityNodeProvider!!.createAccessibilityNodeInfo(it) }
            .associate { it.viewIdResourceName to it.contentDescription?.toString() }
        keyboard.rows = KeyboardLayout.rows(KeyboardPage.SYMBOLS)
        keyboard.setLanguage(InputLanguage.CHINESE)
        assertEquals("省略号", names()["mechanical.key.^"])
        assertEquals("破折号", names()["mechanical.key._"])
        keyboard.setLanguage(InputLanguage.ENGLISH)
        assertEquals("^", names()["mechanical.key.^"])
    }
}
