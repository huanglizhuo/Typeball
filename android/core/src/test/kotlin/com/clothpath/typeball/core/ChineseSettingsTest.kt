package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ChineseSettingsTest {
    private val scheduler = FakeScheduler()
    private val settings = FakeSettings().apply { language = InputLanguage.CHINESE }
    private val rime = FakeRime()
    private val container = FakeContainer()
    private val proxy = FakeProxy()
    private val session = TypingSession(
        TypingSession.Host.KEYBOARD_EXTENSION, settings, FakeSounds(), scheduler, null, PinyinEngine(rime),
    )

    private fun start() {
        session.attach(container, proxy)
        scheduler.runBackground()
    }

    private fun type(text: String) = text.forEach {
        scheduler.advance(1.0)
        container.onKey!!(it.toString())
    }

    @Test
    fun fuzzyLettersKeepAFixedOrderAndIgnoreUnknownOnes() {
        assertEquals("znl", FuzzyPinyin.letters(setOf(FuzzyPinyin.NL, FuzzyPinyin.NASAL, FuzzyPinyin.ZCS)))
        assertEquals(setOf(FuzzyPinyin.ZCS, FuzzyPinyin.NL), FuzzyPinyin.parse("lxz"))
        assertEquals(emptySet<FuzzyPinyin>(), FuzzyPinyin.parse(null))
        assertEquals("", FuzzyPinyin.letters(FuzzyPinyin.parse("?")))
    }

    @Test
    fun aFieldThatForbidsLearningWinsOverTheSetting() {
        for (user in listOf(true, false)) for (field in listOf(true, false)) {
            settings.learnsWords = user
            proxy.traits = FieldTraits(noPersonalizedLearning = !field)
            start()
            session.synchronizeField(force = true)
            assertEquals("user=$user field=$field", user && field, rime.learns)
        }
    }

    @Test
    fun settingsApplyAtOnceAndWhenTheEngineArrives() {
        start()
        type("ni")
        container.actions.onFuzzyPinyin!!(setOf(FuzzyPinyin.ZCS))
        assertEquals("clothtype_pinyin_z", rime.schema)
        assertEquals("", container.preedit)
        container.actions.onLearnsWords!!(false)
        assertEquals("clothtype_pinyin_z_private", rime.schema)
        assertFalse(settings.learnsWords)
        assertEquals("", proxy.text)

        val late = FakeRime()
        session.pinyin = PinyinEngine(late)
        assertEquals("clothtype_pinyin_z_private", late.schema)

        // Scheme switch commits unfinished composition as typed and selects Shuangpin schema.
        type("ni")
        container.actions.onPinyinScheme!!(PinyinScheme.XIAOHE)
        assertEquals("ni", proxy.text)
        assertEquals("clothtype_sp_xiaohe_z_private", late.schema)
        assertEquals(PinyinScheme.XIAOHE, settings.pinyinScheme)

        // Toggling emoji updates runtime option without switching schema.
        late.schemaHistory.clear()
        type("ni")
        container.actions.onEmojiSuggestions!!(false)
        assertFalse(settings.emojiSuggestions)
        assertEquals(false, late.options["emoji"])
        assertEquals("ni", container.preedit)
        assertEquals(emptyList<String>(), late.schemaHistory)

        // Password / no-learning field keeps Shuangpin on _private.
        proxy.traits = FieldTraits(noPersonalizedLearning = true)
        session.synchronizeField(force = true)
        assertEquals("clothtype_sp_xiaohe_z_private", late.schema)
        assertEquals(false, late.options["emoji"])
    }

    @Test
    fun clearingGoesThroughTheEngineAndFailsWithoutOne() {
        start()
        type("ni")
        val results = ArrayList<Boolean>()
        container.actions.onClearLearnedWords!! { results.add(it) }
        assertEquals(1, rime.deletions)
        session.pinyin = null
        container.actions.onClearLearnedWords!! { results.add(it) }
        assertEquals(listOf(true, false), results)
    }

    @Test
    fun clearingTakesTwoTaps() {
        val titles = ArrayList<ClearConfirmation.Prompt>()
        var clears = 0
        var succeeds = true
        val button = ClearConfirmation(scheduler, { done -> clears++; done(succeeds) }, { titles.add(it) })
        button.tap()
        scheduler.advance(3.1)
        assertEquals(listOf(ClearConfirmation.Prompt.CONFIRM, ClearConfirmation.Prompt.TITLE), titles)
        button.tap()
        button.tap()
        assertEquals(ClearConfirmation.Prompt.CLEARED, titles.last())
        assertEquals(1, clears)
        scheduler.advance(2.1)
        assertEquals(ClearConfirmation.Prompt.TITLE, titles.last())

        succeeds = false
        button.tap()
        button.tap()
        assertEquals(ClearConfirmation.Prompt.FAILED, titles.last())

        // Leaving the page disarms: the next tap only arms again.
        button.tap()
        button.cancel()
        button.tap()
        assertEquals(ClearConfirmation.Prompt.CONFIRM, titles.last())
        assertEquals(2, clears)
    }

    @Test
    fun loadingFailsRetriesAndSucceeds() {
        val attempts = ArrayList<(Boolean) -> Unit>()
        val loader = EngineLoader { attempts.add(it) }
        val first = ArrayList<DictionaryStatus>()
        val second = ArrayList<DictionaryStatus>()
        val a: () -> Unit = { first.add(loader.status) }
        loader.load(a)
        loader.load(a)
        assertEquals(1, attempts.size)
        assertEquals(DictionaryStatus.PREPARING, loader.status)
        attempts[0](false)
        assertEquals(listOf(DictionaryStatus.FAILED), first)

        // A retry from elsewhere reaches the one still waiting.
        loader.load { second.add(loader.status) }
        assertEquals(2, attempts.size)
        assertEquals(DictionaryStatus.PREPARING, loader.status)
        attempts[1](true)
        assertEquals(listOf(DictionaryStatus.FAILED, DictionaryStatus.READY), first)
        assertEquals(listOf(DictionaryStatus.READY), second)
        loader.load(a)
        assertEquals(2, attempts.size)
    }

    @Test
    fun theStatusShowsInChineseUntilTheEngineArrives() {
        session.pinyin = null
        // Without the engine the field types as English, capitals and all.
        proxy.traits = FieldTraits(autocapitalizationType = AutocapitalizationType.NONE)
        start()
        assertEquals(DictionaryStatus.PREPARING, container.status)
        session.dictionary = DictionaryStatus.FAILED
        assertEquals(DictionaryStatus.FAILED, container.status)
        type("n")
        assertEquals("n", proxy.text)
        var retries = 0
        session.onRetryDictionary = { retries++ }
        container.onRetryDictionary!!()
        assertEquals(1, retries)

        session.pinyin = PinyinEngine(rime)
        session.dictionary = DictionaryStatus.READY
        session.reloadSettings()
        assertNull(container.status)
        type("ni")
        assertEquals("ni", container.preedit)
        assertEquals("n", proxy.text)

        session.pinyin = null
        session.dictionary = DictionaryStatus.PREPARING
        container.actions.onLanguage!!(InputLanguage.ENGLISH)
        assertNull(container.status)
    }

    @Test
    fun theGridFollowsTheComposition() {
        start()
        container.onToggleCandidateGrid!!()
        assertFalse(container.gridOpen)

        type("nihao")
        container.onToggleCandidateGrid!!()
        assertTrue(container.gridOpen)
        container.onPinyinCandidate!!(1) // 你, leaving "hao".
        assertEquals("你hao", container.preedit)
        assertTrue(container.gridOpen)
        container.onPinyinCandidate!!(0)
        assertFalse(container.gridOpen)

        fun open() {
            type("ni")
            container.onToggleCandidateGrid!!()
            assertTrue(container.gridOpen)
        }
        open()
        container.onToggleCandidateGrid!!()
        assertFalse(container.gridOpen)
        type("v") // "niv": nothing the table knows.
        assertFalse(container.gridOpen)

        session.keyboardWillDisappear()
        open()
        repeat(2) { session.handleDeleteRepeat() }
        assertFalse(container.gridOpen)
        open()
        container.onSettingsTap!!()
        assertFalse(container.gridOpen)
        container.onSettingsTap!!()
        session.keyboardWillDisappear()
        open()
        container.actions.onLanguage!!(InputLanguage.ENGLISH)
        assertFalse(container.gridOpen)
        container.actions.onLanguage!!(InputLanguage.CHINESE)
        open()
        session.keyboardWillDisappear()
        assertFalse(container.gridOpen)
        open()
        proxy.text = "somewhere else"
        session.textDidChange()
        assertFalse(container.gridOpen)
    }

    @Test
    fun moreCandidatesAppendAndCanBeSelected() {
        start()
        type("yi")
        assertEquals(50, container.pinyin.size)
        assertTrue(container.hasMore)
        container.onMorePinyin!!()
        container.onMorePinyin!!()
        assertEquals(120, container.pinyin.size)
        assertFalse(container.hasMore)
        container.onPinyinCandidate!!(119)
        assertEquals("一119", proxy.text)
    }

    @Test
    fun msAndSogouRouteSemicolonToPinyinWhileComposing() {
        for (scheme in listOf(PinyinScheme.MS, PinyinScheme.SOGOU)) {
            val localSettings = FakeSettings().apply {
                language = InputLanguage.CHINESE
                pinyinScheme = scheme
            }
            val localRime = FakeRime()
            val localEngine = PinyinEngine(localRime, scheme = scheme)
            val localContainer = FakeContainer()
            val localProxy = FakeProxy()
            val localSession = TypingSession(
                TypingSession.Host.KEYBOARD_EXTENSION, localSettings, FakeSounds(), scheduler, null, localEngine,
            )
            localSession.attach(localContainer, localProxy)

            // Not composing: ';' is not routed as a syllable start; goes through direct input.
            localContainer.onKey!!(";")
            assertEquals(";", localProxy.text)
            assertEquals("", localEngine.rawInput)

            // Composing: ';' routes to pinyin.type(';') instead of committing.
            "bzj;".forEach { localContainer.onKey!!(it.toString()) }
            assertEquals(";", localProxy.text)
            assertEquals("bzj;", localEngine.rawInput)
            assertEquals("bzj;", localContainer.preedit)

            // Deleting backward cleanly removes ';'.
            localContainer.onKey!!(FunctionKeyID.delete)
            assertEquals("bzj", localEngine.rawInput)
            assertEquals(";", localProxy.text)

            // Corrections stay disabled for shuangpin even with ';'.
            localContainer.onKey!!(";")
            assertNull(localEngine.corrections(List(4) { 'a' }))
        }

        // Full pinyin, Xiaohe, and ZRM do not treat ';' as a pinyin letter: composing commits + ';'.
        for (scheme in listOf(PinyinScheme.FULL, PinyinScheme.XIAOHE, PinyinScheme.ZRM)) {
            val localSettings = FakeSettings().apply {
                language = InputLanguage.CHINESE
                pinyinScheme = scheme
            }
            val localRime = FakeRime()
            val localEngine = PinyinEngine(localRime, scheme = scheme)
            val localContainer = FakeContainer()
            val localProxy = FakeProxy()
            val localSession = TypingSession(
                TypingSession.Host.KEYBOARD_EXTENSION, localSettings, FakeSounds(), scheduler, null, localEngine,
            )
            localSession.attach(localContainer, localProxy)

            "ni;".forEach { localContainer.onKey!!(it.toString()) }
            assertEquals("你;", localProxy.text)
            assertEquals("", localEngine.rawInput)
        }

        // Nine-key mode ignores ';' even if MS/Sogou is saved in settings.
        val nineSettings = FakeSettings().apply {
            language = InputLanguage.CHINESE
            pinyinScheme = PinyinScheme.MS
            nineKey = true
        }
        val nineRime = FakeRime()
        val nineEngine = PinyinEngine(nineRime, scheme = PinyinScheme.MS, nineKey = true)
        val nineContainer = FakeContainer()
        val nineProxy = FakeProxy()
        val nineSession = TypingSession(
            TypingSession.Host.KEYBOARD_EXTENSION, nineSettings, FakeSounds(), scheduler, null, nineEngine,
        )
        nineSession.attach(nineContainer, nineProxy)
        nineContainer.onKey!!(NineKey.id('6'))
        nineContainer.onKey!!(";")
        assertFalse(nineEngine.rawInput.contains(';'))
        assertTrue(nineProxy.text.endsWith(";"))
    }
}
