package com.clothpath.typeball.core

import java.util.UUID
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** R63: the delete drag the double tap on the ball starts. */
class BallEraseTest {
    private val scheduler = FakeScheduler()
    private val settings = FakeSettings()
    private val container = FakeContainer()
    private val proxy = FakeProxy()
    private val keyboard get() = container.keyboardView
    private val session = TypingSession(
        TypingSession.Host.KEYBOARD_EXTENSION, settings, FakeSounds(), scheduler,
        CandidateEngine(englishStore, mixed = resources.resolve("mixed-words.txt").readText()), PinyinEngine(FakeRime()),
    )

    private fun start(text: String) {
        proxy.text = text
        session.attach(container, proxy)
        scheduler.runBackground()
    }

    private fun press(vararg keys: String) {
        for (key in keys) {
            scheduler.advance(1.0)
            container.onKey!!(key)
            scheduler.runBackground()
        }
    }

    private fun erase(steps: Int) = keyboard.onEraseStep!!(steps)

    @Test
    fun leftDeletesRightPutsBackAndOneUndoRestoresTheRest() {
        start("hello")
        keyboard.startErase()
        assertEquals(0, container.erased)
        erase(-3)
        assertEquals("he", proxy.text)
        erase(1)
        assertEquals("hel", proxy.text)
        assertEquals(2, container.erased)
        assertEquals("hel", keyboard.cursorContexts.last())
        assertEquals("每字一震", 5, keyboard.haptics)
        erase(-2)
        erase(1)
        assertEquals("he", proxy.text)
        keyboard.endErase()
        assertEquals("llo", container.undoTitle)
        container.undo()
        assertEquals("hello", proxy.text)
    }

    @Test
    fun itStopsAtTheStartAndPuttingEverythingBackLeavesNoUndo() {
        start("ab")
        keyboard.startErase()
        erase(-5)
        assertEquals(2, proxy.deletes)
        erase(5)
        assertEquals("ab", proxy.text)
        assertEquals(5, keyboard.haptics)
        keyboard.endErase()
        assertNull(container.undoTitle)
    }

    @Test
    fun aDoubleTapAloneIsNotAnEdit() {
        start("ab")
        session.paste("cd")
        keyboard.startErase()
        keyboard.endErase()
        // 粘贴的撤销还在。
        container.undo()
        assertEquals("ab", proxy.text)
    }

    @Test
    fun newlinesEmojiAndChineseComeBackExactly() {
        val text = "a中\n👨‍👩‍👧b"
        start(text)
        keyboard.startErase()
        erase(-4)
        assertEquals("a", proxy.text)
        keyboard.endErase()
        assertEquals("中⏎👨‍👩‍👧b", container.undoTitle)
        scheduler.advance(5.9)
        container.undo()
        assertEquals(text, proxy.text)
    }

    @Test
    fun aSecureFieldShowsNeitherUndoNorCount() {
        proxy.traits = FieldTraits(isPassword = true)
        start("secret")
        keyboard.startErase()
        erase(-2)
        assertEquals(0, container.erased)
        erase(1)
        assertEquals("secre", proxy.text)
        keyboard.endErase()
        assertNull(container.undoTitle)
        assertEquals(emptyList<String>(), keyboard.cursorContexts.filterNotNull())
    }

    @Test
    fun withoutContextEachStepIsABackspaceThatCannotBePutBack() {
        start("abc")
        proxy.hidden = true
        keyboard.startErase()
        erase(-2)
        erase(2)
        keyboard.endErase()
        assertEquals("a", proxy.text)
        assertNull(container.undoTitle)
    }

    @Test
    fun aTextTheAppChangedHasNothingToPutBack() {
        start("hello")
        keyboard.startErase()
        erase(-2)
        proxy.text = "xyz"
        session.textDidChange()
        erase(2)
        assertEquals("xyz", proxy.text)
        erase(-1)
        keyboard.endErase()
        assertEquals("z", container.undoTitle)
    }

    @Test
    fun anotherFieldEndsTheModeWithoutAnUndo() {
        start("hello")
        keyboard.startErase()
        erase(-2)
        proxy.documentID = UUID.randomUUID()
        proxy.text = "other"
        session.textDidChange()
        assertEquals(false, keyboard.erasing)
        assertNull(container.undoTitle)
        assertEquals("other", proxy.text)
    }

    @Test
    fun aKeyALanguageChangeAndHidingEndTheMode() {
        start("hello")
        for (exit in listOf<() -> Unit>(
            { press("a") }, { press(FunctionKeyID.language) }, { session.paste("x") }, { session.keyboardWillDisappear() },
        )) {
            keyboard.startErase()
            exit()
            assertEquals(false, keyboard.erasing)
        }
    }

    @Test
    fun pinyinIsErasedAndPutBackWithoutTouchingTheText() {
        settings.language = InputLanguage.CHINESE
        start("前")
        press("n", "i")
        keyboard.startErase()
        erase(-5)
        assertEquals("", container.preedit)
        assertEquals(0, proxy.deletes)
        erase(5)
        assertEquals("ni", container.preedit)
        keyboard.endErase()
        assertEquals("前", proxy.text)
        assertNull(container.undoTitle)
    }
}
