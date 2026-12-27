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
    fun chinesePunctuationMapsBackToItsKey() {
        var marks = 0
        for (id in KeyboardPage.entries.flatMap { KeyboardLayout.rows(it).flatten() }.map { it.id }) {
            if (id.length != 1) continue
            // Both directions of the paired quotes.
            for (context in listOf(null, "“‘")) {
                val printed = ChinesePunctuation.convert(id, context)
                if (printed == id) continue
                // 省略号、破折号一次打两个字，回放时逐字敲同一个键。
                val key = replayKey(printed.take(1), none)
                assertTrue("$printed → $key", key in KeyboardLayout.printableIDs)
                assertEquals(printed, ChinesePunctuation.convert(key, context))
                marks++
            }
        }
        assertTrue(marks > 20)
    }

    @Test
    fun everythingElseIsAsBefore() {
        assertEquals(FunctionKeyID.`return`, replayKey("\n", none))
        assertEquals(FunctionKeyID.`return`, replayKey("\r\n", none))
        assertEquals(FunctionKeyID.space, replayKey(" ", none))
        for (character in listOf("a", "X", "0", ".", ",", "?", "'", "\"", "é", "€", "😀", "　")) {
            assertEquals(character.lowercase(), replayKey(character, none))
        }
        assertEquals("'", replayKey("‘", none))
        assertEquals("'", replayKey("’", none))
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
