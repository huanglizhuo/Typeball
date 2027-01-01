package com.clothpath.typeball.core

/** 逐键布局表。字母 id 恒小写，键面随 [ShiftState] 变大小写；其余单字符键的 id 与键面都是要上屏的字符。 */
object KeyboardLayout {
    private fun letters(row: String, shift: ShiftState) = row.map {
        Key(it.toString(), if (shift != ShiftState.OFF) it.uppercase() else it.toString())
    }
    private fun plain(row: String) = row.map { Key(it.toString(), it.toString()) }

    private fun bottom(switch: Key, comma: String, period: String) = listOf(
        switch,
        Key(FunctionKeyID.nextKeyboard, "切换键盘"),
        Key(FunctionKeyID.space, "space"),
        Key(FunctionKeyID.`return`, "⏎"),
        Key(comma, comma),
        Key(period, period),
    )

    private val delete = Key(FunctionKeyID.delete, "⌫")
    private val shiftSymbol = Key(FunctionKeyID.shift, "⇧")
    private val shiftCaps = Key(FunctionKeyID.shift, "⇪")
    private val separator = Key("'", "分词")
    private val backToLettersEn = Key(FunctionKeyID.letters, "ABC")
    private val backToLettersZh = Key(FunctionKeyID.letters, "返回")

    /** R28：长按字母给同槽位的数字页字符，另加中文标点页放不下的几个；按 id 查，不限字母页。
     *  R67.4：中文另有九宫格的长按数字。 */
    fun holdSymbols(language: InputLanguage = InputLanguage.ENGLISH): Map<String, String> =
        if (language == InputLanguage.CHINESE) chineseHolds else englishHolds

    private val englishHolds: Map<String, String> = buildHolds(
        listOf("1234567890", "@#\$_&-+()", "*\"':;!?"),
    )

    private val chineseHolds: Map<String, String> = buildHolds(
        listOf("1234567890", "@#\$_&-+（）", "、“”：；！？"),
    ) + mapOf("。" to "…", "_" to "—", "<" to "《", ">" to "》", "［" to "【", "］" to "】") +
        ('1'..'9').associate { NineKey.id(it) to it.toString() }

    private fun buildHolds(symbolRows: List<String>): Map<String, String> {
        val letterRows = listOf("qwertyuiop", "asdfghjkl", "zxcvbnm")
        return letterRows.flatMap { letters -> letters.map { it.toString() } }
            .zip(symbolRows.flatMap { it.map { ch -> ch.toString() } }).toMap()
    }

    /** 生成指定页面的键阵行，按槽号顺序：0…33 同旧槽位，第二排第十键在末尾槽 34（字母页没有）。
     *  R67：[nineKey] 只把中文的字母页换成九宫格（4 + 4 + 4 + 5 个键，槽 0…16，左列不占槽）。 */
    fun rows(
        page: KeyboardPage,
        shift: ShiftState = ShiftState.OFF,
        language: InputLanguage = InputLanguage.ENGLISH,
        composing: Boolean = false,
        nineKey: Boolean = false,
    ): List<KeyRow> {
        val chinese = language == InputLanguage.CHINESE
        return when (page) {
            KeyboardPage.LETTERS -> {
                if (chinese && nineKey) return nineRows(composing)
                val shiftKey = if (chinese && composing) separator else if (shift == ShiftState.LOCKED) shiftCaps else shiftSymbol
                listOf(
                    letters("qwertyuiop", shift),
                    letters("asdfghjkl", shift),
                    listOf(shiftKey) + letters("zxcvbnm", shift) + delete,
                    if (chinese) bottom(Key(FunctionKeyID.numbers, "?123"), "，", "。")
                    else bottom(Key(FunctionKeyID.numbers, "?123"), ",", "."),
                )
            }
            KeyboardPage.NUMBERS -> {
                val second = plain(if (chinese) "@#\$_&-+（）/" else "@#\$_&-+()/")
                val row3 = plain(if (chinese) "、“”：；！？" else "*\"':;!?")
                listOf(
                    plain("1234567890"),
                    second.take(9),
                    listOf(Key(FunctionKeyID.symbols, "=\\<")) + row3 + delete,
                    bottom(if (chinese) backToLettersZh else backToLettersEn, ",", ".") + second[9],
                )
            }
            KeyboardPage.SYMBOLS -> {
                val second = plain(if (chinese) "£¢€¥^°=「」\\" else "£¢€¥^°={}\\")
                val row3 = plain(if (chinese) "%‘’™✓［］" else "%©®™✓[]")
                val first = if (chinese) "~`|•√π÷×*§" else "~`|•√π÷×§∆"
                listOf(
                    plain(first),
                    second.take(9),
                    listOf(Key(FunctionKeyID.numbers, "?123")) + row3 + delete,
                    bottom(if (chinese) backToLettersZh else backToLettersEn, "<", ">") + second[9],
                )
            }
        }
    }

    /** R67.2：九宫格。'1' 组词时是分词键。 */
    private fun nineRows(composing: Boolean): List<KeyRow> = listOf(
        listOf(Key(NineKey.id('1'), if (composing) "分词" else "@#"), Key(NineKey.id('2'), "ABC"), Key(NineKey.id('3'), "DEF"), delete),
        listOf(Key(NineKey.id('4'), "GHI"), Key(NineKey.id('5'), "JKL"), Key(NineKey.id('6'), "MNO"), Key(FunctionKeyID.clear, "重输")),
        listOf(Key(NineKey.id('7'), "PQRS"), Key(NineKey.id('8'), "TUV"), Key(NineKey.id('9'), "WXYZ"), Key("0", "0")),
        listOf(
            Key(FunctionKeyID.symbols, "符"), Key(FunctionKeyID.numbers, "123"),
            Key(FunctionKeyID.space, "space"), Key(FunctionKeyID.nextKeyboard, "切换键盘"), Key(FunctionKeyID.`return`, "⏎"),
        ),
    )

    /** 能由按键上屏的单字符 id：中英文所有页的单字符 id ∪ 中英文长按字符 ∪ 分词键 `'`。 */
    val printableIDs: Set<String> by lazy {
        val fromRows = InputLanguage.entries.flatMap { language ->
            KeyboardPage.entries.flatMap { page ->
                listOf(ShiftState.OFF, ShiftState.ONE_SHOT).flatMap { shift ->
                    listOf(false, true).flatMap { composing ->
                        rows(page, shift, language, composing).flatten()
                    }
                }
            }.map { it.id }.filter { it.length == 1 }
        }
        (fromRows + englishHolds.values + chineseHolds.values + "'").toSet()
    }
}
