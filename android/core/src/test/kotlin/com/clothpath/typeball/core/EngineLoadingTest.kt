package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** R42：引擎还在加载时键盘照常可用，扣住的键加载完按原顺序补打。 */
class EngineLoadingTest {
    private val scheduler = FakeScheduler()
    private val settings = FakeSettings().apply { language = InputLanguage.CHINESE }
    private var container = FakeContainer()
    private var proxy = FakeProxy()
    private lateinit var session: TypingSession

    private fun start(ready: Boolean = false) {
        container = FakeContainer()
        proxy = FakeProxy()
        session = TypingSession(
            TypingSession.Host.KEYBOARD_EXTENSION, settings, FakeSounds(), scheduler,
            CandidateEngine(listOf("nihao"), emptyMap()), if (ready) PinyinEngine(FakeRime()) else null,
        )
        session.attach(container, proxy)
        scheduler.runBackground()
    }

    private fun arrive(rime: FakeRime = FakeRime()) {
        session.pinyin = PinyinEngine(rime)
        session.dictionary = DictionaryStatus.READY
    }

    private fun press(keys: String) = keys.split(" ").forEach { key ->
        scheduler.advance(1.0)
        when {
            key == "repeat" -> session.handleDeleteRepeat()
            key.startsWith("hold:") -> container.keyboardView.onHoldReplace!!(key.drop(5))
            else -> container.onKey!!(key)
        }
        scheduler.runBackground()
    }

    private fun result() = Triple(proxy.text, container.preedit, container.pinyin)

    @Test
    fun heldKeysEndUpAsIfTheEngineHadBeenReady() {
        for (script in listOf(
            "n i h a o space h a o",
            "n i numbers , letters h a o numbers . letters y i delete space",
            "n i numbers ' letters a p p return",
            "n i h a o delete delete delete space delete",
            "h a o hold:, z hold:.",
            "n i space h a o space delete repeat repeat",
            "numbers . letters n i space space numbers 1 2 space",
            "n i shift h a o space",
        )) {
            start(ready = true)
            press(script)
            val expected = result()
            start()
            press(script)
            arrive()
            assertEquals(script, expected, result())
        }
    }

    @Test
    fun heldLettersAreShownWhileLoading() {
        start()
        press("n i h a o")
        assertEquals("nihao", container.preedit)
        assertTrue(container.pinyin.isEmpty())
        assertTrue(container.words.isEmpty())
        assertEquals("", proxy.text)
        assertEquals(InputLanguage.CHINESE, container.shownLanguage)
        press("delete")
        assertEquals("niha", container.preedit)
    }

    @Test
    fun failureTypesEveryHeldKeyAndARetryHoldsAgain() {
        start()
        press("n i h a o space space n i")
        session.dictionary = DictionaryStatus.FAILED
        assertEquals("nihao  ni", proxy.text)
        assertEquals("", container.preedit)
        assertEquals(DictionaryStatus.FAILED, container.status)
        session.dictionary = DictionaryStatus.PREPARING
        press("space h a o")
        arrive()
        assertEquals("hao", container.preedit)
    }

    @Test
    fun theLanguageKeyCommitsHeldLettersAsTyped() {
        start()
        press("n i language")
        assertEquals("ni", proxy.text)
        assertEquals("", container.preedit)
        arrive()
        assertEquals("ni", proxy.text)
    }

    @Test
    fun aMovedCursorOrAnotherFieldDropsHeldKeys() {
        start()
        press("n i")
        proxy.text = "elsewhere"
        session.textDidChange()
        assertEquals("", container.preedit)
        arrive()
        assertEquals("elsewhere", proxy.text)

        // 宿主没来得及回调，加载完时再比一次。
        start()
        press("n i")
        proxy.documentID = java.util.UUID.randomUUID()
        arrive()
        assertEquals("", proxy.text)
        assertEquals("", container.preedit)
    }

    @Test
    fun hiddenWhileLoadingKeepsHeldLettersLikeAComposition() {
        for (ready in listOf(false, true)) {
            start()
            press("n i")
            session.keyboardWillDisappear()
            assertEquals("", container.preedit)
            if (ready) arrive()
            assertEquals("", proxy.text)
            session.keyboardDidAppear()
            assertEquals("ni", container.preedit)
            if (!ready) arrive()
            assertEquals("你", container.pinyin.first())
            press("space")
            assertEquals("你", proxy.text)
        }
    }

    @Test
    fun aCompositionWaitsForAnEngineThatIsStillLoading() {
        start(ready = true)
        press("n i")
        session.keyboardWillDisappear()
        session.pinyin = null
        session.dictionary = DictionaryStatus.PREPARING
        session.keyboardDidAppear()
        arrive()
        assertEquals("ni", container.preedit)
    }

    @Test
    fun heldLettersAreNotKeptForAPasswordOrNoLearningField() {
        start()
        proxy.traits = FieldTraits(noPersonalizedLearning = true)
        press("n i")
        session.keyboardWillDisappear()
        session.keyboardDidAppear()
        arrive()
        assertEquals("", container.preedit)
        assertEquals("", proxy.text)
    }

    @Test
    fun theFirstSchemaNeverLearnsWhenLearningIsOff() {
        settings.learnsWords = false
        val rime = FakeRime()
        start()
        press("n i")
        arrive(rime)
        assertFalse(rime.learns)
        assertEquals("ni", container.preedit)
    }

    @Test
    fun clearingWaitsForTheLoadAndNeverSucceedsWithoutAnEngine() {
        start()
        var waiting: (() -> Unit)? = null
        session.loadDictionary = { waiting = it }
        var result: Boolean? = null
        container.actions.onClearLearnedWords!! { result = it }
        assertNull(result)
        session.dictionary = DictionaryStatus.FAILED
        waiting!!()
        assertEquals(false, result)

        val rime = FakeRime()
        container.actions.onClearLearnedWords!! { result = it }
        arrive(rime)
        waiting!!()
        assertEquals(true, result)
        assertEquals(1, rime.deletions)
    }
}
