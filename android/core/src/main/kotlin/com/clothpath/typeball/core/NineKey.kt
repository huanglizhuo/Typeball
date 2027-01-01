package com.clothpath.typeball.core

/** R69 九宫格的键。键 id 不是单个字符，长按打出的数字才不会和点按混淆。 */
object NineKey {
    val groups = mapOf(
        '2' to "abc", '3' to "def", '4' to "ghi", '5' to "jkl",
        '6' to "mno", '7' to "pqrs", '8' to "tuv", '9' to "wxyz",
    )

    /** '1'…'9' 的键 id；'1' 是符号 / 分词键。 */
    fun id(digit: Char) = "nine$digit"

    fun digit(id: String): Char? = id.removePrefix("nine").singleOrNull()?.takeIf { id.length == 5 && it in '1'..'9' }
}
