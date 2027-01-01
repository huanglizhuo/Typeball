package com.clothpath.typeball.core

/** 可更换的字球。rawValue 也是素材名：typeball-<rawValue>.bin / typeball-<rawValue>-occlusion.png。 */
enum class TypeWheel(val rawValue: String, private val lines: List<String>, val home: String) {
    LETTERS("letters", listOf("1234RETYZUQW56", "7890FGHIJPOX,.", "?!#@VALKMNBCDS"), "T"),
    LOWERCASE("lowercase", listOf("1234retyzuqw56", "7890fghijpox,.", "?!#@valkmnbcds"), "t"),
    NUMBERS("numbers", listOf("1234567890@#\$_", "&-+()/*\"':;!?,", ".、“”1234567890"), "5"),
    SYMBOLS("symbols", listOf("~`|•√π÷×§∆£¢€¥", "^°={}\\%©®™✓[]<", ">*「」‘’~`|•√π÷×"), "%"),
    /** R67.7 九宫格专用球，仅 Android：同组字母挨着它的数字，标点、数字、隔音符都不用换球。 */
    NINE_KEY("nine-key", listOf(",.?!1abc2def3'", "ghi40jkl5mno6、", "pqrs7tuv8wxyz9"), "k"),
    ;

    /** 三圈各 14 个字模，从上到下。重复的字填满空位，查找取第一个。 */
    val bands: List<List<String>> = lines.map { line -> line.map { it.toString() } }
}
