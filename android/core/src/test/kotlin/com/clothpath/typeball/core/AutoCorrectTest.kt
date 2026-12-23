package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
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
