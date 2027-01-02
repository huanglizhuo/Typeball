package com.clothpath.typeball.core

import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** 约定 A–C：字球表、Gboard 键位、长按、分词键、中文标点与统一刷新。 */
class TypeballContractTest {
    private class RecordingContainer : TypingContainer by FakeContainer() {
        val rowsUpdates = ArrayList<List<KeyRow>>()
        val lamps = ArrayList<ShiftState>()
        override fun setRows(rows: List<KeyRow>) {
            rowsUpdates.add(rows)
        }
        override fun setShiftState(state: ShiftState) {
            lamps.add(state)
        }
        var undoAction: (() -> Unit)? = null
        override fun showCandidateUndo(title: String?, perform: () -> Unit) {
            if (title != null) undoAction = perform
        }
    }

    private class Rig(val language: InputLanguage = InputLanguage.ENGLISH) {
        val scheduler = FakeScheduler()
        val settings = FakeSettings().apply { this.language = this@Rig.language }
        val container = RecordingContainer()
        val proxy = FakeProxy()
        val rime = FakeRime()
        val session = TypingSession(
            TypingSession.Host.KEYBOARD_EXTENSION, settings, FakeSounds(), scheduler,
            CandidateEngine(listOf("pocket"), emptyMap()), PinyinEngine(rime),
        )

        init {
            session.attach(container, proxy)
            scheduler.runBackground()
        }

        fun press(vararg keys: String) {
            for (key in keys) {
                scheduler.advance(1.0)
                container.onKey!!(key)
                scheduler.runBackground()
            }
        }
    }

    private fun wheelFor(page: KeyboardPage, shift: ShiftState) = when (page) {
        KeyboardPage.NUMBERS -> TypeWheel.NUMBERS
        KeyboardPage.SYMBOLS -> TypeWheel.SYMBOLS
        KeyboardPage.LETTERS -> if (shift == ShiftState.OFF) TypeWheel.LOWERCASE else TypeWheel.LETTERS
    }

    @Test
    fun everyKeycapIdAndHoldOutputResolvesOnAWheel() {
        for (language in InputLanguage.entries) {
            for (page in KeyboardPage.entries) {
                for (shift in listOf(ShiftState.OFF, ShiftState.ONE_SHOT, ShiftState.LOCKED)) {
                    val rows = KeyboardLayout.rows(page, shift, language)
                    val wheel = wheelFor(page, shift)
                    rows.flatten().filter { it.id.length == 1 }.forEach { key ->
                        // 分词键不在 letters/lowercase 球上：按约定不动不敲。
                        if (key.id == "'") return@forEach
                        val cell = SelectricInk().select(key.id, wheel)
                        assertNotNull("no die for ${key.id} ($key) on $wheel $language $page $shift", cell)
                        val expectedGlyph = SelectricCharacterMap.foldPunctuation(key.label[0]).toString().let { glyph ->
                            if (wheel == TypeWheel.LETTERS && glyph.length == 1 && glyph[0] in 'a'..'z') glyph.uppercase() else glyph
                        }
                        assertEquals(expectedGlyph, cell!!.glyph)
                    }
                    for ((id, symbol) in KeyboardLayout.holdSymbols(language)) {
                        assertNotNull(
                            "hold $id -> $symbol on no wheel",
                            TypeWheel.entries.firstNotNullOfOrNull { w -> SelectricCharacterMap(symbol, w) },
                        )
                    }
                }
            }
        }
    }

    @Test
    fun typeWheelBandsAndHomeMatchContractA() {
        assertEquals(listOf("1234RETYZUQW56", "7890FGHIJPOX,.", "?!#@VALKMNBCDS"), TypeWheel.LETTERS.bands.map { it.joinToString("") })
        assertEquals(listOf("1234retyzuqw56", "7890fghijpox,.", "?!#@valkmnbcds"), TypeWheel.LOWERCASE.bands.map { it.joinToString("") })
        assertEquals(listOf("1234567890@#\$_", "&-+()/*\"':;!?,", ".、“”1234567890"), TypeWheel.NUMBERS.bands.map { it.joinToString("") })
        assertEquals(listOf("~`|•√π÷×§∆£¢€¥", "^°={}\\%©®™✓[]<", ">*「」‘’~`|•√π÷×"), TypeWheel.SYMBOLS.bands.map { it.joinToString("") })
        assertEquals(listOf(",.?!1abc2def3'", "ghi40jkl5mno6、", "pqrs7tuv8wxyz9"), TypeWheel.NINE_KEY.bands.map { it.joinToString("") })
        assertEquals(listOf("T", "t", "5", "%", "k"), TypeWheel.entries.map { it.home })
        assertEquals(listOf("letters", "lowercase", "numbers", "symbols", "nine-key"), TypeWheel.entries.map { it.rawValue })
        assertEquals('.', SelectricCharacterMap.foldPunctuation('…'))
        assertEquals('-', SelectricCharacterMap.foldPunctuation('—'))
        assertEquals('>', SelectricCharacterMap.foldPunctuation('》'))
        assertEquals('[', SelectricCharacterMap.foldPunctuation('【'))
    }

    @Test
    fun layoutMatchesGboardAndSlotThirtyFour() {
        val enNumbers = KeyboardLayout.rows(KeyboardPage.NUMBERS, language = InputLanguage.ENGLISH)
        assertEquals("1234567890", enNumbers[0].joinToString("") { it.id })
        assertEquals("@#\$_&-+()", enNumbers[1].joinToString("") { it.id })
        assertEquals("*\"':;!?", enNumbers[2].filter { it.id.length == 1 }.joinToString("") { it.id })
        assertEquals("=\\<", enNumbers[2].first().label)
        assertEquals(listOf("letters", "nextKeyboard", "space", "return", ",", ".", "/"), enNumbers[3].map { it.id })

        val enSymbols = KeyboardLayout.rows(KeyboardPage.SYMBOLS, language = InputLanguage.ENGLISH)
        assertEquals("~`|•√π÷×§∆", enSymbols[0].joinToString("") { it.id })
        assertEquals("?123", enSymbols[2].first().label)
        assertEquals(listOf("letters", "<", ">", "\\"), listOf(enSymbols[3][0].id, enSymbols[3][4].id, enSymbols[3][5].id, enSymbols[3][6].id))

        val zhNumbers = KeyboardLayout.rows(KeyboardPage.NUMBERS, language = InputLanguage.CHINESE)
        assertEquals("@#\$_&-+（）", zhNumbers[1].joinToString("") { it.id })
        assertEquals("/", zhNumbers[3].last().id)
        assertEquals("返回", zhNumbers[3].first().label)
        assertEquals(listOf(",", "."), listOf(zhNumbers[3][4].id, zhNumbers[3][5].id))

        val zhSymbols = KeyboardLayout.rows(KeyboardPage.SYMBOLS, language = InputLanguage.CHINESE)
        assertEquals("~`|•√π÷×*§", zhSymbols[0].joinToString("") { it.id })
        assertEquals("%‘’™✓［］", zhSymbols[2].filter { it.id.length == 1 }.joinToString("") { it.id })
        assertEquals(listOf("<", ">"), listOf(zhSymbols[3][4].id, zhSymbols[3][5].id))

        assertEquals("q", KeyboardLayout.rows(KeyboardPage.LETTERS, ShiftState.LOCKED, InputLanguage.ENGLISH)[0][0].id)
        assertEquals("Q", KeyboardLayout.rows(KeyboardPage.LETTERS, ShiftState.ONE_SHOT, InputLanguage.ENGLISH)[0][0].label)
    }

    @Test
    fun separatorKeyReplacesShiftOnlyWhileComposingInChinese() {
        val zh = Rig(InputLanguage.CHINESE)
        assertEquals(FunctionKeyID.shift, zh.container.rowsUpdates.last()[2].first().id)
        zh.press("n")
        assertEquals("'", zh.container.rowsUpdates.last()[2].first().id)
        assertEquals("分词", zh.container.rowsUpdates.last()[2].first().label)
        zh.press("'")
        assertEquals("n'", zh.session.pinyin?.rawInput)
        zh.press("space")
        assertFalse(zh.session.pinyin!!.isComposing)
        assertEquals(FunctionKeyID.shift, zh.container.rowsUpdates.last()[2].first().id)

        // 引擎加载扣着字母时同样显示分词键。
        val loading = TypingSession(TypingSession.Host.KEYBOARD_EXTENSION, FakeSettings().apply { language = InputLanguage.CHINESE },
            FakeSounds(), FakeScheduler(), null, null)
        val loadingContainer = RecordingContainer()
        loading.attach(loadingContainer, FakeProxy())
        loadingContainer.onKey!!("n")
        assertEquals("'", loadingContainer.rowsUpdates.last()[2].first().id)
    }

    @Test
    fun chinesePunctuationDigitR41AndDoubleMarks() {
        assertEquals(",", ChinesePunctuation.convert("，", "共3"))
        assertEquals("，", ChinesePunctuation.convert("，", "共"))
        assertEquals("……", ChinesePunctuation.convert("…", null))
        assertEquals("——", ChinesePunctuation.convert("—", null))
        assertEquals("：", ChinesePunctuation.convert("：", "好"))
        assertEquals(",", ChinesePunctuation.convert(",", "共3"))

        val zh = Rig(InputLanguage.CHINESE)
        zh.proxy.text = "共3"
        zh.session.textDidChange()
        zh.press("。")
        assertEquals("共3.", zh.proxy.text)
        zh.press("n", "i", "space")
        assertEquals("共3。你", zh.proxy.text)

        val lineNumber = Rig(InputLanguage.CHINESE)
        lineNumber.press("numbers", "1", "letters", "。", "n", "i", "space")
        assertEquals("1.你", lineNumber.proxy.text)

        val marks = Rig(InputLanguage.CHINESE)
        marks.press("…", "—")
        assertEquals("……——", marks.proxy.text)
        marks.proxy.text = "abc5"
        marks.session.textDidChange()
        marks.press("：")
        assertEquals("abc5:", marks.proxy.text)
        marks.press("a", "space")
        assertEquals("abc5：a", marks.proxy.text)

        // 数字页半角 , . 不参与 R41，后面跟字母也不变全角。
        val half = Rig(InputLanguage.CHINESE)
        half.proxy.text = "好"
        half.press("numbers", ",", ".", "letters", "a", "space")
        assertEquals("好,.a", half.proxy.text)
    }

    /** R69.3: whole caps fill the left column; in landscape, one beside each key row. */
    @Test
    fun theNineKeyColumnIsAStackOfWholeCaps() {
        for ((size, landscape, count) in listOf(Triple(LayoutSize(390f, 286f), false, 4), Triple(LayoutSize(820f, 146f), true, 3))) {
            val bed = SelectricLayout.Keybed(size, showsSideKey = true, secondRowTen = false, compactLandscape = landscape, nineKey = true)
            assertEquals(count, bed.stripCount)
            assertEquals(bed.strip.height, count * bed.stripItem + (count - 1) * bed.stripGap, 0.01f)
            if (!landscape) continue
            for (row in 0 until 3) {
                val top = bed.strip.minY + row * (bed.stripItem + bed.stripGap)
                assertTrue("row $row at $top", bed.keys.any { abs(it.minY - top) < 0.01f && abs(it.height - bed.stripItem) < 0.01f })
            }
        }
        assertEquals(0, SelectricLayout.Keybed(LayoutSize(390f, 286f), showsSideKey = true, secondRowTen = false).stripCount)
    }

    @Test
    fun keybedWithTenInSecondRowAlignsWithRowZeroAndHitsSlot34() {
        val size = LayoutSize(390f, 286f)
        val nine = SelectricLayout.Keybed(size, showsSideKey = true, secondRowTen = false)
        val ten = SelectricLayout.Keybed(size, showsSideKey = true, secondRowTen = true)
        assertFalse(nine.usesVerticalBands)
        assertTrue(ten.usesVerticalBands)
        assertTrue(nine.keys[34].isEmpty)
        assertEquals(35, ten.keys.size)
        assertFalse(ten.keys[34].isEmpty)
        assertEquals(ten.keys[0].minX, ten.keys[10].minX, 0.001f)
        assertEquals(ten.keys[9].maxX, ten.keys[34].maxX, 0.001f)
        assertEquals(ten.keys[9].minX, ten.keys[34].minX, 0.001f)
        assertEquals(10, ten.hit(LayoutPoint(ten.keys[10].midX, ten.keys[10].midY)))
        assertEquals(34, ten.hit(LayoutPoint(ten.keys[34].midX, ten.keys[34].midY)))
        assertTrue(ten.holds(34, LayoutPoint(ten.keys[34].maxX + 6f, ten.keys[34].midY)))
        assertFalse(ten.holds(34, LayoutPoint(ten.keys[34].maxX + 12f, ten.keys[34].midY)))
        assertEquals(18, nine.hit(LayoutPoint(ten.keys[34].midX, ten.keys[34].midY)))
        val visualBottom = listOf(28, 32, 29, 30, 33, 31).map { ten.keys[it].midX }
        assertEquals(visualBottom.sorted(), visualBottom)
        assertEquals(32, ten.hit(LayoutPoint(ten.keys[32].midX, ten.keys[32].midY)))
    }

    @Test
    fun autoCapitalizeAndPinyinPathsRefreshRowsWithShiftLamp() {
        val rig = Rig(InputLanguage.ENGLISH)
        assertEquals(ShiftState.ONE_SHOT, rig.session.engine.shift)
        assertEquals("Q", rig.container.rowsUpdates.last().flatten().first { it.id == "q" }.label)
        assertEquals(ShiftState.ONE_SHOT, rig.container.lamps.last())
        val countAfterAuto = rig.container.rowsUpdates.size
        repeat(5) { rig.session.textDidChange() }
        assertEquals(countAfterAuto, rig.container.rowsUpdates.size)

        rig.press("a")
        assertEquals("A", rig.proxy.text)
        assertEquals(ShiftState.OFF, rig.session.engine.shift)
        assertEquals("q", rig.container.rowsUpdates.last().flatten().first { it.id == "q" }.label)
        assertEquals(ShiftState.OFF, rig.container.lamps.last())

        rig.proxy.text = "Hello. "
        rig.session.textDidChange()
        assertEquals(ShiftState.ONE_SHOT, rig.session.engine.shift)
        assertEquals("Q", rig.container.rowsUpdates.last().flatten().first { it.id == "q" }.label)
        assertEquals(ShiftState.ONE_SHOT, rig.container.lamps.last())

        rig.settings.language = InputLanguage.CHINESE
        rig.session.reloadSettings()
        rig.press("n", "i")
        assertEquals("'", rig.container.rowsUpdates.last()[2].first().id)
        rig.press("space")
        assertEquals(FunctionKeyID.shift, rig.container.rowsUpdates.last()[2].first().id)
    }

    @Test
    fun shiftLockShowsCapsLabelAndLockedLampAndR14R43Restore() {
        val rig = Rig(InputLanguage.ENGLISH)
        rig.press("shift")
        rig.scheduler.advance(0.5)
        rig.container.onKey!!("shift")
        rig.scheduler.advance(0.1)
        rig.container.onKey!!("shift")
        assertEquals(ShiftState.LOCKED, rig.session.engine.shift)
        val rows = rig.container.rowsUpdates.last()
        assertEquals("⇪", rows[2].first().label)
        assertEquals("Q", rows[0].first().label)
        assertEquals(ShiftState.LOCKED, rig.container.lamps.last())

        // R43：拼音上屏后恢复，分词键与预编辑一起回来。
        val zh = Rig(InputLanguage.CHINESE)
        zh.press("n", "i", "space")
        assertEquals("你", zh.proxy.text)
        assertFalse(zh.container.rowsUpdates.last()[2].first().id == "'")
        zh.container.undoAction!!()
        assertEquals("", zh.proxy.text)
        assertEquals("'", zh.container.rowsUpdates.last()[2].first().id)

        // R14：收起再打开保留拼音，rows 仍是组词态。
        zh.press("n", "i")
        zh.session.keyboardWillDisappear()
        assertEquals(FunctionKeyID.shift, zh.container.rowsUpdates.last()[2].first().id)
        zh.session.keyboardDidAppear()
        assertEquals("'", zh.container.rowsUpdates.last()[2].first().id)
    }

    @Test
    fun lettersPageSwitchLegendIsQuestion123InBothLanguages() {
        for (language in InputLanguage.entries) {
            val rows = KeyboardLayout.rows(KeyboardPage.LETTERS, language = language)
            assertEquals(FunctionKeyID.numbers, rows[3].first().id)
            assertEquals("?123", rows[3].first().label)
        }
        val rig = Rig(InputLanguage.CHINESE)
        assertEquals("?123", rig.container.rowsUpdates.last()[3].first().label)
    }

    @Test
    fun fullwidthPunctuationUsesCommitPinyinUnlessHalfwidthAfterDigit() {
        val zh = Rig(InputLanguage.CHINESE)
        val callbacks = mutableListOf<String>()
        zh.session.willPerformKey = { callbacks.add(it) }

        // 未经 convert 改变的全角标点也走 commitPinyin（内部会补一次空 willPerformKey）。
        zh.press("letters", "！", "“")
        assertEquals("！“", zh.proxy.text)
        assertTrue("commitPinyin marks empty willPerformKey", callbacks.count { it.isEmpty() } >= 2)

        callbacks.clear()
        // 数字后的半角保持现有做法，不走 commitPinyin 的全角标点路径；半角在下一个字母时改回全角。
        zh.proxy.text = "共3"
        zh.session.textDidChange()
        zh.press("，")
        assertEquals("共3,", zh.proxy.text)
        assertFalse(callbacks.any { it.isEmpty() })
        zh.press("a")
        assertTrue(zh.proxy.text.startsWith("共3，"))

        // ASCII 半角与字母/数字不进入中文标点 commitPinyin 分支。
        callbacks.clear()
        zh.session.keyboardWillDisappear(keepPinyin = false)
        zh.settings.language = InputLanguage.CHINESE
        zh.press("numbers", ",", ".")
        assertFalse(callbacks.any { it.isEmpty() })
    }

    @Test
    fun isRevisableTakesHalfwidthMarkWithAsciiDigitImmediatelyBefore() {
        assertFalse(ChinesePunctuation.isRevisable("，", "3"))
        assertFalse(ChinesePunctuation.isRevisable("。", "3"))
        assertFalse(ChinesePunctuation.isRevisable("：", "3"))
        assertFalse(ChinesePunctuation.isRevisable(".", ""))
        assertFalse(ChinesePunctuation.isRevisable(",", "好"))
        assertFalse(ChinesePunctuation.isRevisable(":", "3 "))
        assertFalse(ChinesePunctuation.isRevisable(".", "３"))
        assertTrue(ChinesePunctuation.isRevisable(",", "3"))
        assertTrue(ChinesePunctuation.isRevisable(":", "10"))
        assertTrue(ChinesePunctuation.isRevisable(".", "共3"))
        assertTrue(ChinesePunctuation.isRevisable(".", "共1a3"))
        assertFalse(ChinesePunctuation.isRevisable(".", "1"))
        assertFalse(ChinesePunctuation.isRevisable(".", "好\n12"))
        assertTrue(ChinesePunctuation.isRevisable(".", "好\n1a2"))
    }


    @Test
    fun refreshLayoutRowsForcesResendWithComposingSeparator() {
        val zh = Rig(InputLanguage.CHINESE)
        zh.press("n", "i")
        assertEquals("'", zh.container.rowsUpdates.last()[2].first().id)
        val rowsCount = zh.container.rowsUpdates.size
        val lampCount = zh.container.lamps.size

        // 模拟重放直接改过容器 rows 而会话缓存未变：refreshLayoutRows 强制重发 rows 与 shift 灯并更新缓存。
        zh.session.refreshLayoutRows()
        assertEquals(rowsCount + 1, zh.container.rowsUpdates.size)
        assertEquals(lampCount + 1, zh.container.lamps.size)
        assertEquals("'", zh.container.rowsUpdates.last()[2].first().id)
        assertEquals(ShiftState.OFF, zh.container.lamps.last())

        // 缓存已同步后再做普通刷新不重复下发。
        zh.session.textDidChange()
        assertEquals(rowsCount + 1, zh.container.rowsUpdates.size)
    }

    @Test
    fun rowsUseSessionLanguageEvenWhenDictionaryFailedAndEnglishFieldStaysEnglish() {
        val settings = FakeSettings().apply { language = InputLanguage.CHINESE }
        val container = RecordingContainer()
        val proxy = FakeProxy()
        val failed = TypingSession(
            TypingSession.Host.KEYBOARD_EXTENSION, settings, FakeSounds(), FakeScheduler(), null, null,
        )
        failed.dictionary = DictionaryStatus.FAILED
        failed.attach(container, proxy)
        val letters = container.rowsUpdates.last()
        assertEquals("，", letters[3][4].id)
        assertEquals("。", letters[3][5].id)

        // 强制英文的输入框 language 本身是英文，保持英文键位。
        proxy.traits = FieldTraits(keyboardType = KeyboardType.URL)
        failed.textDidChange()
        assertEquals(InputLanguage.ENGLISH, failed.language)
        assertEquals(",", container.rowsUpdates.last()[3][4].id)
    }
}
