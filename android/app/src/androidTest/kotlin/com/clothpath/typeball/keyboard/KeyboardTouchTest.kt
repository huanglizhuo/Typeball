package com.clothpath.typeball.keyboard

import android.graphics.Rect
import android.os.SystemClock
import android.text.InputType
import android.view.InputDevice
import android.view.MotionEvent
import android.view.MotionEvent.PointerCoords
import android.view.MotionEvent.PointerProperties
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.accessibility.AccessibilityNodeInfo
import android.view.inputmethod.EditorInfo
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyboardInputEngine
import com.clothpath.typeball.core.KeyboardLayout
import com.clothpath.typeball.core.KeyboardPage
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.core.LayoutSize
import com.clothpath.typeball.core.SelectricLayout
import com.clothpath.typeball.core.ShiftState
import com.clothpath.typeball.data.Clipboard
import com.clothpath.typeball.ime.InputConnectionProxy
import com.clothpath.typeball.typeball.SelectricElement
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** Injected touches against the real view: multi-touch, slide, cancel, repeat, cursor mode. */
@RunWith(AndroidJUnit4::class)
class KeyboardTouchTest {
    private lateinit var host: KeyboardHost
    private lateinit var keyboard: MechanicalKeyboardView
    private lateinit var container: TypistKeyboardContainerView
    private val events = ArrayList<String>()
    private val engine = KeyboardInputEngine()
    private var downTime = 0L
    /** A test of two sibling views sends the touches to their container; the others, to [keyboard]. */
    private var target: View? = null
    private val points = LinkedHashMap<Int, Pair<Float, Float>>()

    @Before
    fun setUp() {
        host = KeyboardHost()
        container = host.container()
        keyboard = container.keyboardView
        host.run {
            keyboard.onKey = { events.add("key $it") }
            keyboard.onStrike = { key, _ -> events.add("strike $key") }
            keyboard.onLetterContact = { key, neighbor -> events.add("contact $key $neighbor") }
            keyboard.onDeleteRepeat = { events.add("repeat") }
            keyboard.onCursorMode = { events.add("cursor $it") }
            keyboard.onCursorStep = { events.add("step $it") }
            keyboard.onLongPress = { events.add("haptic") }
            keyboard.onDeleteSlide = { events.add("select $it") }
            keyboard.onDeleteSlideEnd = { events.add("selectEnd $it") }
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

    @Test
    fun theClipboardListStartsBelowTheBar() {
        for (height in listOf(324f, 164f)) {
            val view = host.container(height)
            host.run {
                view.clipboard = Clipboard(view.context)
                view.showClipboard(true)
            }
            host.idle()
            host.run {
                val bar = bounds(find(view) { it is CandidateBarView }!!)
                val header = bounds((find(view) { it is ClipboardListView } as ViewGroup).getChildAt(0))
                assertTrue("$height: clipboard header $header under $bar", header.top >= bar.bottom)
            }
        }
    }

    /** Nine-key layout with the container taking the touches, so a column cap and a key can both be held. */
    private fun nineKey(): (String) -> Pair<Float, Float> {
        host.run { container.setRows(KeyboardLayout.rows(KeyboardPage.LETTERS, ShiftState.OFF, InputLanguage.CHINESE, false, true)) }
        host.idle()
        target = container
        return { mark ->
            lateinit var point: Pair<Float, Float>
            host.run {
                val cap = bounds(find(container) { it.contentDescription == mark }!!)
                val origin = bounds(container)
                point = (cap.exactCenterX() - origin.left) to (cap.exactCenterY() - origin.top)
            }
            point
        }
    }

    private fun key(id: String) = center(id).let { (x, y) -> x + keyboard.left to y + keyboard.top }

    @Test
    fun aColumnCapSinksAloneOnTouchAndTypesOnTheLift() {
        val cap = nineKey()
        val comma = cap("，")
        host.run {
            down(0, comma)
            assertEquals(emptyList<String>(), keys())
            assertEquals(listOf("，"), keyboard.strokeDepths.map { it.first })
            up(0)
        }
        settle()
        assertEquals(listOf("，"), keys())
    }

    @Test
    fun aSlideOnAColumnCapScrollsAndTypesNothing() {
        val cap = nineKey()
        val mark = cap("？")
        host.run {
            down(0, mark)
            move(0, mark.first to mark.second - 4 * ViewConfiguration.get(container.context).scaledTouchSlop)
            up(0)
        }
        settle()
        assertEquals(emptyList<String>(), keys())
    }

    @Test
    fun aSecondFingerCommitsTheHeldCapOnceAndInOrder() {
        val cap = nineKey()
        val comma = cap("，")
        host.run {
            down(0, comma)
            down(1, key("nine6"))
            assertEquals("，", keys().first())
            up(0)
            up(1)
        }
        settle()
        assertEquals(listOf("，", "nine6"), keys())
    }

    /** "：" is not on the nine-key ball: the ball that has it turns up, and goes again on a cancel. */
    @Test
    fun aColonReachesItsBallOnTouch() {
        val cap = nineKey()
        // The fifth mark: a screenful down, on caps of the portrait column's four.
        host.run {
            val strip = find(container) { it.contentDescription == "，" }!!.parent.parent as View
            strip.performAccessibilityAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD, null)
        }
        host.idle()
        val colon = cap("：")
        val element = find(container) { it is SelectricElement } as SelectricElement
        val resting = element.currentWheel
        host.run { down(0, colon) }
        host.idle(800)
        host.run {
            assertTrue("${element.currentWheel}", element.currentWheel != resting)
            send(MotionEvent.ACTION_CANCEL, 0)
            points.clear()
        }
        host.idle(800)
        assertEquals(resting, element.currentWheel)
        assertEquals(emptyList<String>(), keys())
    }

    private fun find(v: View, matches: (View) -> Boolean): View? = if (matches(v)) v else
        (v as? ViewGroup)?.let { g -> (0 until g.childCount).firstNotNullOfOrNull { find(g.getChildAt(it), matches) } }

    private fun bounds(v: View) = Rect().also { v.getGlobalVisibleRect(it) }

    private fun center(id: String) = keyboard.keyFrame(id)!!.let { it.exactCenterX() to it.exactCenterY() }

    private fun send(action: Int, pointer: Int, at: Long = SystemClock.uptimeMillis()) = host.run {
        val ids = points.keys.toList()
        val properties = ids.map { id -> PointerProperties().apply { this.id = id; toolType = MotionEvent.TOOL_TYPE_FINGER } }
        val coords = ids.map { id -> PointerCoords().apply { x = points.getValue(id).first; y = points.getValue(id).second } }
        val code = action or (ids.indexOf(pointer) shl MotionEvent.ACTION_POINTER_INDEX_SHIFT)
        val event = MotionEvent.obtain(
            downTime, at, code, ids.size, properties.toTypedArray(), coords.toTypedArray(),
            0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0
        )
        (target ?: keyboard).dispatchTouchEvent(event)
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

    private fun up(pointer: Int, at: Long = SystemClock.uptimeMillis()) {
        send(if (points.size == 1) MotionEvent.ACTION_UP else MotionEvent.ACTION_POINTER_UP, pointer, at)
        points.remove(pointer)
    }

    private fun keys() = events.filter { it.startsWith("key ") }.map { it.removePrefix("key ") }

    /** Waits for every key to come back up; the headless emulator renders few frames. */
    private fun settle() {
        val end = SystemClock.uptimeMillis() + 5_000
        do host.idle(100) while (keyboard.strokeDepths.isNotEmpty() && SystemClock.uptimeMillis() < end)
    }

    @Test
    fun longHoldCommitsEvenIfTimerHasNotRunAndOnlyNumberHintsAreShown() {
        host.run {
            keyboard.numberHintsOnly = true
            down(0, center("d"))
            up(0, SystemClock.uptimeMillis() + ViewConfiguration.getLongPressTimeout() + 5)
        }
        assertEquals(listOf("$"), keys())
        assertEquals(1, events.count { it == "haptic" })
    }

    @Test
    fun deleteCountLeavesRoomForTheSelectionAndClearsForMaskedText() {
        host.run { container.showDeleteSelection("one two", 2) }
        host.idle()
        host.run {
            val description = container.context.getString(com.clothpath.typeball.R.string.delete_count, 2)
            val count = find(container) { it is LabelView && it.text == description }!!
            val selection = find(container) { it is LabelView && it.resourceId == "delete.selection" }!!
            assertTrue(count.isShown && selection.isShown)
            assertTrue(bounds(count).right <= bounds(selection).left)
            container.showDeleteSelection("••••")
            assertFalse(count.isShown)
            assertTrue(selection.isShown)
            container.showDeleteSelection(null)
            assertFalse(selection.isShown)
        }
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
        host.run {
            down(0, center("a"))
            down(1, center("s"))
            down(2, center("d"))
            assertEquals(listOf("a", "s"), keys())
            up(1)
            up(2)
            up(0)
        }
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
                if (event.pageChanged || event.shiftChanged) {
                    keyboard.rows = KeyboardLayout.rows(engine.page, engine.shift)
                    keyboard.setShiftState(engine.shift)
                }
            }
        }
        return typed
    }

    private fun tap(id: String, pointer: Int = 1) {
        down(pointer, center(id))
        up(pointer)
    }

    @Test
    // Keep short gestures in one main-thread turn. Waiting for an emulator
    // frame between down and up can exceed the system long-press timeout.
    fun heldShiftCapitalisesEveryLetterThenReleases() = host.run {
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
    fun slidingFromShiftTypesOneCapital() = host.run {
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
        // R28: the letters are held past the long press, so their symbols (a→@, b→;) go in.
        assertEquals(listOf(FunctionKeyID.delete, "@", FunctionKeyID.space, ";"), keys())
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

    private fun keybed() = SelectricLayout.Keybed.forDisplay(
        LayoutSize(keyboard.width / keyboard.resources.displayMetrics.density, keyboard.height / keyboard.resources.displayMetrics.density),
        secondRowTen = keyboard.secondRowTen,
    )

    private fun point(xDp: Float, yDp: Float): Pair<Float, Float> {
        val density = keyboard.resources.displayMetrics.density
        return xDp * density to yDp * density
    }

    @Test
    fun holdToleranceKeepsKeySevenDpPastBoundaryAndChangesAtNineDp() {
        val bed = keybed()
        // 横向：越过 3 与 4 的中线 7 dp 仍是 3，9 dp 换到 4。
        val k3 = bed.keys[3]
        val k4 = bed.keys[4]
        val midX = (k3.maxX + k4.minX) / 2

        down(0, point(k3.midX, k3.midY))
        move(0, point(midX + 7, k3.midY))
        up(0)
        assertEquals(listOf("r"), keys())
        events.clear()

        down(0, point(k3.midX, k3.midY))
        move(0, point(midX + 9, k3.midY))
        up(0)
        assertEquals(listOf("t"), keys())
        events.clear()

        // 纵向：越过行边界 7 dp 保持，9 dp 换到下一行。
        val boundaryY = (k3.maxY + bed.keys[12].minY) / 2
        down(0, point(k3.midX, k3.midY))
        move(0, point(k3.midX, boundaryY + 7))
        up(0)
        assertEquals(listOf("r"), keys())
        events.clear()

        down(0, point(k3.midX, k3.midY))
        move(0, point(k3.midX, boundaryY + 9))
        up(0)
        assertEquals(1, keys().size)
        assertTrue(keys().first() in KeyboardLayout.rows(KeyboardPage.LETTERS)[1].map { it.id })

        // Shift 滑动的改键也用同一容差。
        val shift = bed.keys[19]
        val z = bed.keys[20]
        val shiftMid = (shift.maxX + z.minX) / 2
        events.clear()
        down(0, point(shift.midX, shift.midY))
        move(0, point(shiftMid + 7, shift.midY))
        up(0)
        assertEquals(listOf("shift"), keys())
        events.clear()
        down(0, point(shift.midX, shift.midY))
        move(0, point(shiftMid + 9, shift.midY))
        up(0)
        assertEquals(listOf("shift", "z"), keys())
    }

    @Test
    fun edgeTapsTypeAndSlidingOutKeepsKeyExceptUpwards() = host.run {
        val bed = keybed()
        val widthDp = keyboard.width / keyboard.resources.displayMetrics.density
        val heightDp = keyboard.height / keyboard.resources.displayMetrics.density
        // 首行上方、旧命中带之外但在 bay.maxY 以下。
        down(0, point(bed.keys[0].midX, bed.bay.maxY + 2))
        up(0)
        assertEquals(listOf("q"), keys())
        events.clear()

        down(0, point(bed.keys[30].midX, heightDp - 1))
        up(0)
        assertEquals(listOf("space"), keys())
        events.clear()

        val q = bed.keys[0]
        for (target in listOf(point(-15f, q.midY), point(widthDp + 15f, q.midY), point(q.midX, heightDp + 15f))) {
            down(0, point(q.midX, q.midY))
            move(0, target)
            up(0)
            assertEquals("target $target", listOf("q"), keys())
            events.clear()
        }

        // 向上滑过 bay.maxY 以上 8 dp 容差后取消；容差以内仍保持。
        down(0, point(q.midX, q.midY))
        move(0, point(q.midX, bed.bay.maxY - 7))
        up(0)
        assertEquals(listOf("q"), keys())
        events.clear()

        down(0, point(q.midX, q.midY))
        move(0, point(q.midX, bed.bay.maxY - 9))
        up(0)
        assertEquals(emptyList<String>(), keys())
    }

    @Test
    fun keyContactFiresOncePerFingerLandingAndNeverOnSlideOrProgrammatic() {
        val contacts = ArrayList<String>()
        val order = ArrayList<String>()
        host.run {
            keyboard.onKeyContact = { contacts.add(it); order.add("contact $it") }
            keyboard.onStrokeBegan = { order.add("stroke $it") }
        }
        down(0, center("q"))
        assertEquals(listOf("q"), contacts)
        assertEquals(listOf("contact q", "stroke q"), order)

        move(0, center("w"))
        up(0)
        assertEquals(listOf("q"), contacts)

        down(0, center("q"))
        down(1, center("p"))
        up(1)
        up(0)
        assertEquals(listOf("q", "q", "p"), contacts)

        contacts.clear()
        host.run { keyboard.animateKey("a") {} }
        assertTrue(contacts.isEmpty())
    }

    @Test
    fun settingsPanelNamesSoundAndHapticsRowsAndToggles() {
        val view = host.container()
        host.run {
            view.applyAppearance(FakeSettings(KeyboardTheme.LIGHT))
            view.setSettingsPanel(visible = true)
        }
        val panel = view.panel!!
        val sound = find(panel) { it.contentDescription == "按键音" && it.isClickable }!!
        val haptics = find(panel) { it.contentDescription == "按键震动" && it.isClickable }!!
        assertEquals(null, find(panel) { it.contentDescription == "击键音效" })
        assertTrue(bounds(sound).bottom <= bounds(haptics).top + 2)
        var soundValue: Boolean? = null
        var hapticValue: Boolean? = null
        host.run {
            view.actions.onSound = { soundValue = it }
            view.actions.onHaptics = { hapticValue = it }
            sound.performClick()
            haptics.performClick()
        }
        assertEquals(false, soundValue)
        assertEquals(false, hapticValue)

        val preview = find(panel) { it.contentDescription == "按键预览" && it.isClickable }!!
        assertTrue(bounds(haptics).bottom <= bounds(preview).top + 2)
        var previewValue: Boolean? = null
        host.run {
            view.actions.onKeyPreview = { previewValue = it }
            preview.performClick()
        }
        assertEquals(false, previewValue)
    }

    // Key preview (R20). The tests below use [container], the one [keyboard] belongs to.

    private fun preview() = find(container) { it is KeyPreviewView } as KeyPreviewView

    private fun shown() = preview().plates.map { it.text }


    @Test
    fun firstRowPreviewClearsTheLensAtBothKeyboardHeights() {
        for (height in listOf(324f, 164f)) {
            container = host.container(height)
            keyboard = container.keyboardView
            host.run { keyboard.followCaret(0.5f, animated = false) }
            down(0, center("y"))
            host.run {
                val plate = preview().plates.single().frame
                val lens = keyboard.loupeBounds
                val density = keyboard.resources.displayMetrics.density
                val x = keyboard.x / density
                val y = keyboard.y / density
                assertTrue("preview $plate over lens $lens at $height",
                    plate.minY >= lens.maxY + y - 0.5f || plate.maxX <= lens.minX + x + 0.5f ||
                        plate.minX >= lens.maxX + x - 0.5f)
                assertTrue(plate.minX >= 0 && plate.maxX <= container.width / density)
            }
            up(0)
        }
    }

    @Test
    fun aPlateStaysWhereItAppearedWhileTheCarriageMoves() {
        host.run { keyboard.followCaret(0.05f, animated = false) }
        down(0, center("y"))
        val before = preview().plates.single().frame
        host.run { keyboard.followCaret(0.95f, animated = true) }
        host.idle(500)
        host.run { assertEquals(before, preview().plates.single().frame) }
        up(0)
    }

    @Test
    fun aPreviewShowsAtContactFollowsTheSlideAndGoesOnLift() {
        down(0, center("q"))
        assertEquals(listOf("q"), shown())
        assertFalse(container.isLayoutRequested)
        val density = container.resources.displayMetrics.density
        val frame = preview().plates.single().frame
        val key = keyboard.keyFrame("q")!!
        // Above its key, inside the container and under the candidate strip.
        assertTrue("$frame over $key", frame.maxY * density <= keyboard.top + key.top + 1)
        assertTrue("$frame", frame.minX >= 3 && frame.minY * density >= keyboard.top - 1)

        move(0, center("w"))
        assertEquals(listOf("w"), shown())
        move(0, center("g"))
        assertEquals(listOf("g"), shown())
        up(0)
        assertEquals(emptyList<String>(), shown())
    }

    @Test
    fun functionKeysTheBayAndCancelHideThePreview() {
        for (id in listOf(FunctionKeyID.shift, FunctionKeyID.delete, FunctionKeyID.space, FunctionKeyID.`return`, FunctionKeyID.numbers)) {
            down(0, center("g"))
            assertEquals(listOf("g"), shown())
            move(0, center(id))
            assertEquals(id, emptyList<String>(), shown())
            send(MotionEvent.ACTION_CANCEL, 0)
            points.clear()
            down(0, center(id))
            assertEquals(id, emptyList<String>(), shown())
            send(MotionEvent.ACTION_CANCEL, 0)
            points.clear()
            settle()
        }
        down(0, center("t"))
        move(0, center("t").first to 2f)
        assertEquals(emptyList<String>(), shown())
        up(0)
        down(0, center("m"))
        assertEquals(listOf("m"), shown())
        send(MotionEvent.ACTION_CANCEL, 0)
        assertEquals(emptyList<String>(), shown())
    }

    @Test
    fun twoFingersShowTwoPreviewsWithTheFaceLegends() {
        down(0, center("q"))
        down(1, center("m"))
        assertEquals(listOf("q", "m"), shown())
        up(0)
        assertEquals(listOf("m"), shown())
        up(1)
        assertEquals(emptyList<String>(), shown())
    }

    @Test
    fun aPageChangeAndAHiddenKeyboardTakeThePreviewAway() {
        down(0, center("g"))
        host.run { keyboard.rows = KeyboardLayout.rows(KeyboardPage.NUMBERS) }
        assertEquals(emptyList<String>(), shown())
        send(MotionEvent.ACTION_CANCEL, 0)
        points.clear()
        host.idle()
        down(0, center("1"))
        assertEquals(listOf("1"), shown())
        host.run { container.setSettingsPanel(visible = true) }
        host.idle()
        assertEquals(emptyList<String>(), shown())
        up(0)
        host.run { container.setSettingsPanel(visible = false) }
        host.idle()
        down(0, center("2"))
        assertEquals(listOf("2"), shown())
        host.run { host.root.removeAllViews() }
        assertEquals(emptyList<String>(), shown())
    }

    @Test
    fun theSwitchAndPasswordFieldsKeepPreviewsOff() {
        val settings = FakeSettings(KeyboardTheme.LIGHT)
        settings.keyPreviewEnabled = false
        host.run { container.applyAppearance(settings) }
        host.idle()
        down(0, center("q"))
        assertEquals(emptyList<String>(), shown())
        up(0)
        settings.keyPreviewEnabled = true
        host.run { container.applyAppearance(settings) }
        host.idle()

        val passwords = listOf(
            InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD,
            InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD,
            InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
            InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD,
        )
        for (type in passwords + InputType.TYPE_CLASS_TEXT) {
            val field = InputConnectionProxy(InstrumentationRegistry.getInstrumentation().targetContext) { null }
            field.start(EditorInfo().apply { inputType = type }, false)
            val traits = field.traits
            host.run { container.setSecureField(traits.isPassword) }
            down(0, center("q"))
            assertEquals("$type", if (type in passwords) emptyList() else listOf("q"), shown())
            up(0)
        }
    }

    @Test
    fun automaticStrikesAndScreenReaderClicksShowNoPreview() {
        host.run {
            keyboard.animateCompletionCharacter("a")
            keyboard.animateKey("b") {}
            assertEquals(emptyList<String>(), shown())
            keyboard.accessibilityNodeProvider!!.performAction(0, AccessibilityNodeInfo.ACTION_CLICK, null)
            assertEquals(emptyList<String>(), shown())
        }
        // Neither takes a touch nor speaks.
        assertFalse(preview().isClickable)
        assertFalse(preview().isImportantForAccessibility)
    }

    // R24: long press on 中/英.

    private var switches = 0
    private var ticks = 0

    private fun languageKey(withAction: Boolean = true) {
        host.run {
            container.showsGlobe = false
            keyboard.onLongPress = { ticks++ }
            keyboard.onSwitchInputMethod = if (withAction) ({ switches++; Unit }) else null
        }
        host.idle()
    }

    private fun hold() = host.idle(ViewConfiguration.getLongPressTimeout() + 250L)

    @Test
    fun aShortPressTogglesOnLiftAndAHoldSwitchesOnceInstead() {
        languageKey()
        down(0, center("language"))
        up(0)
        hold()
        assertEquals(listOf("language"), keys())
        assertEquals(0, switches)
        events.clear()
        settle()

        down(0, center("language"))
        hold()
        // While the finger is still down.
        assertEquals(1, switches)
        assertEquals(1, ticks)
        hold()
        move(0, center("g"))
        down(1, center("h"))
        up(1)
        up(0)
        assertEquals(listOf("h"), keys())
        assertEquals(1, switches)
        assertEquals(1, ticks)
        settle()
        assertEquals(emptyList<Pair<String, Float>>(), keyboard.strokeDepths)
    }

    @Test
    fun slideAwayCancelAndASecondFingerStopTheLongPress() {
        languageKey()
        down(0, center("language"))
        move(0, center("g"))
        hold()
        assertEquals(0, switches)
        send(MotionEvent.ACTION_CANCEL, 0)
        points.clear()
        settle()

        down(0, center("language"))
        send(MotionEvent.ACTION_CANCEL, 0)
        points.clear()
        hold()
        assertEquals(0, switches)
        settle()

        events.clear()
        down(0, center("language"))
        down(1, center("g"))
        hold()
        assertEquals(0, switches)
        assertEquals(listOf("language"), keys())
        up(0)
        up(1)
        settle()

        // Sliding onto the key starts the time there.
        down(0, center("g"))
        hold()
        move(0, center("language"))
        assertEquals(0, switches)
        hold()
        assertEquals(1, switches)
        up(0)
    }

    @Test
    fun withoutTheActionAHoldTogglesOnLiftAndOffersNoSecondAction() {
        languageKey(withAction = false)
        down(0, center("language"))
        hold()
        up(0)
        assertEquals(listOf("language"), keys())
        assertEquals(0, ticks)
        host.run {
            val (slot, node) = languageNode()
            assertFalse(node.isLongClickable)
            assertFalse(node.actionList.any { it.id == AccessibilityNodeInfo.ACTION_LONG_CLICK })
            assertFalse(keyboard.accessibilityNodeProvider!!.performAction(slot, AccessibilityNodeInfo.ACTION_LONG_CLICK, null))
        }
    }

    @Test
    fun aScreenReaderIsOfferedTheSwitch() {
        languageKey()
        host.run {
            val (slot, node) = languageNode()
            val action = node.actionList.single { it.id == AccessibilityNodeInfo.ACTION_LONG_CLICK }
            assertEquals("切换输入法", action.label.toString())
            assertTrue(keyboard.accessibilityNodeProvider!!.performAction(slot, AccessibilityNodeInfo.ACTION_LONG_CLICK, null))
        }
        assertEquals(1, switches)
        assertEquals(emptyList<String>(), keys())
    }

    private fun languageNode(): Pair<Int, AccessibilityNodeInfo> = (0 until 34).firstNotNullOf { slot ->
        keyboard.accessibilityNodeProvider!!.createAccessibilityNodeInfo(slot)
            ?.takeIf { it.viewIdResourceName == "mechanical.key.language" }?.let { slot to it }
    }

    @Test
    fun strikeCallbackFlagsProgrammaticAndNeverPrecedesContact() {
        val order = ArrayList<String>()
        host.run {
            keyboard.onKeyContact = { order.add("contact $it") }
            keyboard.onStrike = { key, programmatic -> order.add("strike $key $programmatic") }
        }
        down(0, center("q"))
        assertEquals(listOf("contact q"), order)
        up(0)
        settle()
        assertEquals(listOf("contact q", "strike q false"), order.take(2))
        assertEquals(1, order.count { it == "contact q" })

        order.clear()
        host.run { keyboard.animateKey("a") {} }
        val end = SystemClock.uptimeMillis() + 5_000
        while (order.isEmpty() && SystemClock.uptimeMillis() < end) host.idle(20)
        assertTrue(order.contains("strike a true"))
        assertFalse(order.any { it.startsWith("contact") })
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

    // R63: the double tap on the ball.

    private fun watchErase() = host.run {
        keyboard.onEraseMode = { events.add("erase $it") }
        keyboard.onEraseStep = { events.add("erase step $it") }
    }

    private fun ball(): Pair<Float, Float> {
        val lens = keyboard.loupeBounds
        val density = keyboard.resources.displayMetrics.density
        return (lens.minX + lens.maxX) / 2 * density to (lens.minY + lens.maxY) / 2 * density
    }

    private fun tapBall() {
        down(0, ball())
        up(0)
    }

    private fun drag(pointer: Int, dp: Float) {
        val (x, y) = points.getValue(pointer)
        move(pointer, x + dp * keyboard.resources.displayMetrics.density to y)
    }

    private val erasing get() = events.filter { it.startsWith("erase") || it.startsWith("cursor") || it.startsWith("step") }

    @Test
    fun doubleTapThenDragInTheSamePressErases() {
        watchErase()
        tapBall()
        events.clear()
        down(0, ball())
        drag(0, -36f)
        up(0)
        assertEquals(listOf("erase true", "erase step -3", "erase false"), erasing)
    }

    @Test
    fun doubleTapLiftThenDragErases() {
        watchErase()
        tapBall()
        tapBall()
        assertTrue(keyboard.isErasing)
        Thread.sleep(500)
        events.clear()
        down(0, ball())
        drag(0, -24f)
        drag(0, 12f)
        up(0)
        assertEquals(listOf("erase step -2", "erase step 1", "erase false"), erasing)
    }

    @Test
    fun onlyAQuickStillAloneFirstTapArms() {
        watchErase()
        down(0, ball())
        Thread.sleep(300)
        up(0)
        tapBall()
        assertFalse("held too long", keyboard.isErasing)

        Thread.sleep(400)
        down(0, ball())
        drag(0, -24f)
        up(0)
        tapBall()
        assertFalse("dragged", keyboard.isErasing)

        Thread.sleep(400)
        tapBall()
        Thread.sleep(350)
        tapBall()
        assertFalse("second tap late", keyboard.isErasing)

        Thread.sleep(400)
        tapBall()
        down(0, center("a"))
        up(0)
        tapBall()
        assertFalse("a key between", keyboard.isErasing)

        Thread.sleep(400)
        down(1, center("a"))
        down(0, ball())
        up(0)
        up(1)
        tapBall()
        assertFalse("another finger", keyboard.isErasing)
    }

    @Test
    fun eraseModeEndsAfterTheIdleTimeButNotUnderAFinger() {
        watchErase()
        host.run { keyboard.eraseIdleDelay = 100 }
        tapBall()
        down(0, ball())
        host.idle(400)
        assertTrue(keyboard.isErasing)
        up(0)
        host.idle(300)
        assertFalse(keyboard.isErasing)
    }

    @Test
    fun aSingleTapACancelAndAPageChangeEndEraseMode() {
        watchErase()
        tapBall()
        tapBall()
        tapBall()
        assertFalse(keyboard.isErasing)

        Thread.sleep(400)
        tapBall()
        tapBall()
        host.run { keyboard.cancelTouches() }
        assertFalse(keyboard.isErasing)

        tapBall()
        tapBall()
        down(0, center(FunctionKeyID.numbers))
        up(0)
        assertFalse(keyboard.isErasing)
    }

    @Test
    fun aKeyPressMidDragEndsEraseAndLeavesTheBallFingerDead() {
        watchErase()
        tapBall()
        down(0, ball())
        drag(0, -12f)
        events.clear()
        down(1, center("a"))
        drag(0, -48f)
        up(0)
        up(1)
        assertEquals(listOf("erase false"), erasing)
        assertTrue("$events", "key a" in events)
    }

    @Test
    fun heldPastTheEndErasesAtTheBackspaceRate() {
        watchErase()
        tapBall()
        down(0, ball())
        drag(0, -400f)
        events.clear()
        Thread.sleep(450)
        val repeats = events.count { it == "erase step -1" }
        assertTrue("$events", repeats in 2..5)
        up(0)
    }

    @Test
    fun loupeSwitchPreservesTheDieAndRespectsPasswordFields() {
        val settings = FakeSettings()
        val element = find(keyboard) { it is SelectricElement } as SelectricElement
        host.run {
            container.applyAppearance(settings)
            container.actions.onLoupe = {
                settings.loupeEnabled = it
                container.applyAppearance(settings)
            }
            element.select("a", mediaTime(), 0.0)
            val inked = element.shownFrame
            assertEquals(1f, inked.ink)
            assertTrue(inked.lens)
            container.setSettingsPanel(visible = true)
            val toggle = find(container.panel!!) { it.contentDescription == "显示放大镜" && it.isClickable }!!
            toggle.performClick()
            assertEquals(inked.copy(lens = false), element.shownFrame)
            toggle.performClick()
            assertEquals(inked, element.shownFrame)
            container.setSecureField(true)
            val parked = element.shownFrame
            assertEquals(-1, parked.slot)
            toggle.performClick()
            assertEquals(parked.copy(lens = false), element.shownFrame)
            toggle.performClick()
            assertEquals(parked, element.shownFrame)
            container.setSecureField(false)
            assertEquals(-1, element.shownFrame.slot)
        }
    }

    @Test
    fun draggingTheTypeballMovesTheCursorWithoutTyping() {
        val density = keyboard.resources.displayMetrics.density
        val lens = keyboard.loupeBounds
        val x = lens.midX * density
        val y = lens.midY * density
        down(0, x to y)
        for (i in 1..3) move(0, x + 12f * i * density to y)
        assertTrue("${keyboard.loupeBounds}", kotlin.math.abs(keyboard.loupeBounds.midX - lens.midX - 36f) < 2f)
        move(0, x to y)
        up(0)
        assertTrue("$events", "cursor true" in events && "cursor false" in events)
        val steps = events.filter { it.startsWith("step ") }.map { it.removePrefix("step ").toInt() }
        assertEquals("$events", 3, steps.filter { it > 0 }.sum())
        assertEquals("$events", 0, steps.sum())
        assertEquals(emptyList<String>(), keys())
        assertTrue("$events", events.none { it.startsWith("strike ") })
    }

    @Test
    fun typeballDragStopsDeadAtTheRailEndAndStaysThereOnRelease() {
        val density = keyboard.resources.displayMetrics.density
        val lens = keyboard.loupeBounds
        val bed = keybed()
        val track = bed.carriage(1f).midX - bed.carriage(0f).midX
        val railEndMidX = lens.midX + track
        val x0 = lens.midX * density
        val y = lens.midY * density
        down(0, x0 to y)
        // Finger 160dp past the rail end: the ball stops dead at the end.
        move(0, x0 + (track + 160f) * density to y)
        val farMidX = keyboard.loupeBounds.midX
        assertEquals("hard stop", railEndMidX, farMidX, 2f)
        host.run { keyboard.followCaret(0.05f, animated = true) }
        assertTrue("controller fraction cannot steal ball during drag", kotlin.math.abs(keyboard.loupeBounds.midX - farMidX) < 1f)
        move(0, x0 + (track + 100f) * density to y)
        assertEquals("still stopped", farMidX, keyboard.loupeBounds.midX, 0.5f)
        move(0, x0 + (track - 40f) * density to y)
        assertEquals("back inside the rail it follows at once", railEndMidX - 40f, keyboard.loupeBounds.midX, 2f)
        move(0, x0 + (track + 600f) * density to y)
        val steps = events.filter { it.startsWith("step ") }.map { it.removePrefix("step ").toInt() }
        assertTrue("cursor steps keep going past rail travel: $steps", steps.filter { it > 0 }.sum() > 40)
        // Release far beyond the stop: only settles to rail end, never flies back to 0.05 fraction.
        up(0)
        host.idle(600)
        assertEquals(railEndMidX, keyboard.loupeBounds.midX, 2f)
        assertEquals(emptyList<String>(), keys())
    }

    @Test
    fun paneMeetsTheBayAtBothEndsOfTheRail() {
        val view = find(keyboard) { it is SelectricKeybedView } as SelectricKeybedView
        val density = keyboard.resources.displayMetrics.density
        host.run {
            keyboard.followCaret(0f, animated = false)
            assertEquals(view.keybed.bay.minX * density, view.paneBounds.left, 0.5f)
            keyboard.followCaret(1f, animated = false)
            assertEquals(view.keybed.bay.maxX * density, view.paneBounds.right, 0.5f)
        }
    }

    @Test
    fun typeballDragInsideRailStaysWhereReleasedWhenControllerFractionDiffers() {
        val density = keyboard.resources.displayMetrics.density
        val lens = keyboard.loupeBounds
        val x0 = lens.midX * density
        val y = lens.midY * density
        down(0, x0 to y)
        move(0, x0 + 48f * density to y)
        host.run { keyboard.followCaret(0.85f, animated = true) }
        up(0)
        host.idle(600)
        assertEquals(lens.midX + 48f, keyboard.loupeBounds.midX, 2f)
    }

    @Test
    fun holdingTypeballPastRailEndAutoRepeatsCursorUntilMovedBackOrReleased() {
        val density = keyboard.resources.displayMetrics.density
        val lens = keyboard.loupeBounds
        val bed = keybed()
        val track = bed.carriage(1f).midX - bed.carriage(0f).midX
        val x0 = lens.midX * density
        val y = lens.midY * density
        fun stepSum(): Int {
            host.run { }
            return events.filter { it.startsWith("step ") }.sumOf { it.removePrefix("step ").toInt() }
        }

        down(0, x0 to y)
        move(0, x0 + (track + 40f) * density to y)
        val beforeHold = stepSum()
        host.idle(700)
        assertTrue("holding past right stop keeps moving cursor: ${stepSum() - beforeHold}", stepSum() - beforeHold >= 5)

        move(0, x0 + 24f * density to y)
        val afterReturn = stepSum()
        host.idle(400)
        assertEquals("returning inside rail stops auto-repeat immediately", afterReturn, stepSum())

        move(0, x0 - 80f * density to y)
        val beforeLeft = stepSum()
        host.idle(700)
        assertTrue("holding past left stop moves cursor left: ${stepSum() - beforeLeft}", stepSum() - beforeLeft <= -5)

        up(0)
        val afterUp = stepSum()
        host.idle(400)
        assertEquals("lifting past stop cancels auto-repeat", afterUp, stepSum())
    }

    /** R28.2: the symbol goes in on lift, in place of the letter. */
    @Test
    fun aHeldLetterTypesItsSymbolOnLift() {
        down(0, center("q"))
        hold()
        assertEquals("nothing before the lift", emptyList<String>(), keys())
        assertEquals(1, events.count { it == "haptic" })
        host.run { assertEquals(listOf("1"), keyboard.previews.map { it.text }) }
        // R28.3: moving within the key changes nothing.
        val (x, y) = center("q")
        move(0, x + 3 to y + 3)
        up(0)
        settle()
        assertEquals(listOf("1"), keys())
    }

    /** R28.6: two thumbs; a letter committed by the second finger before the time stays a letter. */
    @Test
    fun aSecondFingerDecidesBetweenLetterAndSymbol() {
        host.run {
            down(0, center("q"))
            down(1, center("p"))
            up(0)
            up(1)
        }
        settle()
        assertEquals(listOf("q", "p"), keys())
        assertTrue("$events", "haptic" !in events)

        events.clear()
        down(0, center("q"))
        hold()
        host.run {
            down(1, center("p"))
            assertEquals(listOf("1"), keys())
            up(0)
            up(1)
        }
        settle()
        assertEquals(listOf("1", "p"), keys())
    }

    /** R28: the timer ran first, but the events say the finger was not held long enough. */
    @Test
    fun aLiftOrSecondFingerBeforeTheHoldTimeStaysALetterHoweverLateItIsHandled() {
        down(0, center("q"))
        val lifted = SystemClock.uptimeMillis() + 50
        hold()
        up(0, lifted)
        settle()
        assertEquals(listOf("q"), keys())

        events.clear()
        down(0, center("q"))
        val second = SystemClock.uptimeMillis() + 50
        hold()
        points[1] = center("p")
        send(MotionEvent.ACTION_POINTER_DOWN, 1, second)
        assertEquals(listOf("q"), keys())
        up(1, second)
        up(0)
        settle()
        assertEquals(listOf("q", "p"), keys())

        // A second finger that hits no key: the plate already showing the symbol goes back.
        events.clear()
        down(0, center("q"))
        val miss = SystemClock.uptimeMillis() + 50
        hold()
        host.run { assertEquals(listOf("1"), shown()) }
        points[1] = center("q").first to 1f
        send(MotionEvent.ACTION_POINTER_DOWN, 1, miss)
        host.run { assertEquals(listOf("q"), shown()) }
        up(1, miss)
        up(0)
        settle()
        assertEquals(listOf("q"), keys())
    }

    /** R28.3: another key drops the symbol and has its own timer; up into the ball area cancels. */
    @Test
    fun slidingOffAHeldKeyDropsTheSymbol() {
        down(0, center("q"))
        hold()
        move(0, center("w"))
        up(0)
        settle()
        assertEquals(listOf("w"), keys())

        events.clear()
        down(0, center("q"))
        hold()
        move(0, center("w"))
        hold()
        up(0)
        settle()
        assertEquals(listOf("2"), keys())

        events.clear()
        down(0, center("q"))
        hold()
        move(0, center("q").first to -200f)
        up(0)
        settle()
        assertEquals(emptyList<String>(), keys())
    }

    /** R28.9 and 10: the setting removes the hold and the second action. */
    @Test
    fun screenReadersGetTheSymbolAsASecondActionOnlyWhenOn() {
        val provider = keyboard.accessibilityNodeProvider!!
        val slot = KeyboardLayout.rows(KeyboardPage.LETTERS)[0].indexOfFirst { it.id == "q" }
        host.run {
            val label = provider.createAccessibilityNodeInfo(slot)!!.actionList
                .first { it.id == AccessibilityNodeInfo.ACTION_LONG_CLICK }.label.toString()
            assertTrue(label, label.endsWith(" 1"))
            assertTrue(provider.performAction(slot, AccessibilityNodeInfo.ACTION_LONG_CLICK, null))
        }
        host.idle()
        assertEquals(listOf("1"), keys())
        events.clear()
        host.run {
            keyboard.holdsForSymbols = false
            val node = provider.createAccessibilityNodeInfo(slot)!!
            assertTrue(node.actionList.none { it.id == AccessibilityNodeInfo.ACTION_LONG_CLICK })
        }
        down(0, center("q"))
        hold()
        up(0)
        settle()
        assertEquals(listOf("q"), keys())
        assertTrue("$events", "haptic" !in events)
    }

    /** R29.1 and 2: left of the key selects words; no retarget, no repeat, up and down ignored. */
    @Test
    fun slidingLeftOnDeleteSelectsWords() {
        val (x, y) = center(FunctionKeyID.delete)
        val frame = keyboard.keyFrame(FunctionKeyID.delete)!!
        val density = keyboard.resources.displayMetrics.density
        fun left(points: Float) = frame.left - (8 + points) * density
        down(0, x to y)
        move(0, left(1f) to y)
        move(0, left(30f) to y)
        move(0, left(30f) to y - 300)
        Thread.sleep(700)
        host.idle(50)
        up(0)
        settle()
        assertEquals(listOf("select 1", "select 2", "selectEnd true"), events.filter { it.startsWith("select") })
        assertEquals(emptyList<String>(), keys())
        assertTrue("$events", "repeat" !in events)

        // Moved back: nothing selected, and not even one character goes.
        events.clear()
        down(0, x to y)
        move(0, left(1f) to y)
        move(0, x to y)
        up(0)
        settle()
        assertEquals(listOf("select 1", "select 0", "selectEnd true"), events.filter { it.startsWith("select") })
        assertEquals(emptyList<String>(), keys())
    }

    /** R29.2: neither after the repeat has started nor when the finger slid onto ⌫. */
    @Test
    fun deleteSlideDoesNotStartLateOrFromAnotherKey() {
        val (x, y) = center(FunctionKeyID.delete)
        down(0, x to y)
        Thread.sleep(700)
        host.idle(50)
        move(0, center("x"))
        up(0)
        settle()
        down(0, center("m"))
        move(0, x to y)
        move(0, center("x"))
        up(0)
        settle()
        assertTrue("$events", events.none { it.startsWith("select") })
    }

    /** R29.7: a second finger or a cancel drops the selection; the second key works. */
    @Test
    fun aSecondFingerOrCancelDropsTheDeleteSelection() {
        val (x, y) = center(FunctionKeyID.delete)
        val left = keyboard.keyFrame(FunctionKeyID.delete)!!.left - 100f
        down(0, x to y)
        move(0, left to y)
        down(1, center("a"))
        up(1)
        up(0)
        settle()
        assertEquals("selectEnd false", events.first { it.startsWith("selectEnd") })
        assertEquals(1, events.count { it.startsWith("selectEnd") })
        assertEquals(listOf("a"), keys())

        events.clear()
        down(0, x to y)
        move(0, left to y)
        send(MotionEvent.ACTION_CANCEL, 0)
        points.clear()
        settle()
        assertEquals("selectEnd false", events.last { it.startsWith("select") })
        assertEquals(emptyList<String>(), keys())
    }

    /** 底行与换页：逗号在槽 32、地球在槽 29、句号在槽 33；槽 34 是第二排第十键。 */
    @Test
    fun theBottomRowFollowsTheLanguageAndPage() {
        host.run { container.showsGlobe = false }
        for (page in KeyboardPage.entries) {
            for ((language, spaceFace) in listOf(InputLanguage.ENGLISH to "英文", InputLanguage.CHINESE to "中文")) {
                val marks = when {
                    page == KeyboardPage.SYMBOLS -> "<" to ">"
                    language == InputLanguage.CHINESE && page == KeyboardPage.LETTERS -> "，" to "。"
                    else -> "," to "."
                }
                host.run {
                    keyboard.setLanguage(language)
                    keyboard.rows = KeyboardLayout.rows(page, language = language)
                    assertEquals(listOf(spaceFace, marks.first, marks.second), listOf(30, 32, 33).map { keyboard.capLegend(it) })
                    assertEquals(if (language == InputLanguage.CHINESE) "En" else "中", keyboard.capLegend(29))
                    assertEquals(marks.first, keyboard.capLegend(32))
                }
            }
        }
    }

    @Test
    fun tenthKeyOfRowTwoHitsSlotThirtyFour() {
        host.run { keyboard.rows = KeyboardLayout.rows(KeyboardPage.NUMBERS) }
        host.idle()
        val tenth = keybed().keys[34]
        assertTrue(!tenth.isEmpty)
        down(0, point(tenth.midX, tenth.midY))
        host.idle(60)
        host.run { assertEquals(listOf(34), keyboard.strokeSlots) }
        up(0)
        settle()
        assertEquals(listOf("/"), keys())

        // 字母页没有槽 34：同一 x 在第二排落在槽 18（p 行右侧区域 l 键）。
        host.run { keyboard.rows = KeyboardLayout.rows(KeyboardPage.LETTERS) }
        host.idle()
        assertEquals(18, keybed().hit(android.graphics.PointF(tenth.midX, tenth.midY).let {
            com.clothpath.typeball.core.LayoutPoint(it.x, it.y)
        }))
    }

    @Test
    fun accessibilityExposesEveryKeyAndClicksIt() {
        host.run { container.showsLanguageKey = false }
        val provider = keyboard.accessibilityNodeProvider!!
        host.run {
            val ids = (0 until 34).mapNotNull { provider.createAccessibilityNodeInfo(it)?.viewIdResourceName }
                .filter { it.startsWith("mechanical.key.") }
            // The globe is its own view, so the host can hand it to the system.
            assertEquals(33, ids.size)
            assertEquals("mechanical.key.nextKeyboard", keyboard.inputModeButton.createAccessibilityNodeInfo().viewIdResourceName)
            provider.performAction(0, android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK, null)
        }
        assertEquals(listOf("q"), keys())
    }

    @Test
    fun functionKeySpokenNamesOnAllPagesShiftStatesAndReturnFaces() {
        val view = keyboard.parent as TypistKeyboardContainerView
        host.run { view.showsGlobe = false }
        fun nodes() = (0 until 34).mapNotNull { keyboard.accessibilityNodeProvider!!.createAccessibilityNodeInfo(it) }
            .filter { it.viewIdResourceName?.startsWith("mechanical.key.") == true }
            .associate { it.viewIdResourceName!!.removePrefix("mechanical.key.") to it }

        host.run {
            keyboard.setLanguage(InputLanguage.ENGLISH)
            keyboard.rows = KeyboardLayout.rows(KeyboardPage.LETTERS)
            keyboard.setShiftState(ShiftState.OFF)
        }
        var n = nodes()
        assertEquals("删除", n["delete"]?.contentDescription?.toString())
        assertEquals("大写", n["shift"]?.contentDescription?.toString())
        assertEquals("空格", n["space"]?.contentDescription?.toString())
        assertEquals("数字", n["numbers"]?.contentDescription?.toString())
        assertEquals("换行", n["return"]?.contentDescription?.toString())
        assertEquals("切换中英文", n["language"]?.contentDescription?.toString())
        assertEquals("q", n["q"]?.contentDescription?.toString())

        host.run {
            keyboard.rows = KeyboardLayout.rows(KeyboardPage.LETTERS, ShiftState.ONE_SHOT)
            keyboard.setShiftState(ShiftState.ONE_SHOT)
        }
        n = nodes()
        assertEquals("Q", n["q"]?.contentDescription?.toString())
        n = nodes()
        assertEquals("已开启", n["shift"]!!.stateDescription.toString())
        assertTrue(n["shift"]!!.isSelected)

        host.run { keyboard.setShiftState(ShiftState.LOCKED) }
        n = nodes()
        assertEquals("已锁定", n["shift"]!!.stateDescription.toString())

        host.run {
            keyboard.setShiftState(ShiftState.OFF)
            keyboard.rows = KeyboardLayout.rows(KeyboardPage.NUMBERS)
        }
        n = nodes()
        assertEquals("字母", n["letters"]?.contentDescription?.toString())
        assertEquals("符号", n["symbols"]?.contentDescription?.toString())

        host.run { keyboard.rows = KeyboardLayout.rows(KeyboardPage.SYMBOLS) }
        n = nodes()
        assertEquals("数字", n["numbers"]?.contentDescription?.toString())
        assertEquals("字母", n["letters"]?.contentDescription?.toString())

        host.run { view.setReturnFace("搜索") }
        assertEquals("搜索", nodes()["return"]?.contentDescription?.toString())
        host.run { view.setReturnFace("下一项") }
        assertEquals("下一项", nodes()["return"]?.contentDescription?.toString())
        host.run { view.setReturnFace("⏎") }
        assertEquals("换行", nodes()["return"]?.contentDescription?.toString())
        assertEquals("切换键盘", keyboard.inputModeButton.contentDescription.toString())
    }

    @Test
    fun accessibilityActionsMoveCursorOrDeleteAWordWithoutPrintingSpace() {
        host.run {
            val provider = keyboard.accessibilityNodeProvider!!
            val space = SelectricLayout.Keybed.space
            assertTrue(provider.performAction(space, com.clothpath.typeball.R.id.cursor_left, null))
            assertTrue(provider.performAction(space, com.clothpath.typeball.R.id.cursor_right, null))
            assertTrue(provider.performAction(27, com.clothpath.typeball.R.id.delete_word, null))
            keyboard.isSecureField = true
            assertFalse(provider.performAction(27, com.clothpath.typeball.R.id.delete_word, null))
        }
        assertTrue("step -1" in events && "step 1" in events)
        assertTrue("select 1" in events && "selectEnd true" in events)
        assertTrue(keys().isEmpty())
    }

    @Test
    fun slotThirtyFourAccessibilityFollowsVisualOrderAndPage() {
        val provider = keyboard.accessibilityNodeProvider!!
        host.run { keyboard.rows = KeyboardLayout.rows(KeyboardPage.NUMBERS) }
        assertEquals("mechanical.key./", provider.createAccessibilityNodeInfo(34)?.viewIdResourceName)
        host.run { keyboard.rows = KeyboardLayout.rows(KeyboardPage.LETTERS) }
        assertEquals(null, provider.createAccessibilityNodeInfo(34)?.viewIdResourceName)
    }

    @Test
    fun chineseSymbolKeycapsAndHintsShowKeyLabelsAndHoldValues() = host.run {
        fun slotOf(page: KeyboardPage, id: String) =
            KeyboardLayout.rows(page, language = InputLanguage.CHINESE).flatten().indexOfFirst { it.id == id }
        keyboard.setLanguage(InputLanguage.CHINESE)
        keyboard.rows = KeyboardLayout.rows(KeyboardPage.NUMBERS, language = InputLanguage.CHINESE)
        keyboard.holdsForSymbols = true
        assertEquals("（", keyboard.capLegend(17))
        assertEquals("/", keyboard.capLegend(34))
        assertEquals("、", keyboard.capLegend(slotOf(KeyboardPage.NUMBERS, "、")))
        assertEquals("“", keyboard.capLegend(slotOf(KeyboardPage.NUMBERS, "“")))
        assertEquals("返回", keyboard.capLegend(28))
        keyboard.rows = KeyboardLayout.rows(KeyboardPage.SYMBOLS, language = InputLanguage.CHINESE)
        assertEquals("「", keyboard.capLegend(slotOf(KeyboardPage.SYMBOLS, "「")))
        assertEquals("［", keyboard.capLegend(slotOf(KeyboardPage.SYMBOLS, "［")))
        assertEquals("=", keyboard.capLegend(slotOf(KeyboardPage.SYMBOLS, "=")))
    }

    @Test
    fun caseChangeWithSecondFingerDoesNotDropKeyOrPreview() {
        val typed = typing()
        down(0, center("q"))
        host.idle(40)
        assertTrue(keyboard.strokeSlots.contains(0))
        // The emulator may spend longer than the hold timeout waiting for the
        // first GL frame. Keep the actual Shift contact 40 ms after q.
        points[1] = center(FunctionKeyID.shift)
        send(MotionEvent.ACTION_POINTER_DOWN, 1, downTime + 40)
        host.idle(40)
        host.run {
            assertTrue("${keyboard.strokeSlots}", keyboard.strokeSlots.contains(0))
            assertEquals(ShiftState.ONE_SHOT, engine.shift)
            assertEquals("Q", keyboard.capLegend(0))
        }
        assertTrue(shown().isNotEmpty())
        up(1)
        up(0)
        settle()
        // q 在第二指落下时已按按下顺序先提交了一次（小写 q）；随后松手不重复也不丢键。
        assertEquals("q", typed.toString())
    }

    @Test
    fun chineseMultiCharacterLegendsFitAndShowAsText() {
        host.run { keyboard.setLanguage(InputLanguage.CHINESE) }
        host.run {
            keyboard.rows = KeyboardLayout.rows(KeyboardPage.NUMBERS, language = InputLanguage.CHINESE)
            keyboard.setShiftState(ShiftState.OFF)
        }
        host.idle(300)
        assertEquals("返回", keyboard.capLegend(28))
        assertEquals("=\\<", keyboard.capLegend(19))
        assertTrue(keyboard.capLegendScale(28) >= 0.6f)
        assertTrue(keyboard.capLegendScale(19) >= 0.6f)

        host.run { keyboard.rows = KeyboardLayout.rows(KeyboardPage.SYMBOLS, language = InputLanguage.CHINESE) }
        host.idle(300)
        assertEquals("?123", keyboard.capLegend(19))
        assertTrue(keyboard.capLegendScale(19) >= 0.6f)

        host.run { keyboard.rows = KeyboardLayout.rows(KeyboardPage.LETTERS, language = InputLanguage.CHINESE, composing = true) }
        host.idle(300)
        assertEquals("分词", keyboard.capLegend(19))
        assertTrue(keyboard.capLegendScale(19) >= 0.6f)
    }
}

