package com.clothpath.typeball.core

import java.util.UUID
import org.junit.Assert.assertEquals
import org.junit.Test

/** R34: the keyboard's ball counts its own steps. */
class BallStepTest {
    private val scheduler = FakeScheduler()
    private val settings = FakeSettings()
    private val container = FakeContainer()
    private val proxy = FakeProxy()
    private var session = session(TypingSession.Host.KEYBOARD_EXTENSION)
    private val carets get() = container.keyboardView.carets
    private val cell get() = carets.last()

    private fun session(host: TypingSession.Host) = TypingSession(
        host, settings, FakeSounds(), scheduler,
        CandidateEngine(englishStore, mixed = resources.resolve("mixed-words.txt").readText()), PinyinEngine(FakeRime()),
    )

    /** [text] is what the field already holds; the ball starts at home whatever it is. */
    private fun start(text: String = "") {
        proxy.text = text
        session.attach(container, proxy)
        scheduler.runBackground()
        carets.clear()
        carets.add(0)
    }

    private fun press(vararg keys: String) {
        for (key in keys) {
            scheduler.advance(1.0)
            container.onKey!!(key)
            scheduler.runBackground()
        }
    }

    private fun type(text: String) = press(*text.map { if (it == ' ') "space" else it.toString() }.toTypedArray())
    private fun delete() = press(FunctionKeyID.delete)
    private fun space() = press(FunctionKeyID.space)
    private fun enter() = press(FunctionKeyID.`return`)
    private fun paste(text: String) = session.paste(text)
    private fun drag(steps: Int) = container.keyboardView.onCursorStep!!(steps)

    /** The cells the ball went to during [action], repeats dropped, as the view drops them. */
    private fun moves(action: () -> Unit): List<Int> {
        var last = cell
        val from = carets.size
        action()
        return carets.drop(from).filter { cell -> (cell != last).also { last = cell } }
    }

    @Test
    fun nineteenLettersWrapAndTheFirstDeleteGoesBackToTheEnd() {
        start()
        type("a".repeat(18))
        assertEquals(18, cell)
        type("a")
        assertEquals(0, cell)
        delete()
        assertEquals(18, cell)
    }

    @Test
    fun deletingToAKnownEmptyTextGoesHomeAndAnEmptyFieldStays() {
        start("xyz")
        type("a")
        assertEquals(1, cell)
        repeat(4) { delete() }
        assertEquals("", proxy.text)
        assertEquals(0, cell)
        assertEquals(emptyList<Int>(), moves { delete() })
    }

    @Test
    fun anUnknownContextStillTravels() {
        start()
        proxy.hidden = true
        type("abc")
        assertEquals(3, cell)
        delete()
        assertEquals(2, cell)
        scheduler.advance(0.085)
        session.handleDeleteRepeat() // A deleted selection reads the same way: one step.
        assertEquals(1, cell)
    }

    @Test
    fun aStaleOrTruncatedContextDoesNotMoveTheBall() {
        start()
        type("abcde")
        proxy.stale = "de"
        session.textDidChange()
        assertEquals(5, cell)
        type("f")
        assertEquals(6, cell)
    }

    @Test
    fun anEmptyContextReportedLateDoesNotPullTheBallBack() {
        start()
        proxy.stale = ""
        type("a")
        assertEquals(1, cell)
        session.textDidChange()
        assertEquals(1, cell)
    }

    @Test
    fun theHostEmptyingTheFieldGoesHomeAndOtherChangesDoNot() {
        start()
        type("abc")
        for (text in listOf("abc and more", "a", "zzzzzzzz")) {
            proxy.text = text
            session.textDidChange()
            assertEquals(3, cell)
        }
        proxy.after = "rest" // A tap at the very start: nothing before, something after.
        proxy.text = ""
        session.textDidChange()
        assertEquals(3, cell)
        proxy.text = "abc"
        proxy.after = ""
        session.textDidChange()
        proxy.text = ""
        session.textDidChange()
        assertEquals(0, cell)
    }

    @Test
    fun theHostRemovingASelectionGoesHome() {
        start()
        type("abc")
        proxy.hidden = true // Select all.
        session.textDidChange()
        proxy.hidden = false
        proxy.text = "" // Cut.
        session.textDidChange()
        assertEquals(0, cell)
    }

    @Test
    fun aLateEmptyAfterALetterReplacedASelectionDoesNotGoHome() {
        start()
        type("abc")
        proxy.hidden = true
        session.textDidChange()
        type("x")
        proxy.hidden = false
        proxy.stale = ""
        session.textDidChange()
        assertEquals(4, cell)
    }

    @Test
    fun theHostEmptyingTheFieldDuringACompositionGoesHome() {
        settings.language = InputLanguage.CHINESE
        start("好")
        type("ni")
        proxy.text = ""
        session.textDidChange()
        assertEquals("", container.preedit)
        assertEquals(0, cell)
    }

    @Test
    fun aCompositionInAnEmptyFieldStaysWhenEmptyIsReportedAgain() {
        settings.language = InputLanguage.CHINESE
        start()
        type("ni")
        session.textDidChange()
        assertEquals("ni", container.preedit)
        assertEquals(2, cell)
    }

    @Test
    fun anotherFieldStartsAtHome() {
        start()
        type("abc")
        proxy.documentID = UUID.randomUUID()
        proxy.text = "other"
        session.textDidChange()
        assertEquals(0, cell)
    }

    @Test
    fun aKeyboardThatComesBackStartsAtHome() {
        start()
        type("abc")
        session.keyboardWillDisappear()
        assertEquals(0, cell)
        session.keyboardDidAppear()
        type("d")
        assertEquals(1, cell)
    }

    @Test
    fun returnGoesHomeWithANewlineAndWithAnAction() {
        start()
        type("abc")
        enter()
        assertEquals(0, cell)
        proxy.returnActs = true
        type("abc")
        enter()
        assertEquals(0, cell)
    }

    @Test
    fun aPasteAdvancesByItsGraphemesFromItsLastLine() {
        start()
        paste("x".repeat(25))
        assertEquals(6, cell)
        paste("👨‍👩‍👧é")
        assertEquals(8, cell)
        paste("one\ntwo\n" + "y".repeat(21))
        assertEquals(2, cell)
        paste("end\n")
        assertEquals(0, cell)
    }

    @Test
    fun aSuggestionMovesOnceWithOrWithoutCompletionAnimation() {
        settings.animatesCompletions = true
        start()
        type("poc")
        val word = container.words[0]
        assertEquals(listOf(word.length + 1), moves { container.onCandidateSelected!!(0) })
        assertEquals("纯表现动画不再推动纸车", emptyList<Int>(), moves { scheduler.advance(2.0) })
        assertEquals(word.length + 1, cell)

        settings.animatesCompletions = false
        enter()
        type("poc")
        assertEquals(listOf(word.length + 1), moves { container.onCandidateSelected!!(0) })
    }

    @Test
    fun aCorrectionAndItsUndoMoveOnceToTheNetPosition() {
        start()
        type("i saw teh")
        assertEquals(9, cell)
        assertEquals(listOf(10), moves { space() })
        assertEquals("I saw the ", proxy.text)
        assertEquals(listOf(9), moves { delete() })
    }

    @Test
    fun punctuationThatTakesTheAutomaticSpaceMovesOnce() {
        settings.animatesCompletions = false
        start()
        type("poc")
        container.onCandidateSelected!!(0)
        val end = cell
        press(FunctionKeyID.numbers)
        assertEquals(emptyList<Int>(), moves { press(".") })
        assertEquals(end, proxy.text.length)
    }

    @Test
    fun pinyinLettersTravelAndCommittingThemDoesNot() {
        settings.language = InputLanguage.CHINESE
        start()
        type("nihao")
        assertEquals(5, cell)
        delete()
        assertEquals(4, cell)
        scheduler.advance(0.085)
        session.handleDeleteRepeat()
        assertEquals(3, cell)
        type("ao")
        assertEquals(emptyList<Int>(), moves { space() })
        type("ni")
        assertEquals(emptyList<Int>(), moves { container.onPinyinCandidate!!(0) })
        type("ni")
        assertEquals(emptyList<Int>(), moves { enter() })
        type("ni")
        assertEquals(11, cell)
        press(FunctionKeyID.numbers, ",")
        assertEquals(12, cell)
        press("…")
        assertEquals("……", proxy.text.takeLast(2))
        assertEquals(14, cell)
        press(FunctionKeyID.letters)
        type("ni")
        assertEquals(emptyList<Int>(), moves { press(FunctionKeyID.language) })
    }

    @Test
    fun restoredPinyinCountsItsLetters() {
        settings.language = InputLanguage.CHINESE
        start("好")
        type("ni")
        session.keyboardWillDisappear()
        session.keyboardDidAppear()
        assertEquals("ni", container.preedit)
        assertEquals(2, cell)
    }

    @Test
    fun aSlideOnDeleteTakesWordsOrTheWholeComposition() {
        start()
        type("one two")
        container.keyboardView.onDeleteSlide!!(1)
        assertEquals(listOf(4), moves { container.keyboardView.onDeleteSlideEnd!!(true) })
        assertEquals(listOf(7), moves { container.undo() })

        settings.language = InputLanguage.CHINESE
        session.reloadSettings()
        type("nihao")
        container.keyboardView.onDeleteSlide!!(1)
        assertEquals(listOf(7), moves { container.keyboardView.onDeleteSlideEnd!!(true) })
    }

    @Test
    fun draggingTheSpaceBarMovesTheBallWithinTheText() {
        start("0123456789")
        type("ab")
        drag(-1)
        assertEquals(1, cell)
        drag(-3)
        assertEquals(17, cell)
        drag(2)
        assertEquals(0, cell)
        drag(9) // Only two characters are left after the caret.
        assertEquals(2, cell)
        drag(-30)
        assertEquals(0, cell)
        proxy.hidden = true
        drag(-2)
        assertEquals(17, cell)
    }

    @Test
    fun everyCursorStepHandsTheBallTheTextBeforeTheCaret() {
        start("abc")
        drag(-1)
        drag(-1)
        drag(1)
        drag(9)
        drag(9) // Nothing left to move over: no call.
        assertEquals(listOf<String?>("ab", "a", "ab", "abc"), container.keyboardView.cursorContexts)
    }

    @Test
    fun theCursorCharacterIsLookedUpOnTheBallThatIsOn() {
        val ink = SelectricInk()
        fun glyph(before: String?, wheel: TypeWheel = TypeWheel.LOWERCASE) =
            ink.point(before, wheel) { if (it == '打'.code) 'D' else null }?.glyph
        assertEquals("a", glyph("A"))
        assertEquals("D", glyph("d", TypeWheel.LETTERS))
        assertEquals("d", glyph("打"))
        assertEquals(",", glyph("好，", TypeWheel.NUMBERS))
        for (rest in listOf(null, "", " \n", "😀", "✓", "😀 ")) {
            assertEquals(rest, null, glyph(rest))
            assertEquals(null, ink.cell(TypeWheel.LOWERCASE))
        }
        // R62.6 空白后指向前一个可见字符，不点亮。
        for (rest in listOf("a ", "a\n")) {
            assertEquals("a", glyph(rest))
            assertEquals(false, ink.lit(TypeWheel.LOWERCASE))
        }
        glyph("x")
        assertEquals(true, ink.lit(TypeWheel.LOWERCASE))
        assertEquals("x", ink.cell(TypeWheel.LOWERCASE)?.glyph)
    }

    @Test
    fun theTrialPageIsLeftToItsPaper() {
        session = session(TypingSession.Host.IN_APP_DEMO)
        session.attach(container, proxy)
        type("abc")
        space()
        delete()
        paste("def")
        drag(-1)
        session.keyboardWillDisappear()
        assertEquals(emptyList<Int>(), carets)
    }
}
