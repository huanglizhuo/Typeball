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

    private fun candidate(word: String) = container.onPinyinCandidate!!(container.pinyin.indexOf(word))

    @Test
    fun digitMarkFollowsTheNextKey() {
        for ((script, expected) in listOf(
            "numbers 3 . 1 4" to "3.14",
            "numbers 1 0 ： 3 0" to "10:30",
            "numbers 3 0 letters ， h a o space" to "30，好",
            "numbers 3 0 letters ， return" to "30，\n",
            "numbers 3 0 letters ， 。" to "30，。",
            "numbers 3 0 letters ， space letters a" to "30, ",
            "numbers 1 letters 。 letters n i space" to "1.你",
            "numbers 3 0 letters ， numbers letters a" to "30，",
            "numbers 3 0 letters ， delete letters a" to "30",
            "numbers 3 0 letters ， language a language" to "30,a",
            "numbers 3 0 letters ， letters q hold:5" to "30,5",
            "numbers 3 0 letters ， letters b hold:、" to "30，、",
        )) {
            start(ready = true)
            press(script)
            assertEquals(script, expected, proxy.text)
            start()
            press(script)
            arrive()
            assertEquals("loading: $script", expected, proxy.text)
        }
    }

    @Test
    fun digitMarkIsLeftAloneAfterTheUserMovedOrTheHostEdited() {
        start(ready = true)
        press("numbers 3 0 letters ，")
        proxy.text = "改过30,"
        session.textDidChange()
        proxy.text = "30,"
        press("a")
        assertEquals("30,", proxy.text)

        // 宿主没回调时，前文对不上也不动。
        start(ready = true)
        press("numbers 3 0 letters ，")
        proxy.text = "别处"
        press("a")
        assertEquals("别处", proxy.text)

        start(ready = true)
        press("numbers 3 0 letters ，")
        proxy.documentID = java.util.UUID.randomUUID()
        press("a")
        assertEquals("30,", proxy.text)

        start(ready = true)
        press("numbers 3 0 letters ，")
        session.paste("12")
        assertEquals("30,12", proxy.text)
        start(ready = true)
        press("numbers 3 0 letters ，")
        session.paste("元")
        assertEquals("30，元", proxy.text)
    }

    @Test
    fun restoreBringsBackThePinyinAfterSpaceTapAndPunctuation() {
        for (finishing in listOf("space", "，", "numbers 3", "tap")) {
            val rime = FakeRime()
            start()
            arrive(rime)
            press("n i h a o")
            val shown = container.pinyin
            val preedit = container.preedit
            if (finishing == "tap") candidate("你好") else press(finishing)
            assertTrue(finishing, proxy.text.isNotEmpty())
            assertEquals(finishing, "nihao", container.undoTitle)
            assertEquals(0, rime.reverts)
            container.undo()
            assertEquals(finishing, "", proxy.text)
            assertEquals(finishing, preedit, container.preedit)
            assertEquals(finishing, shown, container.pinyin)
            assertNull(container.undoTitle)
            assertEquals(finishing, 1, rime.reverts)
            press("letters space")
            assertEquals(finishing, "你好", proxy.text)
        }
    }

    /** 只覆盖一部分拼音的候选不上屏；最后上屏后恢复的是整串拼音，之前的逐词选择不保留。 */
    @Test
    fun restoreAfterAPartialSelectionBringsBackAllLetters() {
        start(ready = true)
        press("n i h a o")
        val all = container.pinyin
        candidate("你")
        assertEquals("", proxy.text)
        assertNull(container.undoTitle)
        press("space")
        assertEquals("nihao", container.undoTitle)
        container.undo()
        assertEquals("", proxy.text)
        assertEquals("nihao", container.preedit)
        assertEquals(all, container.pinyin)
    }

    @Test
    fun nothingToRestoreAfterRawCommitsOrPlainPunctuation() {
        for (script in listOf("n i return", "n i language", "，", "numbers 3 .")) {
            start(ready = true)
            press(script)
            assertNull(script, container.undoTitle)
        }
    }

    @Test
    fun restoreGoesAwayAndNeverTouchesOtherText() {
        val rime = FakeRime()
        start()
        arrive(rime)
        press("n i space delete")
        assertNull(container.undoTitle)
        assertEquals("", proxy.text)
        assertEquals(0, rime.reverts)

        start(ready = true)
        press("n i space w")
        assertNull(container.undoTitle)

        start(ready = true)
        press("n i space")
        proxy.text = "别处"
        container.undo()
        assertEquals("别处", proxy.text)
        assertNull(container.undoTitle)

        start(ready = true)
        press("n i space")
        proxy.documentID = java.util.UUID.randomUUID()
        session.textDidChange()
        assertNull(container.undoTitle)

        start(ready = true)
        proxy.traits = FieldTraits(isPassword = true)
        session.textDidChange()
        press("n i space")
        assertNull(container.undoTitle)
    }

    @Test
    fun nothingIsRevertedWhereNothingWasLearned() {
        val rime = FakeRime()
        start()
        proxy.traits = FieldTraits(noPersonalizedLearning = true)
        arrive(rime)
        press("n i space")
        container.undo()
        assertEquals("", proxy.text)
        assertEquals("ni", container.preedit)
        assertEquals(0, rime.reverts)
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
