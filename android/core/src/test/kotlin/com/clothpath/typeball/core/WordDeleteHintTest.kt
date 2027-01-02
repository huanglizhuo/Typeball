package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WordDeleteHintTest {
    private val scheduler = FakeScheduler()
    private val settings = FakeSettings()
    private val sounds = FakeSounds()
    private val container = FakeContainer()
    private val proxy = FakeProxy()
    private val session = TypingSession(
        TypingSession.Host.KEYBOARD_EXTENSION, settings, sounds, scheduler,
        candidates = null, pinyin = PinyinEngine(FakeRime()),
    )

    private fun start(text: String) {
        proxy.text = text
        session.attach(container, proxy)
    }

    private fun delete(times: Int = 1, gap: Double = 0.4) {
        repeat(times) {
            scheduler.advance(gap)
            container.onKey!!(FunctionKeyID.delete)
        }
    }

    @Test
    fun fiveConsecutiveDeletesWithinFourSecondsShowHintOnce() {
        start("abcdefg")
        delete(4, gap = 0.5)
        assertFalse(container.wordDeleteHint)
        assertFalse(settings.wordDeleteHintSeen)

        delete(1, gap = 0.5)
        assertTrue(container.wordDeleteHint)
        assertTrue(settings.wordDeleteHintSeen)

        scheduler.advance(2.9)
        assertTrue(container.wordDeleteHint)
        scheduler.advance(0.2)
        assertFalse(container.wordDeleteHint)

        // Never shows again even after another 5 deletes.
        delete(2, gap = 0.2)
        assertFalse(container.wordDeleteHint)
        assertEquals(1, container.wordDeleteHintAttempts)
    }

    @Test
    fun doesNotTriggerWhenSpreadOverFourSecondsOrInterrupted() {
        start("abcdefghij")
        delete(4, gap = 1.0)
        assertFalse(container.wordDeleteHint)
        // Fifth tap is 4.2s after the first tap, so window has expired.
        delete(1, gap = 1.2)
        assertFalse(container.wordDeleteHint)
        assertFalse(settings.wordDeleteHintSeen)

        // Typing a letter resets the consecutive streak.
        container.onKey!!("x")
        delete(4, gap = 0.3)
        assertFalse(container.wordDeleteHint)
    }

    @Test
    fun doesNotTriggerInPasswordFieldOrAfterSlideDelete() {
        proxy.traits = FieldTraits(isPassword = true)
        start("123456")
        delete(5, gap = 0.3)
        assertFalse(container.wordDeleteHint)
        assertFalse(settings.wordDeleteHintSeen)

        // Reset to normal field and simulate user discovering word slide.
        proxy.traits = FieldTraits()
        start("hello world")
        container.keyboardView.onDeleteSlide!!(1)
        container.keyboardView.onDeleteSlideEnd!!(false)
        assertTrue(settings.wordDeleteHintSeen)
        delete(5, gap = 0.3)
        assertFalse(container.wordDeleteHint)
    }

    @Test
    fun staysUnseenWhenCandidateBarIsBusy() {
        // Empty line shows fixed candidates ("I’m", "I", "The"), so bar is busy on 5th delete.
        start("abcde")
        delete(5, gap = 0.3)
        assertEquals(1, container.wordDeleteHintAttempts)
        assertFalse(container.wordDeleteHint)
        assertFalse(settings.wordDeleteHintSeen)
    }
}
