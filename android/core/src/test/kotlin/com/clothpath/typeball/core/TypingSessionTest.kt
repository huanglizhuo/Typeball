package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TypingSessionTest {
    private val scheduler = FakeScheduler()
    private val settings = FakeSettings()
    private val sounds = FakeSounds()
    private val rime = FakeRime()
    private val container = FakeContainer()
    private val proxy = FakeProxy()
    private val session = TypingSession(
        TypingSession.Host.KEYBOARD_EXTENSION, settings, sounds, scheduler,
        CandidateEngine(listOf("pocket", "pockets"), mapOf("my" to listOf("pocket"))), PinyinEngine(rime),
    )

    private fun start(text: String = "") {
        proxy.text = text
        session.attach(container, proxy)
        scheduler.runBackground()
    }

    private fun press(vararg keys: String, gap: Double = 1.0) {
        for (key in keys) {
            scheduler.advance(gap)
            container.onKey!!(key)
            scheduler.runBackground()
        }
    }

    private fun type(text: String) = press(*text.map { if (it == ' ') "space" else it.toString() }.toTypedArray())

    private fun select(index: Int = 0) {
        container.onCandidateSelected!!(index)
        scheduler.runBackground()
    }

    @Test
    fun completionTypesOneCharacterAtATime() {
        start("my poc")
        assertEquals(listOf("pocket", "pockets"), container.words)
        select()
        assertEquals("my pock", proxy.text)
        scheduler.advance(0.115)
        assertEquals("my pocke", proxy.text)
        scheduler.advance(1.0)
        assertEquals("my pocket ", proxy.text)
        assertEquals(listOf("k", "e", "t", " "), container.keyboardView.animated)
        assertEquals("恢复 poc", container.undoTitle)
    }

    @Test
    fun aKeyFinishesThePendingCompletionAndCaretMovesAbandonIt() {
        start("my poc")
        select()
        press("a", gap = 0.01)
        assertEquals("my pocket a", proxy.text)

        start("my poc")
        select()
        proxy.text = "elsewhere"
        session.textDidChange()
        scheduler.advance(1.0)
        assertEquals("elsewhere", proxy.text)
    }

    @Test
    fun inAppDemoStrikesEachKey() {
        val demo = TypingSession(TypingSession.Host.IN_APP_DEMO, settings, sounds, scheduler, CandidateEngine(listOf("pocket")))
        proxy.text = "poc"
        demo.attach(container, proxy)
        scheduler.runBackground()
        demo.selectCandidate(0)
        scheduler.advance(1.0)
        assertEquals("pocket ", proxy.text)
        assertEquals(listOf("k", "e", "t", "space"), container.keyboardView.animated)
    }

    @Test
    fun undoRestoresTheTypedWordForSixSeconds() {
        settings.animatesCompletions = false
        start("my poc")
        select()
        assertEquals("my pocket ", proxy.text)
        scheduler.advance(5.9)
        assertEquals("恢复 poc", container.undoTitle)
        container.undo()
        assertEquals("my poc", proxy.text)
        assertNull(container.undoTitle)

        start("my ")
        select()
        assertEquals("撤销插入", container.undoTitle)
        scheduler.advance(6.1)
        assertNull(container.undoTitle)
    }

    @Test
    fun automaticBoundary() {
        settings.animatesCompletions = false
        start("my poc")
        select()
        press(".")
        assertEquals("my pocket.", proxy.text)
        start("my poc")
        select()
        press("space")
        assertEquals("my pocket ", proxy.text)
        press("space", gap = 0.2)
        assertEquals("my pocket. ", proxy.text)
        start("my poc")
        select()
        proxy.text += "x "
        session.textDidChange()
        press(".")
        assertEquals("my pocket x .", proxy.text)
    }

    @Test
    fun doubleSpacePeriod() {
        start("Hi")
        press("space")
        press("space", gap = 0.2)
        assertEquals("Hi. ", proxy.text)
        press("space", gap = 1.0)
        assertEquals("Hi.  ", proxy.text)
    }

    @Test
    fun passwordFieldsHaveNoCandidatesPinyinPeriodOrLearning() {
        settings.language = InputLanguage.CHINESE
        proxy.traits = FieldTraits(isPassword = true, autocapitalizationType = AutocapitalizationType.NONE)
        start("my poc")
        assertTrue(container.items.isEmpty())
        assertEquals(InputLanguage.ENGLISH, container.shownLanguage)
        assertFalse(rime.learns)
        press("space")
        press("space", gap = 0.2)
        assertEquals("my poc  ", proxy.text)
        press("a")
        assertEquals("", container.preedit)
        assertEquals(InputLanguage.CHINESE, settings.language)

        proxy.traits = FieldTraits()
        session.textDidChange()
        assertTrue(rime.learns)
        assertEquals(InputLanguage.CHINESE, container.shownLanguage)
        proxy.traits = FieldTraits(noPersonalizedLearning = true)
        session.textDidChange()
        assertFalse(rime.learns)
    }

    @Test
    fun pinyinComposition() {
        settings.language = InputLanguage.CHINESE
        start()
        type("nihao")
        assertEquals("", proxy.text)
        assertEquals("nihao", container.preedit)
        container.onPinyinCandidate!!(1)
        assertEquals("你hao", container.preedit)
        press("space")
        assertEquals("你好", proxy.text)
        type("ni")
        press("return")
        assertEquals("你好ni", proxy.text)
        type("hao")
        press("numbers", ".")
        assertEquals("你好ni好。", proxy.text)
        press("letters", "shift", "a")
        assertEquals("你好ni好。A", proxy.text)
    }

    @Test
    fun caretMoveDiscardsCompositionButLateReportsDoNot() {
        settings.language = InputLanguage.CHINESE
        start("x")
        type("ni")
        press("space")
        type("hao")
        session.textDidChange()
        assertEquals("hao", container.preedit)
        proxy.text = "somewhere else"
        session.textDidChange()
        assertEquals("", container.preedit)

        proxy.hidden = true
        type("ni")
        proxy.hidden = false
        session.textDidChange()
        assertEquals("ni", container.preedit)
    }

    @Test
    fun deleteRepeatStopsAtTheEndOfTheComposition() {
        settings.language = InputLanguage.CHINESE
        start("ab")
        type("ni")
        repeat(2) { scheduler.advance(0.1); session.handleDeleteRepeat() }
        assertEquals("", container.preedit)
        repeat(3) { scheduler.advance(0.1); session.handleDeleteRepeat() }
        assertEquals("ab", proxy.text)
        scheduler.advance(0.4)
        session.handleDeleteRepeat()
        assertEquals("a", proxy.text)
    }

    @Test
    fun languageSwitching() {
        val seen = ArrayList<InputLanguage>()
        session.onLanguageChanged = { seen.add(it) }
        start()
        press(FunctionKeyID.language)
        assertEquals(InputLanguage.CHINESE, settings.language)
        type("ni")
        press(FunctionKeyID.language)
        assertEquals("ni", proxy.text)
        assertEquals(InputLanguage.ENGLISH, seen.last())

        // A URL field forces English; switching there does not change the stored choice.
        settings.language = InputLanguage.CHINESE
        proxy.traits = FieldTraits(KeyboardType.URL)
        session.textDidChange()
        assertEquals(InputLanguage.ENGLISH, container.shownLanguage)
        press(FunctionKeyID.language)
        assertEquals(InputLanguage.CHINESE, container.shownLanguage)
        press(FunctionKeyID.language)
        assertEquals(InputLanguage.CHINESE, settings.language)
    }

    @Test
    fun numericAndShortcutPages() {
        proxy.traits = FieldTraits(KeyboardType.NUMBER_PAD)
        start("1")
        assertEquals(KeyboardPage.NUMBERS, session.engine.page)
        assertTrue(container.items.isEmpty())
        proxy.traits = FieldTraits()
        session.textDidChange()
        assertEquals(KeyboardPage.LETTERS, session.engine.page)
        press("numbers")
        assertEquals(listOf("!", "?", "&"), container.words)
        select(1)
        assertEquals("1?", proxy.text)
        press("symbols")
        assertEquals(listOf("!", "?", "·"), container.words)
        start("")
        press("letters")
        assertEquals(listOf("I’m", "I", "The"), container.words)
    }

    @Test
    fun staleLookupsAndStaleSelectionsAreDropped() {
        scheduler.deliverCancelled = true
        proxy.text = "my poc"
        session.attach(container, proxy)
        proxy.text = "zz"
        session.textDidChange()
        scheduler.runBackground()
        assertTrue(container.items.isEmpty())

        start("poc")
        proxy.text = "other"
        select()
        assertEquals("other", proxy.text)
    }

    @Test
    fun whenSoundsPlay() {
        start()
        container.onStrike!!("a")
        container.onStrike!!("space")
        session.isReduceMotionEnabled = { true }
        container.onStrike!!("a")
        container.keyboardView.onMechanism!!(SelectricSound.FEED)
        assertEquals(listOf("a" to 0.46f, "space" to 0.62f, "a" to 0.62f, "mech-feed" to 0.20f), sounds.played)
        sounds.played.clear()
        session.keyboardWillDisappear()
        container.onStrike!!("a")
        session.setSoundEnabled(false)
        container.onStrike!!("a")
        assertTrue(sounds.played.isEmpty())
    }

    // 自动大写（R6）

    private fun hostCallbacks() = repeat(3) { session.textDidChange() }

    @Test
    fun cancelledAutoShiftStaysOffSoIPhoneCanStartASentence() {
        start()
        assertEquals(ShiftState.ONE_SHOT, session.engine.shift)
        press("shift")
        hostCallbacks()
        assertEquals(ShiftState.OFF, session.engine.shift)
        press("i")
        hostCallbacks()
        press("shift", "p", "h", "o", "n", "e")
        assertEquals("iPhone", proxy.text)
    }

    @Test
    fun staleCallbackDoesNotCapitaliseTheSecondLetter() {
        start()
        proxy.stale = "" // The host has not caught up with the insert.
        press("h")
        session.textDidChange()
        assertEquals(ShiftState.OFF, session.engine.shift)
        press("i")
        proxy.stale = null
        session.textDidChange()
        assertEquals("Hi", proxy.text)
        assertEquals(ShiftState.OFF, session.engine.shift)
    }

    @Test
    fun allCharactersKeepsEveryLetterUpperCaseWhateverTheContext() {
        proxy.traits = FieldTraits(autocapitalizationType = AutocapitalizationType.ALL_CHARACTERS)
        for (hidden in listOf(false, true)) {
            proxy.hidden = hidden
            proxy.stale = "" // A late host; ignored while the context is hidden.
            start()
            press("a", "b")
            session.textDidChange()
            press("c", "shift")
            assertEquals(ShiftState.OFF, session.engine.shift)
            session.textDidChange()
            assertEquals(ShiftState.OFF, session.engine.shift)
            press("d", "e", "f")
            assertEquals("ABCdEF", proxy.text)
        }
    }

    @Test
    fun autoShiftFollowsSentenceStarts() {
        start()
        type("hi. ")
        assertEquals("Hi. ", proxy.text)
        assertEquals(ShiftState.ONE_SHOT, session.engine.shift)
        press("delete", "delete", "delete", "delete")
        assertEquals("", proxy.text)
        assertEquals(ShiftState.ONE_SHOT, session.engine.shift)
    }

    @Test
    fun caretMovesClearOnlyTheAutomaticShift() {
        start()
        proxy.text = "abc"
        session.textDidChange()
        assertEquals(ShiftState.OFF, session.engine.shift)
        press("shift")
        proxy.text = "ab"
        session.textDidChange()
        assertEquals(ShiftState.ONE_SHOT, session.engine.shift)
    }

    @Test
    fun doubleTapLocksFromTheAutomaticShift() {
        start()
        press("shift", "shift", gap = 0.1)
        assertEquals(ShiftState.LOCKED, session.engine.shift)
        type("ab")
        assertEquals("AB", proxy.text)
    }

    @Test
    fun noAutoShiftWithoutContextOrCapitalizationOrInChinese() {
        proxy.hidden = true
        start()
        assertEquals(ShiftState.OFF, session.engine.shift)
        proxy.hidden = false
        proxy.traits = FieldTraits(autocapitalizationType = AutocapitalizationType.NONE)
        start()
        assertEquals(ShiftState.OFF, session.engine.shift)
        proxy.traits = FieldTraits()
        settings.language = InputLanguage.CHINESE
        start()
        assertEquals(ShiftState.OFF, session.engine.shift)
    }

    // 空格回字母页、中文符号（R7）

    @Test
    fun spaceReturnsToLettersExceptOnNumberFields() {
        start("a")
        press("numbers", "1", "space")
        assertEquals(KeyboardPage.LETTERS, session.engine.page)
        press("numbers", "symbols", "space")
        assertEquals(KeyboardPage.LETTERS, session.engine.page)
        press("numbers", "return")
        assertEquals(KeyboardPage.NUMBERS, session.engine.page)
        proxy.traits = FieldTraits(keyboardType = KeyboardType.NUMBER_PAD)
        start()
        press("1", "space")
        assertEquals(KeyboardPage.NUMBERS, session.engine.page)
    }

    @Test
    fun spaceOnTheNumberPageCommitsTheCompositionAndReturns() {
        settings.language = InputLanguage.CHINESE
        start()
        press("n", "i", "numbers", "space")
        assertEquals("你", proxy.text)
        assertEquals(KeyboardPage.LETTERS, session.engine.page)
    }

    @Test
    fun ellipsisAndDashInChineseButNotEnglish() {
        start("a")
        press("numbers", "symbols", "^", "_")
        assertEquals("a^_", proxy.text)
        settings.language = InputLanguage.CHINESE
        start("好")
        press("numbers", "symbols", "^", "_")
        assertEquals("好……——", proxy.text)
        for ((key, symbol) in listOf("^" to "……", "_" to "——")) {
            start()
            press("letters", "n", "i", "numbers", "symbols", key)
            assertEquals("你$symbol", proxy.text)
        }
    }

    // 网址/邮箱输入框（R8）

    @Test
    fun addressFieldsOfferShortcutsAndNoSentenceHelp() {
        for ((type, first) in listOf(KeyboardType.EMAIL_ADDRESS to "@", KeyboardType.URL to "/")) {
            proxy.traits = FieldTraits(keyboardType = type)
            start()
            assertEquals(listOf(first, ".", ".com"), container.words)
            assertEquals(ShiftState.OFF, session.engine.shift)
            start("a")
            press("space", "space", gap = 0.1)
            assertEquals("a  ", proxy.text)
            start("a")
            press("numbers")
            assertEquals(listOf(first, ".", ".com"), container.words)
            select(2)
            assertEquals("a.com", proxy.text)
            assertEquals(KeyboardPage.NUMBERS, session.engine.page)
            press("letters")
        }
    }

    @Test
    fun addressCompletionAddsNoSpace() {
        for (type in listOf(KeyboardType.EMAIL_ADDRESS, KeyboardType.URL)) {
            proxy.traits = FieldTraits(keyboardType = type)
            start("poc")
            select()
            scheduler.advance(2.0)
            assertEquals("pocket", proxy.text)
        }
    }
}
