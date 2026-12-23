package com.clothpath.typeball.core

/** 逐键布局表。字母页键面铭文恒为大写，输出大小写由 KeyboardInputEngine 决定。 */
object KeyboardLayout {
    private fun letters(row: String) = row.map { Key(it.toString(), it.uppercase()) }
    private fun plain(vararg keys: String) = keys.map { Key(it, it) }

    private fun bottom(switch: Key) = listOf(
        switch,
        Key(FunctionKeyID.nextKeyboard, "切换键盘"),
        Key(FunctionKeyID.space, "space"),
        Key(FunctionKeyID.`return`, "⏎"),
        // R26: in slot order; they stand on either side of the space bar.
        Key(",", ","),
        Key(".", "."),
    )

    private val delete = Key(FunctionKeyID.delete, "⌫")

    /** R28: what holding a letter gives: the character in the same slot on the 123 page. */
    val holdSymbols: Map<String, String> by lazy {
        fun characters(page: KeyboardPage) = rows(page).take(3).map { row -> row.map { it.id }.filter { it.length == 1 } }
        characters(KeyboardPage.LETTERS).zip(characters(KeyboardPage.NUMBERS))
            .flatMap { (letters, symbols) -> letters.zip(symbols) }.toMap()
    }

    /** 生成指定页面的键阵行。shiftLocked 时 shift 键铭文换为 ⇪。 */
    fun rows(page: KeyboardPage, shiftLocked: Boolean = false): List<KeyRow> = when (page) {
        KeyboardPage.LETTERS -> listOf(
            letters("qwertyuiop"),
            letters("asdfghjkl"),
            listOf(Key(FunctionKeyID.shift, if (shiftLocked) "⇪" else "⇧")) + letters("zxcvbnm") + delete,
            bottom(Key(FunctionKeyID.numbers, "123")),
        )
        KeyboardPage.NUMBERS -> listOf(
            plain("1", "2", "3", "4", "5", "6", "7", "8", "9", "0"),
            plain("-", "/", ":", ";", "(", ")", "$", "@", "\""),
            listOf(Key(FunctionKeyID.symbols, "#+=")) + plain(".", ",", "&", "?", "!", "'", "’") + delete,
            bottom(Key(FunctionKeyID.letters, "ABC")),
        )
        KeyboardPage.SYMBOLS -> listOf(
            plain("[", "]", "{", "}", "#", "%", "^", "*", "+", "="),
            plain("_", "\\", "|", "~", "<", ">", "€", "£", "¥"),
            listOf(Key(FunctionKeyID.numbers, "123")) + plain("·", ".", ",", "?", "!", "'", "’") + delete,
            bottom(Key(FunctionKeyID.letters, "ABC")),
        )
    }

    internal val printableIDs: Set<String> =
        KeyboardPage.entries.flatMap { rows(it).flatten() }.map { it.id }.filter { it.length == 1 }.toSet()
}
