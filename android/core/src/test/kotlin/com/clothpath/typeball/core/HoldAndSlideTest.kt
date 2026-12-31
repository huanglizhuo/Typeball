package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** R28 (long press on a letter) and R29 (slide left on ⌫), the parts the session decides. */
class HoldAndSlideTest {
    private val scheduler = FakeScheduler()
    private val settings = FakeSettings()
    private val sounds = FakeSounds()
    private val container = FakeContainer()
    private val proxy = FakeProxy()
    private val keyboard get() = container.keyboardView
    private var session = session(TypingSession.Host.KEYBOARD_EXTENSION)

    private fun session(host: TypingSession.Host) = TypingSession(
        host, settings, sounds, scheduler, CandidateEngine(listOf("pocket")), PinyinEngine(FakeRime()),
    )

    private fun start(text: String = "") {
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

    private fun slide(words: Int) = keyboard.onDeleteSlide!!(words)
    private fun lift() = keyboard.onDeleteSlideEnd!!(true)

    @Test
    fun holdSymbolsFollowLanguageAndId() {
        val en = KeyboardLayout.holdSymbols(InputLanguage.ENGLISH)
        assertEquals(('a'..'z').map { "$it" }.toSet(), en.keys)
        for ((id, symbol) in mapOf("a" to "@", "d" to "$", "k" to "(", "l" to ")", "z" to "*", "x" to "\"", "c" to "'", "v" to ":")) {
            assertEquals(symbol, en[id])
        }
        val zh = KeyboardLayout.holdSymbols(InputLanguage.CHINESE)
        for ((id, symbol) in mapOf("k" to "（", "l" to "）", "z" to "、", "x" to "“", "c" to "”", "v" to "：", "b" to "；", "n" to "！", "m" to "？",
            "。" to "…", "_" to "—", "<" to "《", ">" to "》", "［" to "【", "］" to "】")) {
            assertEquals(symbol, zh[id])
        }
        assertEquals(26, en.size)
        assertEquals(32, zh.size)
    }

    /** R28.4: 长按结果按 id 给出，组词中先上首选再上它。 */
    @Test
    fun aHeldSymbolTypesDirectlyPerLanguage() {
        settings.language = InputLanguage.CHINESE
        start()
        press("n", "i")
        press(KeyboardLayout.holdSymbols(InputLanguage.CHINESE).getValue("n"))
        assertEquals("你！", proxy.text)
        press("w", "o", KeyboardLayout.holdSymbols(InputLanguage.CHINESE).getValue("q"))
        assertTrue(proxy.text, proxy.text.endsWith("1"))

        // 中文句号键长按出省略号，试打页把已落墨的句号换成「……」。
        session = session(TypingSession.Host.IN_APP_DEMO)
        start()
        press("。")
        assertEquals("。", proxy.text)
        keyboard.onHoldReplace!!("…")
        assertEquals("……", proxy.text)
    }

    /** R28.4: a one-shot Shift is left alone by a symbol, as for any non-letter on the letters page. */
    @Test
    fun aSymbolDoesNotUseUpShift() {
        start("x ")
        press(FunctionKeyID.shift, "1", "a")
        assertEquals("x 1A", proxy.text)
    }

    /** R28.7: the trial page has the letter already; the symbol takes its place. */
    @Test
    fun theTrialPageReplacesTheLetterWithTheSymbol() {
        session = session(TypingSession.Host.IN_APP_DEMO)
        start("hi ")
        press(FunctionKeyID.shift, "q")
        keyboard.onHoldReplace!!("1")
        assertEquals("hi 1", proxy.text)
        press("a")
        assertEquals("Shift survives the replaced letter", "hi 1A", proxy.text)

        settings.language = InputLanguage.CHINESE
        start()
        press("n", "i")
        keyboard.onHoldReplace!!("8")
        assertEquals("only the held letter goes", "n8", proxy.text)
    }

    @Test
    fun theSettingIsStoredAndApplied() {
        start()
        container.actions.onHoldForSymbols!!(false)
        assertEquals(false, settings.holdForSymbols)
    }

    @Test
    fun slidingSelectsWholeWordsAndGivesThemBack() {
        start("one two three")
        slide(1)
        assertEquals("three", container.selection)
        assertEquals("nothing is touched while selecting", "one two three", proxy.text)
        slide(2)
        assertEquals("two three", container.selection)
        slide(9)
        assertEquals("it stops at the start of the text", "one two three", container.selection)
        assertEquals(3, container.selectionSteps)
        slide(1)
        assertEquals("three", container.selection)
        lift()
        assertEquals("one two ", proxy.text)
        assertNull(container.selection)
    }

    @Test
    fun liftingWithNothingSelectedDeletesNothing() {
        start("one two")
        slide(1)
        slide(0)
        assertNull(container.selection)
        lift()
        assertEquals("one two", proxy.text)
        assertNull(container.undoTitle)
    }

    @Test
    fun aDroppedSelectionDeletesNothing() {
        start("one two")
        slide(2)
        keyboard.onDeleteSlideEnd!!(false)
        assertNull(container.selection)
        assertEquals("one two", proxy.text)
        press("a")
        assertEquals("one twoa", proxy.text)
    }

    @Test
    fun undoGivesTheWordsBackForSixSeconds() {
        start("一二 three\nfour")
        slide(3)
        assertEquals("three\nfour", container.selection)
        assertEquals(3, container.selectionSteps)
        lift()
        assertEquals("一二 ", proxy.text)
        assertEquals("three⏎four", container.undoTitle)
        container.undo!!()
        assertEquals("一二 three\nfour", proxy.text)
        assertNull(container.undoTitle)

        slide(1)
        lift()
        scheduler.advance(6.1)
        assertNull(container.undoTitle)
    }

    /** R29.5: the same checks as for a candidate: a moved caret withdraws the offer. */
    @Test
    fun undoIsWithdrawnWhenTheTextChanges() {
        start("one two")
        slide(1)
        lift()
        proxy.text = "elsewhere"
        session.textDidChange()
        assertNull(container.undoTitle)
    }

    @Test
    fun theFirstStepTakesTheWholePinyinAndNoText() {
        settings.language = InputLanguage.CHINESE
        start("已有")
        press("n", "i", "h", "a", "o")
        slide(3)
        assertEquals("nihao", container.selection)
        assertEquals(0, container.selectionSteps)
        lift()
        assertEquals("", container.preedit)
        assertEquals("已有", proxy.text)
    }

    @Test
    fun nothingIsDeletedWhenTheHostChangesTheText() {
        start("one two")
        slide(1)
        proxy.text = "one two more"
        session.textDidChange()
        assertNull(container.selection)
        slide(2)
        assertNull(container.selection)
        lift()
        assertEquals("one two more", proxy.text)

        // Changed without the host saying so.
        slide(1)
        proxy.text = "other"
        lift()
        assertEquals("other", proxy.text)
    }

    @Test
    fun aPasswordShowsDotsAndOffersNoUndo() {
        proxy.traits = FieldTraits(isPassword = true)
        start("secret words")
        slide(1)
        assertEquals("•••••", container.selection)
        assertEquals(0, container.selectionSteps)
        lift()
        assertEquals("secret ", proxy.text)
        assertNull(container.undoTitle)
    }

    @Test
    fun leavingTheKeyboardDropsTheSelection() {
        start("one two")
        slide(1)
        session.keyboardWillDisappear()
        assertNull(container.selection)
        assertEquals("one two", proxy.text)
    }
}
