package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TrialPageLogicTest {
    private val none: (String) -> String? = { null }

    @Test
    fun hanIsStruckByItsFirstPinyinLetter() {
        assertEquals("z", replayKey("中") { "zhong" })
        assertEquals("n", replayKey("女") { "nu" })
    }

    @Test
    fun withoutATransliteratorTheLetterIsStable() {
        for (character in listOf("中", "行", "長", "𠀀")) {
            val key = replayKey(character, none)
            assertTrue("$character → $key", key.length == 1 && key[0] in 'a'..'z')
            assertEquals(key, replayKey(character, none))
        }
    }

    @Test
    fun replayKeyKeepsMarkIdsAndLowercasesLetters() {
        assertEquals(FunctionKeyID.`return`, replayKey("\n", none))
        assertEquals(FunctionKeyID.`return`, replayKey("\r\n", none))
        assertEquals(FunctionKeyID.space, replayKey(" ", none))
        assertEquals("a", replayKey("A", none))
        assertEquals("a", replayKey("a", none))
        assertEquals("，", replayKey("，", none))
        assertEquals("…", replayKey("…", none))
        assertEquals("€", replayKey("€", none))
    }

    @Test
    fun replayTargetFindsFirstMatchingLayoutWithOneShotForUppercase() {
        val enLower = replayTarget("a", InputLanguage.ENGLISH, KeyboardPage.NUMBERS, ShiftState.OFF, none)
        assertEquals(KeyboardPage.LETTERS, enLower.page)
        assertEquals(ShiftState.OFF, enLower.shift)
        assertEquals("a", enLower.keyID)

        val upper = replayTarget("Q", InputLanguage.ENGLISH, KeyboardPage.LETTERS, ShiftState.OFF, none)
        assertEquals(KeyboardPage.LETTERS, upper.page)
        assertEquals(ShiftState.ONE_SHOT, upper.shift)
        assertEquals("q", upper.keyID)
        assertEquals("Q", upper.rows[0].first { it.id == "q" }.label)

        // 逗号在字母页底行就有，当前键位直接打出不换页；符号页的 £ 才去符号页。
        val comma = replayTarget(",", InputLanguage.ENGLISH, KeyboardPage.LETTERS, ShiftState.OFF, none)
        assertEquals(KeyboardPage.LETTERS, comma.page)
        val pound = replayTarget("£", InputLanguage.ENGLISH, KeyboardPage.LETTERS, ShiftState.OFF, none)
        assertEquals(KeyboardPage.SYMBOLS, pound.page)

        // 中文全角逗号优先在当前语言找；当前英文时换中文。
        val fullComma = replayTarget("，", InputLanguage.ENGLISH, KeyboardPage.LETTERS, ShiftState.OFF, none)
        assertEquals(InputLanguage.CHINESE, fullComma.language)
        assertEquals(KeyboardPage.LETTERS, fullComma.page)

        // 当前键位已经有空格和回车：不换页。
        assertEquals(KeyboardPage.NUMBERS, replayTarget(" ", InputLanguage.ENGLISH, KeyboardPage.NUMBERS, ShiftState.OFF, none).page)
        assertEquals(KeyboardPage.SYMBOLS, replayTarget("\n", InputLanguage.ENGLISH, KeyboardPage.SYMBOLS, ShiftState.OFF, none).page)

        // 汉字敲拼音首字母。
        val han = replayTarget("中", InputLanguage.CHINESE, KeyboardPage.LETTERS, ShiftState.OFF) { "zhong" }
        assertEquals("z", han.keyID)
        assertEquals(KeyboardPage.LETTERS, han.page)
    }

    @Test
    fun shareScaleStaysWithinBothLimits() {
        assertEquals(3f, shareScale(367f, 500f, 3f))
        val reduced = shareScale(367f, 8000f, 3f)!!
        assertTrue(reduced >= 1 && reduced < 3)
        assertTrue(8000 * reduced <= SHARE_SIDE_LIMIT + 1)
        assertTrue(367 * 8000 * reduced * reduced <= SHARE_PIXEL_LIMIT + 16)
        assertNotNull(shareScale(367f, 16_384f, 2.625f))
        assertNull(shareScale(367f, 16_385f, 2.625f))
        assertNotNull(shareScale(1000f, 16_000f, 2f))
        assertNull(shareScale(1000f, 16_001f, 2f))
    }
}
