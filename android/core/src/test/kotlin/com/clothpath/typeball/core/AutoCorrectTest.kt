package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.assertNull
import org.junit.Test

/** R30 correction on space and R31 English words in pinyin, as the session applies them. */
class AutoCorrectTest {
    private val scheduler = FakeScheduler()
    private val settings = FakeSettings()
    private val container = FakeContainer()
    private val proxy = FakeProxy()
    private val rime = FakeRime()
    private var session = TypingSession(
        TypingSession.Host.KEYBOARD_EXTENSION, settings, FakeSounds(), scheduler,
        CandidateEngine(englishStore, mixed = resources.resolve("mixed-words.txt").readText()), PinyinEngine(rime),
    )

    private fun start(text: String = "", traits: FieldTraits = FieldTraits()) {
        proxy.text = text
        proxy.traits = traits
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

    private fun space() = press(FunctionKeyID.space)
    private fun delete() = press(FunctionKeyID.delete)

    @Test
    fun spaceCorrectsAndDeleteBringsTheTypedWordBackOnce() {
        start("I saw teh")
        assertEquals("the", container.words[container.strong!!])
        space()
        assertEquals("I saw the ", proxy.text)
        assertEquals("teh", container.undoTitle)
        delete()
        assertEquals("I saw teh", proxy.text)
        assertNull(container.undoTitle)
        assertNull(container.strong)
        space()
        assertEquals("I saw teh ", proxy.text)
    }

    @Test
    fun correctionNextToChineseCharacters() {
        start("你好teh")
        space()
        assertEquals("你好the ", proxy.text)
        delete()
        assertEquals("你好teh", proxy.text)

        settings.keptWords = emptyList()
        proxy.after = "你好"
        start("teh")
        proxy.after = "你好"
        space()
        assertEquals("the ", proxy.text)
        assertEquals("你好", proxy.after)
    }

    @Test
    fun theUndoButtonAndAnExpiredOne() {
        start("teh")
        space()
        container.undo()
        assertEquals("teh", proxy.text)

        start("I saw wrold")
        space()
        scheduler.advance(10.0)
        assertNull(container.undoTitle)
        delete()
        assertEquals("I saw wrold", proxy.text)
        delete()
        assertEquals("I saw wrol", proxy.text)
    }

    @Test
    fun anUndoneWordIsKeptEverywhereInAnyCase() {
        start("I saw teh")
        space()
        delete()
        assertEquals(listOf("teh"), settings.keptWords)

        start("Then Teh")
        assertNull(container.strong)
        space()
        assertEquals("Then Teh ", proxy.text)

        // 清除已学词之后照常纠正。
        session.clearLearnedWords()
        start("we met teh")
        space()
        assertEquals("we met the ", proxy.text)
    }

    @Test
    fun theUndoButtonKeepsTheWordOnlyWhereLearningIsAllowed() {
        // 每次换一段文字：同一处撤销过的本来就不再纠。
        for ((text, learns, traits) in listOf(
            Triple("teh", false, FieldTraits()),
            Triple("I saw teh", true, FieldTraits(noPersonalizedLearning = true)),
        )) {
            settings.learnsWords = learns
            start(text, traits)
            space()
            container.undo()
            assertEquals(text, proxy.text)
            assertEquals(emptyList<String>(), settings.keptWords)
        }
        settings.learnsWords = true
        start("we met teh")
        space()
        container.undo()
        assertEquals(listOf("teh"), settings.keptWords)
    }

    @Test
    fun atMost500KeptWordsTheOldestGoFirst() {
        for (i in 0..500) settings.keepWord("w$i")
        settings.keepWord("W1")
        assertEquals(500, settings.keptWords.size)
        assertEquals("w2", settings.keptWords.first())
        assertEquals("w1", settings.keptWords.last())
    }

    @Test
    fun theGlobeHintShowsThreeTimesAndGoesOnAKeyPress() {
        start()
        val language = { press(FunctionKeyID.language) }
        language()
        assertFalse(container.switchHint) // 试打页不能长按。
        container.canHoldToSwitch = true
        settings.language = InputLanguage.CHINESE
        start()
        language() // 英文空框有开头词，不提示。
        assertFalse(container.switchHint)
        language()
        assertTrue(container.switchHint)
        press("n")
        assertFalse(container.switchHint)
        delete()
        repeat(6) { language() }
        assertEquals(3, settings.switchHintCount)
        assertFalse(container.switchHint)

        settings.switchHintCount = 0
        language()
        language()
        session.didHoldSwitchKey()
        assertEquals(3, settings.switchHintCount)
        assertFalse(container.switchHint)
    }

    @Test
    fun theGlobeHintGoesAfterAWhile() {
        container.canHoldToSwitch = true
        start()
        press(FunctionKeyID.language)
        assertTrue(container.switchHint)
        scheduler.advance(2.6)
        assertFalse(container.switchHint)
    }

    @Test
    fun doubleSpaceStillGivesAFullStop() {
        start("teh")
        space()
        scheduler.advance(0.2)
        container.onKey!!(FunctionKeyID.space)
        assertEquals("the. ", proxy.text)
    }

    @Test
    fun fieldsAndSettingsThatAreLeftAlone() {
        for (traits in listOf(
            FieldTraits(isPassword = true),
            FieldTraits(noSuggestions = true),
            FieldTraits(keyboardType = KeyboardType.EMAIL_ADDRESS),
            FieldTraits(keyboardType = KeyboardType.URL),
            FieldTraits(keyboardType = KeyboardType.NUMBER_PAD),
        )) {
            start("teh", traits)
            space()
            assertEquals("$traits", "teh ", proxy.text)
        }
        settings.autoCorrect = false
        start("teh")
        assertNull(container.strong)
        space()
        assertEquals("teh ", proxy.text)
        settings.autoCorrect = true
        start("teh")
        proxy.after = "ory"
        space()
        assertEquals("teh ", proxy.text)
    }

    private fun chinese() {
        settings.language = InputLanguage.CHINESE
        start()
    }

    private fun type(letters: String) = press(*letters.map { it.toString() }.toTypedArray())

    @Test
    fun anEnglishWordIsEnteredAsShownWithoutASpace() {
        chinese()
        type("ok")
        assertEquals(listOf("OK"), container.pinyin)
        space()
        assertEquals("OK", proxy.text)
        type("hello")
        space()
        assertEquals("OKhello", proxy.text)
        space()
        assertEquals("OKhello ", proxy.text)
    }

    @Test
    fun chineseCandidatesKeepTheirPlacesInTheRimeList() {
        chinese()
        type("app")
        assertEquals(listOf("啊", "App", "阿"), container.pinyin)
        container.onPinyinCandidate!!(2)
        assertEquals("阿", proxy.text)
        type("app")
        space()
        assertEquals("阿啊", proxy.text)
        type("app")
        press(FunctionKeyID.`return`)
        assertEquals("阿啊app", proxy.text)
    }
}
