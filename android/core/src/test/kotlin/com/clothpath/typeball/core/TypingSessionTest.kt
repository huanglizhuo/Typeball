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
    fun extensionCommitsFullSuffixAtOnceAndAnimatesVisuallyOnly() {
        start("my poc")
        assertEquals(listOf("pocket", "pockets"), container.words)
        select()
        assertEquals("my pocket ", proxy.text)
        assertEquals(listOf("ket "), proxy.insertedPayloads)
        assertEquals(listOf("k"), container.keyboardView.animated)
        assertEquals("poc", container.undoTitle)
        scheduler.advance(0.115)
        assertEquals("my pocket ", proxy.text)
        assertEquals(listOf("k", "e"), container.keyboardView.animated)
        scheduler.advance(1.0)
        scheduler.runBackground()
        assertEquals("my pocket ", proxy.text)
        assertEquals(listOf("k", "e", "t", " "), container.keyboardView.animated)
        assertEquals("动画不再向宿主插入任何字符", listOf("ket "), proxy.insertedPayloads)
    }

    @Test
    fun aKeyAfterCandidateLeavesCommittedWordAndCaretMoveKeepsIt() {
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
    fun touchingCursorOrHittingEndDoesNotDiscardUndo() {
        settings.animatesCompletions = false
        start("my poc")
        select()
        val keyboard = container.keyboardView
        keyboard.onCursorMode!!(true)
        keyboard.onCursorMode!!(false)
        assertEquals("poc", container.undoTitle)
        keyboard.onCursorMode!!(true)
        keyboard.onCursorStep!!(1)
        assertEquals("poc", container.undoTitle)
        keyboard.onCursorStep!!(-1)
        assertNull(container.undoTitle)
        keyboard.onCursorMode!!(false)
    }

    @Test
    fun undoRestoresTheTypedWordForSixSeconds() {
        settings.animatesCompletions = false
        start("my poc")
        select()
        assertEquals("my pocket ", proxy.text)
        scheduler.advance(5.9)
        assertEquals("poc", container.undoTitle)
        container.undo()
        assertEquals("my poc", proxy.text)
        assertNull(container.undoTitle)

        start("my ")
        select()
        assertEquals("", container.undoTitle)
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
        press("。")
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
        container.keyboardView.onKeyContact!!(FunctionKeyID.delete)
        repeat(2) { scheduler.advance(0.085); session.handleDeleteRepeat() }
        assertEquals("", container.preedit)
        repeat(3) { scheduler.advance(0.085); session.handleDeleteRepeat() }
        scheduler.advance(0.4)
        session.handleDeleteRepeat()
        // 删完拼音后本次长按彻底停住，不接着删正文（R10.4）。
        assertEquals("ab", proxy.text)

        // 松手后再次按下退格，恢复逐字/按词删除。
        container.keyboardView.onKeyContact!!(FunctionKeyID.delete)
        scheduler.advance(0.5)
        session.handleDeleteRepeat()
        assertEquals("a", proxy.text)
    }

    // 长按退格按词加速（R10）

    private fun holdDelete(then: () -> Unit) {
        container.keyboardView.onKeyContact!!(FunctionKeyID.delete)
        then()
    }

    private fun repeatAt(seconds: Double) {
        scheduler.advance(seconds)
        session.handleDeleteRepeat()
    }

    @Test
    fun deleteRepeatDeletesCharactersForOneSecondThenWords() {
        start("one two   ")
        holdDelete {
            repeatAt(0.42)
            assertEquals("one two  ", proxy.text)
            repeatAt(0.085)
            assertEquals("one two ", proxy.text)
            // 1 秒后：尾部空格连同前一个单词一起删。
            repeatAt(0.6)
            assertEquals("one ", proxy.text)
            repeatAt(0.085)
            assertEquals("", proxy.text)
        }
    }

    @Test
    fun deleteRepeatWordsAcrossNewlinesChineseMixedEmojiAndPunctuation() {
        start("foo bar\nbaz")
        holdDelete {
            repeatAt(1.1)
            assertEquals("foo bar\n", proxy.text)
            // 换行单独占一拍，不会连带上一行。
            repeatAt(0.085)
            assertEquals("foo bar", proxy.text)
            repeatAt(0.085)
            assertEquals("foo ", proxy.text)
        }

        start("你好，世界")
        holdDelete {
            repeatAt(1.1)
            assertEquals("你好，", proxy.text)
            repeatAt(0.085)
            assertEquals("你好", proxy.text)
            repeatAt(0.085)
            assertEquals("", proxy.text)
        }

        start("中文测试 mixed words")
        holdDelete {
            repeatAt(1.1)
            assertEquals("中文测试 mixed ", proxy.text)
            repeatAt(0.085)
            assertEquals("中文测试 ", proxy.text)
            repeatAt(0.085)
            assertEquals("", proxy.text)
        }

        val family = "\uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC67"
        start("hi!! $family\uD83C\uDDEF\uD83C\uDDF5\uD83D\uDE00")
        holdDelete {
            repeatAt(1.1)
            assertEquals("hi!! $family\uD83C\uDDEF\uD83C\uDDF5", proxy.text)
            repeatAt(0.085)
            assertEquals("hi!! $family", proxy.text)
            repeatAt(0.085)
            assertEquals("hi!! ", proxy.text)
            repeatAt(0.085)
            assertEquals("hi!!", proxy.text)
            repeatAt(0.085)
            assertEquals("hi!", proxy.text)
            repeatAt(0.085)
            assertEquals("hi", proxy.text)
            repeatAt(0.085)
            assertEquals("", proxy.text)
        }
    }

    @Test
    fun deleteRepeatWithoutOrWithStaleContextDeletesOneCharacter() {
        start("abcdef")
        proxy.hidden = true
        holdDelete {
            repeatAt(1.2)
            assertEquals("abcde", proxy.text)
            repeatAt(0.085)
            assertEquals("abcd", proxy.text)
        }

        start("hello world")
        proxy.hidden = false
        proxy.stale = "hello world"
        holdDelete {
            repeatAt(1.2)
            assertEquals("hello ", proxy.text)
            // 宿主迟迟没回报新上下文：只删一个字符，不乱猜词边界。
            repeatAt(0.085)
            assertEquals("hello", proxy.text)
            repeatAt(0.085)
            assertEquals("hell", proxy.text)
        }
    }

    @Test
    fun demoCommitsOnLiftAndTimesDeleteFromContact() {
        val demoSettings = FakeSettings()
        val demoContainer = FakeContainer()
        val demoProxy = FakeProxy("hello world")
        val demo = TypingSession(TypingSession.Host.IN_APP_DEMO, demoSettings, sounds, scheduler)
        demo.attach(demoContainer, demoProxy)

        demoContainer.keyboardView.onKeyContact!!(FunctionKeyID.delete)
        scheduler.advance(0.05)
        demo.handleKey(FunctionKeyID.delete)
        assertEquals("hello worl", demoProxy.text)
        scheduler.advance(0.37)
        demo.handleDeleteRepeat()
        assertEquals("hello wor", demoProxy.text)
        scheduler.advance(0.63) // 按住 1.05 s：从落指算已超 1 秒，按词删。
        demo.handleDeleteRepeat()
        assertEquals("hello ", demoProxy.text)
    }

    @Test
    fun demoDeletePressUsingUpPinyinStopsRepeatAndDirectRepeatWorks() {
        val demoSettings = FakeSettings().apply { language = InputLanguage.CHINESE }
        val demoContainer = FakeContainer()
        val demoProxy = FakeProxy("ab")
        val demo = TypingSession(
            TypingSession.Host.IN_APP_DEMO, demoSettings, sounds, scheduler, pinyin = PinyinEngine(FakeRime()),
        )
        demo.attach(demoContainer, demoProxy)
        demo.handleKey("n")
        assertEquals("n", demoContainer.preedit)

        demoContainer.keyboardView.onKeyContact!!(FunctionKeyID.delete)
        scheduler.advance(0.05)
        demo.handleKey(FunctionKeyID.delete)
        assertEquals("", demoContainer.preedit)
        assertEquals("ab", demoProxy.text)
        repeat(5) { scheduler.advance(0.085); demo.handleDeleteRepeat() }
        scheduler.advance(1.5)
        demo.handleDeleteRepeat()
        assertEquals("ab", demoProxy.text)

        // 没有 onKeyContact 直接调用连删仍然生效（正文逐字、拼音逐字母）。
        val plainContainer = FakeContainer()
        val plainProxy = FakeProxy("xy")
        val plain = TypingSession(TypingSession.Host.KEYBOARD_EXTENSION, FakeSettings(), sounds, scheduler)
        plain.attach(plainContainer, plainProxy)
        plain.handleDeleteRepeat()
        assertEquals("x", plainProxy.text)
        plain.handleDeleteRepeat()
        assertEquals("", plainProxy.text)
    }

    @Test
    fun deleteRepeatEmptyContextStillDeletesOneWithoutVibrating() {
        start("abc")
        proxy.stale = "" // 宿主回报空上下文但光标前其实有字。
        var haptics = 0
        session.hapticFeedback = { haptics++ }
        container.keyboardView.onKeyContact!!(FunctionKeyID.delete)
        val afterContact = haptics
        repeatAt(1.05)
        assertEquals("ab", proxy.text)
        assertEquals(afterContact, haptics)
        repeatAt(0.085)
        assertEquals("a", proxy.text)
        assertEquals(afterContact, haptics)
    }

    @Test
    fun deleteRepeatStartsWordsAtOneSecondAndRemovesPunctuationWithSpacesOneGrapheme() {
        start("hello world")
        holdDelete {
            repeatAt(1.0)
            assertEquals("hello ", proxy.text)
        }

        start("hello, ")
        holdDelete {
            repeatAt(1.05)
            assertEquals("hello,", proxy.text)
            repeatAt(0.085)
            assertEquals("hello", proxy.text)
            repeatAt(0.085)
            assertEquals("", proxy.text)
        }
    }

    @Test
    fun deleteRepeatFiftyChineseCharactersWithinThreeSeconds() {
        // 25 个双字词（50 个汉字）。
        val text = List(25) { "汉字" }.joinToString(" ")
        start(text)
        holdDelete {
            repeatAt(1.1)
            var ticks = 1
            while (proxy.text.isNotEmpty() && ticks < 100) {
                repeatAt(0.085)
                ticks++
            }
            assertEquals("", proxy.text)
            assertTrue("ticks=$ticks", ticks * 0.085 <= 3.0)
        }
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

    /** 中文底行逗号句号给全角 id；数字页底行仍是半角。 */
    @Test
    fun commaAndFullStopBesideTheSpaceBar() {
        start()
        type("a,b.")
        assertEquals("A,b.", proxy.text)

        settings.language = InputLanguage.CHINESE
        start()
        press("，", "。")
        assertEquals("，。", proxy.text)
        type("ni")
        press("，")
        assertEquals("，。你，", proxy.text)
        type("ni")
        press("。")
        assertEquals("，。你，你。", proxy.text)
        press("numbers", ",", ".")
        assertEquals("，。你，你。,.", proxy.text)

        for (kind in listOf(KeyboardType.EMAIL_ADDRESS, KeyboardType.URL)) {
            proxy.traits = FieldTraits(keyboardType = kind)
            start("a")
            session.textDidChange()
            press(".", ",")
            assertEquals("a.,", proxy.text)
        }
    }

    @Test
    fun returnFaceFollowsProxyOnFieldChanges() {
        proxy.returnFace = "搜索"
        start()
        assertEquals("搜索", container.shownReturnFace)
        proxy.returnFace = "发送"
        session.textDidChange()
        assertEquals("发送", container.shownReturnFace)
        proxy.returnFace = "⏎"
        session.synchronizeField()
        assertEquals("⏎", container.shownReturnFace)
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
        assertEquals(listOf("“”", "—", "…"), container.words)
        select(1)
        assertEquals("1—", proxy.text)
        assertEquals(emptyList<String>(), container.keyboardView.animated)
        press("symbols")
        assertEquals(listOf("“”", "—", "…"), container.words)
        start("")
        press("letters")
        assertEquals(listOf("I’m", "I", "The"), container.words)
    }

    @Test
    fun symbolShortcutsFollowLanguageAndInsertPairsInPlace() {
        settings.language = InputLanguage.CHINESE
        settings.animatesCompletions = false
        start("")
        press("numbers")
        assertEquals(listOf("“”", "《》", "（）"), container.words)
        press("symbols")
        assertEquals(listOf("“”", "《》", "（）"), container.words)
        proxy.after = "尾"
        container.onCandidateSelected!!(1)
        scheduler.runBackground()
        assertTrue(proxy.text.endsWith("《"))
        assertTrue(proxy.after.startsWith("》尾"))
        assertEquals(listOf("《》"), proxy.insertedPayloads.takeLast(1))
        assertEquals(KeyboardPage.SYMBOLS, session.engine.page)
        assertNull(container.undoTitle)
        assertEquals(emptyList<String>(), container.keyboardView.animated)

        // 成对插入后回字母页打字，字落在中间。
        press("letters", "n", "i", "space")
        assertTrue(proxy.text.endsWith("《你"))
        assertTrue(proxy.after.startsWith("》尾"))

        // 拼音被快捷项打断：先出首选再上屏符号，不给撤销。
        proxy.after = ""
        start("")
        press("n", "i", "numbers")
        session.placeCandidatesForTesting(listOf(CandidateItem("《》", 0, "《》")))
        select(0)
        assertEquals("你《", proxy.text)
        assertEquals("》", proxy.after)
        assertEquals("", container.preedit)
        assertNull(container.undoTitle)

        // 切语言立刻换快捷项。
        press("numbers")
        assertEquals(listOf("“”", "《》", "（）"), container.words)
        press(FunctionKeyID.language)
        assertEquals(listOf("“”", "—", "…"), container.words)
        assertEquals(KeyboardPage.NUMBERS, session.engine.page)
        select(0)
        press("a")
        assertTrue(proxy.text.endsWith("“a"))
        assertTrue(proxy.after.startsWith("”"))

        // R41 数字标点 settle。
        settings.language = InputLanguage.CHINESE
        proxy.after = ""
        start("")
        press("numbers", "3", "0", "：")
        assertEquals("30:", proxy.text)
        select(1)
        assertEquals("30：《", proxy.text)
        assertEquals("》", proxy.after)
    }

    @Test
    fun chineseMarksAreKeyIdsAndInterruptPinyin() {
        settings.language = InputLanguage.CHINESE
        start("好")
        press("numbers", "、")
        assertEquals("好、", proxy.text)
        press("“", "”")
        assertEquals("好、“”", proxy.text)
        assertEquals(KeyboardPage.NUMBERS, session.engine.page)
        press("symbols", "「", "］")
        assertEquals("好、“”「］", proxy.text)
        assertEquals(KeyboardPage.SYMBOLS, session.engine.page)

        start("")
        press("n", "i", "、")
        assertEquals("你、", proxy.text)
        assertEquals("", container.preedit)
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
        container.onStrike!!("a", false)
        assertTrue(sounds.played.isEmpty())
        container.keyboardView.onKeyContact!!("a")
        container.keyboardView.onKeyContact!!("space")
        session.isReduceMotionEnabled = { true }
        container.keyboardView.onKeyContact!!("a")
        session.isReduceMotionEnabled = { false }
        container.onStrike!!("a", true)
        container.onStrike!!("b", false)
        container.keyboardView.onMechanism!!(SelectricSound.FEED)
        assertEquals(
            listOf("a" to 0.46f, "space" to 0.62f, "a" to 0.62f, "a" to 0.46f, "mech-feed" to 0.20f),
            sounds.played,
        )
        sounds.played.clear()
        session.keyboardWillDisappear()
        container.keyboardView.onKeyContact!!("a")
        container.onStrike!!("a", true)
        session.setSoundEnabled(false)
        session.soundPreflight()
        container.keyboardView.onKeyContact!!("a")
        assertTrue(sounds.played.isEmpty())
    }

    @Test
    fun theKeyPreviewSwitchIsStored() {
        start()
        assertTrue(settings.keyPreviewEnabled)
        container.actions.onKeyPreview!!(false)
        assertFalse(settings.keyPreviewEnabled)
    }

    @Test
    fun loupeSwitchIsIndependentOfKeyPreview() {
        start()
        container.actions.onLoupe!!(false)
        assertFalse(settings.loupeEnabled)
        assertTrue(settings.keyPreviewEnabled)
        container.actions.onLoupe!!(true)
        assertTrue(settings.loupeEnabled)
    }

    @Test
    fun theContainerHearsWhetherTheFieldIsAPassword() {
        start()
        assertFalse(container.fieldIsSecure)
        proxy.traits = FieldTraits(isPassword = true)
        session.textDidChange()
        assertTrue(container.fieldIsSecure)
        proxy.traits = FieldTraits()
        session.textDidChange()
        assertFalse(container.fieldIsSecure)
    }

    @Test
    fun aLongPressTicksOnceUnderTheHapticsSwitchWithoutSound() {
        start()
        var haptics = 0
        session.hapticFeedback = { haptics++ }
        container.keyboardView.onLongPress!!()
        assertEquals(1, haptics)
        session.setHapticsEnabled(false)
        container.keyboardView.onLongPress!!()
        assertEquals(1, haptics)
        assertTrue(sounds.played.isEmpty())
    }

    @Test
    fun hapticsFollowContactSwitchAndRepeatedDelete() {
        start("abcd")
        assertTrue(settings.hapticsEnabled)
        var haptics = 0
        session.hapticFeedback = { haptics++ }
        container.keyboardView.onKeyContact!!("a")
        assertEquals(1, haptics)
        assertEquals(listOf("a" to 0.46f), sounds.played)

        // 触底、抬键、程序补打与重放不再震。
        container.onStrike!!("a", false)
        container.onKey!!("a")
        container.onStrike!!("a", true)
        assertEquals(1, haptics)

        container.actions.onHaptics!!(false)
        container.keyboardView.onKeyContact!!("b")
        session.handleDeleteRepeat()
        assertEquals(1, haptics)
        assertEquals("abcd", proxy.text)

        container.actions.onHaptics!!(true)
        session.handleDeleteRepeat()
        assertEquals(2, haptics)
        assertEquals("abc", proxy.text)
        // 默认走键盘视图自身的 performKeyHaptic；退格震动不看声音开关。
        session.hapticFeedback = null
        session.setSoundEnabled(false)
        session.handleDeleteRepeat()
        assertEquals(1, container.keyboardView.haptics)
        assertEquals("ab", proxy.text)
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
    fun ellipsisAndDashDoubleOnlyInChinese() {
        start("a")
        press("numbers", "_")
        assertEquals("a_", proxy.text)
        press("…")
        assertEquals("a_…", proxy.text)
        settings.language = InputLanguage.CHINESE
        start("好")
        press("…", "—")
        assertEquals("好……——", proxy.text)
        for (mark in listOf("…", "—")) {
            val symbol = ChinesePunctuation.convert(mark, null)
            start()
            press("n", "i", mark)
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

    /** R69.4: the 1 key types "、" on its own, and splits syllables while composing. */
    @Test
    fun theNineKeyOneTypesTheEnumerationCommaOrSplitsWords() {
        settings.language = InputLanguage.CHINESE
        settings.nineKey = true
        start("")
        press("nine1")
        assertEquals("、", proxy.text)
        press("nine6", "nine4", "nine1")
        assertEquals("、", proxy.text)
        assertTrue(container.preedit, container.preedit.endsWith("'"))
    }

    /** The sound bank knows the half-width marks only. */
    @Test
    fun fullWidthMarksSoundAsTheirHalfWidthForms() {
        start("")
        for (mark in listOf("，", "。", "？", "！", "：", "；", "…", "、")) container.keyboardView.onKeyContact!!(mark)
        assertEquals(listOf(",", ".", "?", "!", ":", ";", ".", ","), sounds.played.map { it.first })
    }

    // 收起键盘后保留拼音（R14）

    private fun composeInChinese(raw: String, initial: String = "x") {
        settings.language = InputLanguage.CHINESE
        start(initial)
        type(raw)
        assertEquals(raw, container.preedit)
    }

    @Test
    fun keptPinyinRestoresWithinAMinuteWithGridClosed() {
        composeInChinese("nihao", "hi ")
        container.onToggleCandidateGrid!!()
        assertTrue(container.gridOpen)

        session.keyboardWillDisappear()
        assertEquals("", container.preedit)
        assertTrue(!container.gridOpen)

        // 收起期间文本未变（包括远端窗口比缓存短的情况由后缀比对覆盖），59.9 秒后回来。
        scheduler.advance(59.9)
        session.keyboardDidAppear()
        assertEquals("nihao", container.preedit)
        assertEquals("你好", container.pinyin.firstOrNull())
        assertTrue(!container.gridOpen)
        assertEquals("hi ", proxy.text)

        // 只恢复一次，不重复打入字母。
        session.keyboardDidAppear()
        assertEquals("nihao", container.preedit)
        press("space")
        assertEquals("hi 你好", proxy.text)
    }

    /** 逐键打字，[at] 处的字母带着偏向 [neighbor] 的落点。 */
    private fun tap(letters: String, at: Int, neighbor: String) = letters.forEachIndexed { index, letter ->
        container.keyboardView.onLetterContact!!(letter.toString(), if (index == at) neighbor else null)
        press(letter.toString())
    }

    // R44

    private fun startNext(text: String = "") {
        settings.language = InputLanguage.CHINESE
        session.pinyin!!.nextTable = nextStore(
            "好" to "短", "你好" to "好的 意思 运 大 的", "好的" to "啊 呢", "国" to "短", "中国" to "人 队", "中国人" to "",
        )
        start(text)
    }

    @Test
    fun nextWordsFollowACommitAndChain() {
        startNext()
        type("nihao ")
        assertEquals(listOf("好的", "意思", "运", "大", "的"), container.words)
        assertEquals("nihao", container.undoTitle)
        assertNull(container.strong)
        select()
        // 整个上屏，不加空格、不逐字演示。
        assertEquals("你好好的", proxy.text)
        assertNull(container.undoTitle)
        assertEquals(listOf("啊", "呢"), container.words)
        select(1)
        assertEquals("你好好的呢", proxy.text)
        assertEquals(emptyList<String>(), container.words)
        press("space")
        assertEquals("你好好的呢 ", proxy.text)
    }

    @Test
    fun spaceStaysASpaceWithNextWords() {
        startNext("中国")
        assertEquals(listOf("人", "队"), container.words)
        press("space")
        assertEquals("中国 ", proxy.text)
    }

    @Test
    fun nextWordsHideWhileComposingAndOnStopRows() {
        startNext("中国")
        press("n")
        assertEquals(emptyList<String>(), container.words)
        press("delete")
        assertEquals(listOf("人", "队"), container.words)
        for (text in listOf("中国人", "中国。", "abc", "")) {
            proxy.text = text
            session.textDidChange()
            assertEquals(text, emptyList<String>(), container.words)
        }
        proxy.text = "中国"
        proxy.hidden = true
        session.textDidChange()
        assertEquals(emptyList<String>(), container.words)
    }

    @Test
    fun noNextWordsInSecureOrAddressFields() {
        for (traits in listOf(FieldTraits(isPassword = true)) + listOf(
            KeyboardType.URL, KeyboardType.EMAIL_ADDRESS, KeyboardType.ASCII_CAPABLE, KeyboardType.NUMBER_PAD,
        ).map { FieldTraits(keyboardType = it) }) {
            proxy.traits = traits
            proxy.documentID = java.util.UUID.randomUUID()
            startNext("中国")
            session.textDidChange()
            // 在这些框里切成中文也不联想。
            if (!traits.isPassword) press("language")
            press("letters")
            proxy.text = "中国"
            session.textDidChange()
            assertTrue("$traits", "人" !in container.words)
        }
    }

    @Test
    fun noNextWordsWithoutTheTable() {
        settings.language = InputLanguage.CHINESE
        start()
        type("nihao ")
        assertEquals("你好", proxy.text)
        assertEquals(emptyList<String>(), container.words)
        assertEquals("nihao", container.undoTitle)
    }

    private fun startChinese() {
        settings.language = InputLanguage.CHINESE
        start()
    }

    @Test
    fun aCorrectionFollowsTheOriginalsAndSpaceNeverCommitsIt() {
        startChinese()
        tap("nihap", at = 4, neighbor = "o")
        assertEquals(listOf("你哈", "你好"), container.pinyin)
        assertEquals("nihap", container.preedit)
        press("space")
        assertEquals("你哈", proxy.text)

        proxy.text = ""
        tap("nihap", at = 4, neighbor = "o")
        container.onPinyinCandidate!!(1)
        assertEquals("你好", proxy.text)
        assertEquals("", container.preedit)

        // 没有原候选：纠错排在最前，空格仍上屏原文。
        proxy.text = ""
        tap("nihso", at = 3, neighbor = "a")
        assertEquals(listOf("你好"), container.pinyin)
        press("space")
        assertEquals("nihso", proxy.text)
    }

    @Test
    fun restoringACorrectionBringsBackItsNeighbours() {
        startChinese()
        tap("nihso", at = 3, neighbor = "a")
        val shown = container.pinyin
        container.onPinyinCandidate!!(shown.indexOf("你好"))
        assertEquals("nihso", container.undoTitle)
        container.undo()
        assertEquals("", proxy.text)
        assertEquals(shown, container.pinyin)
    }

    @Test
    fun neighboursFollowTypingAndDeletion() {
        startChinese()
        tap("nihs", at = 3, neighbor = "a")
        press(FunctionKeyID.delete)
        type("so")
        assertEquals(emptyList<String>(), container.pinyin)
        press(FunctionKeyID.`return`)

        tap("nihsoo", at = 3, neighbor = "a")
        press(FunctionKeyID.delete)
        assertEquals(listOf("你好"), container.pinyin)
        press(FunctionKeyID.`return`)

        type("nih")
        container.keyboardView.onLetterContact!!("x", "a")
        type("so")
        assertEquals(emptyList<String>(), container.pinyin)
    }

    @Test
    fun restoredPinyinHasNoNeighbours() {
        composeInChinese("")
        tap("nihso", at = 3, neighbor = "a")
        assertEquals(listOf("你好"), container.pinyin)
        session.keyboardWillDisappear()
        session.keyboardDidAppear()
        assertEquals("nihso", container.preedit)
        assertEquals(emptyList<String>(), container.pinyin)
    }

    @Test
    fun keptPinyinDroppedAfterSixtySecondsOrContextOrFieldChange() {
        // 超过一分钟。
        composeInChinese("ni")
        session.keyboardWillDisappear()
        scheduler.advance(60.1)
        session.keyboardDidAppear()
        assertEquals("", container.preedit)
        assertEquals("x", proxy.text)

        // 光标前文字变化 / 光标移动。
        composeInChinese("ni")
        session.keyboardWillDisappear()
        proxy.text = "y"
        scheduler.advance(1.0)
        session.keyboardDidAppear()
        assertEquals("", container.preedit)
        assertEquals("y", proxy.text)

        // 光标后文字变化。
        composeInChinese("ni")
        session.keyboardWillDisappear()
        proxy.after = " tail"
        scheduler.advance(1.0)
        session.keyboardDidAppear()
        assertEquals("", container.preedit)

        // 换了输入框（文档 ID 与文本都变了）。
        composeInChinese("ni")
        session.keyboardWillDisappear()
        proxy.documentID = java.util.UUID.randomUUID()
        proxy.text = "another field"
        scheduler.advance(1.0)
        session.keyboardDidAppear()
        assertEquals("", container.preedit)
        assertEquals("another field", proxy.text)

        // 宿主不给上下文时不恢复。
        composeInChinese("ni")
        session.keyboardWillDisappear()
        proxy.hidden = true
        scheduler.advance(1.0)
        session.keyboardDidAppear()
        assertEquals("", container.preedit)
    }

    private fun pinyinAfterReopen(savedField: FieldIdentity, shownField: FieldIdentity, text: String): String {
        settings.language = InputLanguage.CHINESE
        proxy.fieldIdentity = savedField
        start(text)
        type("ni")
        assertEquals("ni", container.preedit)
        session.keyboardWillDisappear()
        proxy.text = text
        proxy.after = ""
        proxy.documentID = java.util.UUID.randomUUID() // 再唤起时 documentID 会变，不能作为字段身份。
        proxy.fieldIdentity = shownField
        scheduler.advance(1.0)
        session.keyboardDidAppear()
        val result = container.preedit
        session.keyboardWillDisappear()
        return result
    }

    @Test
    fun keptPinyinChecksFieldIdentityFromEditorInfo() {
        val a = FieldIdentity("pkg", 101, 1)
        // 两个空输入框：id 不同则丢弃。
        assertEquals("", pinyinAfterReopen(a, FieldIdentity("pkg", 102, 1), ""))
        // 同一可用 id 且文字未变（空文本）：恢复。
        assertEquals("ni", pinyinAfterReopen(a, a.copy(), ""))
        // fieldId 为 0 或 View.NO_ID(-1) 且周围文字为空：丢弃。
        assertEquals("", pinyinAfterReopen(a.copy(fieldId = 0), FieldIdentity("pkg", 0, 1), ""))
        assertEquals("", pinyinAfterReopen(a.copy(fieldId = -1), FieldIdentity("pkg", -1, 1), ""))
        // fieldId 不可用但周围文字非空且相等：恢复。
        assertEquals("ni", pinyinAfterReopen(a.copy(fieldId = 0), FieldIdentity("pkg", 0, 1), "ab"))
        assertEquals("ni", pinyinAfterReopen(a.copy(fieldId = -1), FieldIdentity("pkg", -1, 1), "ab"))
        // packageName 或 inputType 不同：身份不同，丢弃。
        assertEquals("", pinyinAfterReopen(a, a.copy(packageName = "other.pkg"), "ab"))
        assertEquals("", pinyinAfterReopen(a, a.copy(inputType = 2), "ab"))
    }

    @Test
    fun keptPinyinNotSavedForPasswordOrNoLearningFields() {
        settings.language = InputLanguage.CHINESE
        start("x")
        type("ni")
        assertTrue(session.pinyin!!.isComposing)
        proxy.traits = FieldTraits(noPersonalizedLearning = true)
        session.keyboardWillDisappear()
        scheduler.advance(1.0)
        session.keyboardDidAppear()
        assertEquals("", container.preedit)

        type("ni")
        assertTrue(session.pinyin!!.isComposing)
        proxy.traits = FieldTraits(isPassword = true)
        session.keyboardWillDisappear()
        scheduler.advance(1.0)
        session.keyboardDidAppear()
        assertEquals("", container.preedit)
    }

    @Test
    fun keptPinyinDroppedWhenLanguageChangesOrWordsClearedWhileHidden() {
        composeInChinese("ni")
        session.keyboardWillDisappear()
        // 收起期间用户在设置里改成英文（下次唤起 reloadSettings 后生效）。
        settings.language = InputLanguage.ENGLISH
        scheduler.advance(1.0)
        session.reloadSettings()
        session.keyboardDidAppear()
        assertEquals("", container.preedit)
        assertEquals(InputLanguage.ENGLISH, session.settings.language)

        // 收起期间通过面板回调切到英文。
        settings.language = InputLanguage.CHINESE
        composeInChinese("ni")
        session.keyboardWillDisappear()
        container.actions.onLanguage!!(InputLanguage.ENGLISH)
        scheduler.advance(1.0)
        session.keyboardDidAppear()
        assertEquals("", container.preedit)
        settings.language = InputLanguage.CHINESE

        // 收起期间清除已学词语（无论从会话回调还是直接在共享引擎上清除）。
        composeInChinese("ni")
        session.keyboardWillDisappear()
        container.actions.onClearLearnedWords!! {}
        scheduler.advance(1.0)
        session.keyboardDidAppear()
        assertEquals("", container.preedit)
        assertEquals("x", proxy.text)

        composeInChinese("ni")
        session.keyboardWillDisappear()
        session.pinyin!!.clearLearnedWords()
        scheduler.advance(1.0)
        session.keyboardDidAppear()
        assertEquals("", container.preedit)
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
