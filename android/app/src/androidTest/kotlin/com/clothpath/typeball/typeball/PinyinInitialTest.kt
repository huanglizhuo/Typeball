package com.clothpath.typeball.typeball

import org.junit.Assert.assertEquals
import org.junit.Test

/** R49：拼音首字母来自系统 ICU，须在真机或模拟器上跑。 */
class PinyinInitialTest {
    private fun of(text: String) = PinyinInitial.of(text.codePointAt(0))

    @Test
    fun hanziGiveTheirPinyinInitialAndOthersNothing() {
        assertEquals('D', of("打"))
        assertEquals('H', of("好"))
        assertEquals(true, of("重") in 'A'..'Z')
        assertEquals(true, of("长") in 'A'..'Z')
        for (other in listOf("😀", "a", "，", "1")) assertEquals(null, of(other))
    }
}
