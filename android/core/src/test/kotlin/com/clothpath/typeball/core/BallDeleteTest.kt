package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Test

/** R33: the ball moves on delete only when something was deleted. */
class BallDeleteTest {
    private val scheduler = FakeScheduler()
    private val settings = FakeSettings()
    private val container = FakeContainer()
    private val proxy = FakeProxy()
    private var ticks = 0
    private val session = TypingSession(
        TypingSession.Host.KEYBOARD_EXTENSION, settings, FakeSounds(), scheduler,
        CandidateEngine(listOf("the"), emptyMap()), PinyinEngine(FakeRime()),
    )
    private val ball get() = container.keyboardView.backspaces

    private fun start(text: String = "") {
        proxy.text = text
        session.hapticFeedback = { ticks++ }
        session.attach(container, proxy)
        ball.clear()
        ticks = 0
    }

    private fun hold(steps: Int) = repeat(steps) {
        scheduler.advance(0.085)
        session.handleDeleteRepeat()
    }

    private fun tap() = container.onKey!!(FunctionKeyID.delete)

    @Test
    fun anEmptyFieldGivesNoMovementAndNoTick() {
        start()
        tap()
        hold(3)
        assertEquals(emptyList<String?>(), ball)
        assertEquals(0, ticks)
    }

    @Test
    fun anUnknownContextKeepsTheFeedback() {
        start()
        proxy.hidden = true
        hold(3)
        assertEquals(3, ball.size)
        assertEquals(3, ticks)
    }

    @Test
    fun theLastCharacterIsNormalAndWhatFollowsIsSilent() {
        start("a")
        hold(4)
        assertEquals(listOf<String?>(""), ball)
        proxy.text = "bc" // R33.4: the hold goes on and feedback comes back.
        hold(1)
        assertEquals(listOf<String?>("", "b"), ball)
    }

    @Test
    fun theCompositionAimsAtWhatIsLeftThenAtTheText() {
        settings.language = InputLanguage.CHINESE
        start("好")
        container.onKey!!("w")
        container.onKey!!("o")
        tap()
        hold(3)
        assertEquals(listOf<String?>("w", "好"), ball)
    }
}
