package com.clothpath.typeball.core

/**
 * R69 九宫格：把打的键对回首选的读音，只做文字处理。librime 的预编辑是已转换的字加按原样打的键，
 * 注释是首选的完整拼音（字典的写法，音节间空格）。结果里每个键恰好一个字母，' 原样保留。
 */
internal object PinyinReading {
    /** 声母简拼；其余的单个字母也算简拼。 */
    private val initials = listOf("zh", "ch", "sh")

    /** 最长的音节有六个字母。 */
    private const val LONGEST = 6

    /** 预编辑拆成已转换的头（到最后一个非 ASCII 字符）和去掉空格的尾巴。 */
    fun split(preedit: String): Pair<String, String> {
        val head = preedit.substring(0, preedit.indexOfLast { it.code >= 128 } + 1)
        return head to preedit.substring(head.length).replace(" ", "")
    }

    /** [typed] 是打的键：对得上注释的部分照注释，其余贪心。 */
    fun reading(typed: String, comment: String): String =
        align(typed, comment.split(' ').filter { it.isNotEmpty() }) ?: greedy(typed)

    /** 最长的对得上的音节，否则该键自己的字母（数字取组内第一个）。 */
    fun greedy(typed: String): String {
        val pieces = ArrayList<String>()
        var at = 0
        while (at < typed.length) {
            if (typed[at] == '\'') {
                pieces.add("'")
                at++
                continue
            }
            val piece = longest(typed.substring(at)) ?: typed[at].letter().toString()
            pieces.add(piece)
            at += piece.length
        }
        return join(pieces)
    }

    /** 音节开头的字母：i、u、v 开头没有音节，锁了就没有候选。 */
    private val starting = EnglishMix.syllables.map { it.first() }.toSet()

    /** 这串数字能锁定的读法：数字前缀对得上的音节（长的在前），再是该键一组里能开头的字母；[shown] 排第一。 */
    fun readings(run: String, shown: String?): List<String> {
        val group = run.firstOrNull()?.let { NineKey.groups[it] }.orEmpty().filter { it in starting }
        val matched = (EnglishMix.syllables + initials)
            .filter { it.length > 1 && it.length <= run.length && matches(it, run.substring(0, it.length)) }
        val first = shown?.takeIf { it.isNotEmpty() && (it.length > 1 || it.first() in starting) }
        return (listOfNotNull(first) + matched.sortedByDescending { it.length }.map(::spelling)
            + group.map { it.toString() }).distinct()
    }

    /**
     * 注释的音节逐个对上打的键：整个音节、单字母或 zh ch sh 简拼，或到输入（或 '）末尾的半个音节。
     * 注释用完以后还有键就贪心；第一个音节就对不上则整体贪心（模糊音的首选是词典写法）。
     */
    private fun align(typed: String, syllables: List<String>): String? {
        fun go(from: Int, at: Int): String? { // 打到第 from 个键，对到第 at 个音节
            if (from == typed.length) return ""
            if (typed[from] == '\'') return go(from + 1, at)?.let { "'$it" }
            if (at == syllables.size) return greedy(typed.substring(from))
            val syllable = syllables[at]
            for (k in minOf(syllable.length, typed.length - from) downTo 1) {
                val end = from + k
                val part = syllable.substring(0, k)
                val whole = k == syllable.length || k == 1 || part in initials || end == typed.length || typed[end] == '\''
                if (!whole || !matches(part, typed.substring(from, end))) continue
                val rest = if (end < typed.length && typed[end] == '\'') go(end + 1, at + 1)?.let { "'$it" } else go(end, at + 1)
                if (rest != null) return spelling(part) + (if (rest.isEmpty() || rest.startsWith('\'')) "" else " ") + rest
            }
            return null
        }
        return go(0, 0)
    }

    /** 以 [keys] 开头的最长的音节，同长取先列出的。 */
    private fun longest(keys: String): String? {
        for (length in minOf(LONGEST, keys.length) downTo 1) {
            EnglishMix.syllables.firstOrNull { it.length == length && matches(it, keys.substring(0, length)) }
                ?.let { return it }
        }
        return null
    }

    /** 打的字母就是它自己，打的数字是它那一组。 */
    private fun matches(letters: String, keys: String): Boolean = letters.length == keys.length &&
        letters.indices.all { keys[it] == letters[it] || letters[it] in NineKey.groups[keys[it]].orEmpty() }

    private fun Char.letter() = NineKey.groups[this]?.first() ?: this

    /** 注释把 nüe、lüe 写作 nve、lve；候选栏显示 nue、lue，它们也是全键盘的拼法。 */
    private fun spelling(syllable: String) = when (syllable) {
        "nve" -> "nue"
        "lve" -> "lue"
        else -> syllable
    }

    /** 音节之间空一格，' 紧贴前后。 */
    private fun join(pieces: List<String>): String = buildString {
        for (piece in pieces) {
            if (piece != "'" && isNotEmpty() && !endsWith('\'')) append(' ')
            append(piece)
        }
    }
}
