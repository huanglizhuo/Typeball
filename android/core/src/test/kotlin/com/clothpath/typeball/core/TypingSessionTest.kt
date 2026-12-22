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
}
