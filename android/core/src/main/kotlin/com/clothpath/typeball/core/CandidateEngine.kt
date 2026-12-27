package com.clothpath.typeball.core

import kotlin.math.hypot

/** Offline English completion, correction and next-word prediction. Not thread-safe. */
class CandidateEngine private constructor(
    private val model: EnglishLanguageModel?,
    private val fallback: List<String>,
    private val nextWords: Map<String, List<String>>,
    private val mix: EnglishMix,
) {
    /**
     * [store] is english.sqlite, or null when it cannot be opened; [wordlist] (the text of
     * wordlist.txt, one word per line by frequency) is then used instead. [mixed] is the
     * text of mixed-words.txt (R31).
     */
    constructor(store: SqliteStore?, wordlist: String? = null, mixed: String = "") : this(
        store?.let { EnglishLanguageModel(it) },
        unique(
            wordlist?.takeIf { store == null }?.split("\n")?.map { it.trim().lowercase() }?.filter { it.isNotEmpty() }
                .orEmpty(),
        ).ifEmpty { fallbackWords },
        defaultNextWords,
        EnglishMix(mixed),
    )

    /** 测试用：注入确定词表。 */
    constructor(words: List<String>, nextWords: Map<String, List<String>> = emptyMap()) :
        this(null, unique(words.map { it.lowercase() }), nextWords, EnglishMix())

    val words: List<String> get() = model?.vocabulary ?: fallback
    val vocabularyCount: Int get() = model?.vocabularyCount ?: fallback.size

    fun candidates(contextBefore: String?, nearbyKeys: Map<Int, String> = emptyMap()): List<CandidateItem> {
        val context = contextBefore ?: return emptyList()
        val last = context.lastGrapheme() ?: return emptyList()
        if (last.isNewline) return emptyList()
        val prefix = currentWord(context) ?: ""
        if (prefix.isEmpty() && !last.isWhitespace) return emptyList()
        val before = context.dropLast(prefix.length).suffixGraphemes(160)
        val history = history(before)
        val normalized = prefix.lowercase().replace('’', '\'')
        val model = model
        if (model == null) {
            return if (prefix.isEmpty()) nextWordItems(before) else completionItems(prefix, nearbyKeys)
        }
        val words = model.ranked(history, normalized, maxCompletionCount)
        if (prefix.isEmpty()) {
            return words.map { val display = englishCase(it); CandidateItem(display, 0, "$display ") }
        }
        val length = prefix.graphemeCount()
        if (length < minCorrectionPrefixLength || length > 32 ||
            (model.logFrequency(normalized) != null && nearbyKeys.isEmpty())
        ) {
            return words.map { item(it, prefix) }
        }
        val ranked = model.nearMatches(normalized)
            .filter { !it.startsWith(normalized) && isOneEditAway(normalized, it) }
            .take(40)
            .map { it to model.logProbability(it, history) + touchBonus(normalized, it, nearbyKeys) }
            .sortedWith(byScore)
        var proposals = words
        val best = words.firstOrNull()
        if (best != null) {
            val correction = ranked.firstOrNull()
            if (correction != null && correction.second > model.logProbability(best, history) + 1.5) {
                proposals = listOf(correction.first, best)
            }
        } else {
            proposals = ranked.take(maxCompletionCount).map { it.first }
        }
        return proposals.map { item(it, prefix) }
    }

    // R30 and R31 only read, so the main thread may call these while a prediction runs.

    /** 一次编辑以内得分最高的词和它领先第二名多少；词认识、或没有候选时为 null。 */
    private fun proposal(word: String, history: List<String>, nearbyKeys: Map<Int, String>): Triple<String, Double, Double>? {
        val model = model ?: return null
        val typed = word.lowercase().replace('’', '\'')
        if (model.logFrequency(typed) != null || mix.spelling(typed) != null) return null
        val ranked = model.nearMatches(typed).filter { isOneEditAway(typed, it) }.take(40)
            .map { it to model.logProbability(it, history) + touchBonus(typed, it, nearbyKeys) }
            .sortedWith(byScore)
        val best = ranked.firstOrNull() ?: return null
        // 绝对界限不让前文的回退惩罚压低：和单看词频时取高者。
        val alone = (model.logFrequency(best.first) ?: -12.0) + touchBonus(typed, best.first, nearbyKeys)
        val lead = if (ranked.size > 1) best.second - ranked[1].second else Double.POSITIVE_INFINITY
        return Triple(best.first, maxOf(best.second, alone), lead)
    }

    /** 按空格会换成的词（大小写已按原词），连同要换掉几个字符；没把握时为 null。 */
    fun correction(
        before: String?,
        after: String?,
        nearbyKeys: Map<Int, String> = emptyMap(),
        keeping: List<String> = emptyList(),
    ): CandidateItem? {
        if (before == null) return null
        val word = correctableWord(before, after) ?: return null
        // R37 撤销过纠正的词哪里都不再改。
        if (word.lowercase() in keeping) return null
        val history = history(before.dropLast(word.length).suffixGraphemes(160))
        val (best, score, lead) = proposal(word, history, nearbyKeys) ?: return null
        if (score < CORRECTION_MIN_SCORE || lead < CORRECTION_MARGIN) return null
        return item(best, word)
    }

    /** R31 这串拼音可以同时给出的英文词。 */
    fun englishOffers(letters: String): EnglishMix.Offers = mix.offers(letters, model)

    private fun nextWordItems(body: String): List<CandidateItem> {
        val lastWord = body.graphemes().joinToString("") { if (it.isNewline) " " else it }
            .split(' ').lastOrNull { it.isNotEmpty() }?.lowercase() ?: return emptyList()
        return nextWords[lastWord].orEmpty().take(maxNextWordCount).map { CandidateItem(it, 0, "$it ") }
    }

    private fun completionItems(prefix: String, nearbyKeys: Map<Int, String>): List<CandidateItem> {
        val lowercased = prefix.lowercase()
        val completions = words.filter { it != lowercased && it.startsWith(lowercased) }
        if (completions.isNotEmpty()) return completions.take(maxCompletionCount).map { item(it, prefix) }
        if (prefix.graphemeCount() < minCorrectionPrefixLength) return emptyList()
        // sortedByDescending is stable, so equal bonuses keep frequency order.
        return words.filter { isOneEditAway(lowercased, it) }
            .sortedByDescending { touchBonus(lowercased, it, nearbyKeys) }
            .take(maxCompletionCount).map { item(it, prefix) }
    }

    private fun item(word: String, prefix: String): CandidateItem {
        var display = englishCase(word)
        val first = prefix.firstGrapheme()
        if (prefix.graphemeCount() > 1 && prefix == prefix.uppercase()) {
            display = word.uppercase()
        } else if (first != null && first.isUppercase) {
            val head = word.firstGrapheme().orEmpty()
            display = head.uppercase() + word.substring(head.length)
        }
        return CandidateItem(display, prefix.graphemeCount(), display)
    }

    companion object {
        const val maxCompletionCount = 2
        const val maxNextWordCount = 2
        const val minCorrectionPrefixLength = 3

        private fun isIdeographic(grapheme: String) = Character.isIdeographic(grapheme.codePointAt(0))

        /** 光标前的当前词片段（只收非汉字字母，无则 null）。 */
        fun currentWord(contextBefore: String?): String? {
            val context = contextBefore ?: return null
            val last = context.lastGrapheme() ?: return null
            if (!((last.isLetter && !isIdeographic(last)) || last == "'" || last == "’")) return null
            val fragment = context.suffixGraphemes(128).graphemes()
                .takeLastWhile { (it.isLetter && !isIdeographic(it)) || it == "'" || it == "’" }
            return if (fragment.any { it.isLetter && !isIdeographic(it) }) fragment.joinToString("") else null
        }

        /** 「有把握」的界限，两个平台相同（随向量下发）。分数是 log10 概率加触点加分。 */
        const val CORRECTION_MIN_SCORE = -4.5
        const val CORRECTION_MARGIN = 1.2

        private fun history(before: String): List<String> = before.graphemes()
            .takeLastWhile { (it.isLetter && !isIdeographic(it)) || it == "'" || it == "’" || it == " " || it == "\t" }
            .joinToString("")
            .lowercase().replace('’', '\'').split(Regex("[ \t\\u00A0]+"))
            .filter { it.isNotEmpty() }.takeLast(2)

        /** 按空格时可以纠的词；null = 这个位置的词不能动。输入框类型由调用方判断。 */
        internal fun correctableWord(before: String, after: String?): String? {
            val word = currentWord(before) ?: return null
            if (word.length !in 3..32 || !word.first().isLetter() || !word.last().isLetter() ||
                word.drop(1).any { it.isUpperCase() }
            ) return null
            val next = after?.firstGrapheme()
            if (next != null && (next.isNumber || (next.isLetter && !isIdeographic(next)))) return null
            val start = before.dropLast(word.length)
            // 紧挨着数字、点、斜杠、@ 等的不是单独的词；汉字边界允许。
            val previous = start.lastGrapheme()
            if (previous != null && !previous.isWhitespace && !(previous in "([{\"“‘") && !isIdeographic(previous)) return null
            if (word.first().isUpperCase() &&
                !AutoCapitalize.shouldCapitalize(start, AutocapitalizationType.SENTENCES)
            ) return null
            return word
        }

        /** R30.5 让按空格会用的词出现在候选里；返回它的下标。 */
        fun showing(correction: CandidateItem?, items: List<CandidateItem>): Pair<List<CandidateItem>, Int?> {
            if (correction == null) return items to null
            val index = items.indexOfFirst { it.word == correction.word }
            return if (index >= 0) items to index else (listOf(correction) + items.drop(1)) to 0
        }

        /** 把候选应用到文本：先删前缀再插入。 */
        fun apply(item: CandidateItem, to: String): String = to.dropLastGraphemes(item.deleteCount) + item.insertText

        private fun unique(words: List<String>) = words.distinct()

        private fun englishCase(word: String) =
            if (word == "i" || word.startsWith("i'")) "I" + word.substring(1) else word

        // Coordinates use the stagger of an English QWERTY board. Actual edge
        // contacts add stronger evidence than adjacency alone, in log10 units.
        private val keyCenters: Map<String, Pair<Double, Double>> =
            listOf("qwertyuiop", "asdfghjkl", "zxcvbnm").flatMapIndexed { row, letters ->
                letters.mapIndexed { column, key ->
                    key.toString() to (column + doubleArrayOf(0.0, 0.45, 1.25)[row] to row.toDouble())
                }
            }.toMap()

        private fun touchBonus(typed: String, proposed: String, contacts: Map<Int, String>): Double {
            val a = typed.graphemes()
            val b = proposed.graphemes()
            if (a.size != b.size) return 0.0
            val index = a.indices.singleOrNull { a[it] != b[it] } ?: return 0.0
            val from = keyCenters[a[index]] ?: return 0.0
            val to = keyCenters[b[index]] ?: return 0.0
            if (hypot(from.first - to.first, from.second - to.second) > 1.43) return 0.0
            return if (contacts[index] == b[index]) 2.2 else 0.65
        }

        /** 编辑距离是否恰为 1（插入/删除/替换/相邻换位一次）。 */
        private fun isOneEditAway(typed: String, word: String): Boolean {
            val a = typed.graphemes()
            val b = word.graphemes()
            if (a == b) return false
            if (a.size == b.size) {
                val i = a.indices.first { a[it] != b[it] }
                if (i + 1 < a.size && a[i] == b[i + 1] && a[i + 1] == b[i] &&
                    a.subList(i + 2, a.size) == b.subList(i + 2, b.size)) return true
            }
            if (kotlin.math.abs(a.size - b.size) > 1) return false
            var i = 0
            var j = 0
            var edits = 0
            while (i < a.size && j < b.size) {
                if (a[i] == b[j]) {
                    i++; j++
                    continue
                }
                if (++edits > 1) return false
                when {
                    a.size == b.size -> { i++; j++ }
                    a.size < b.size -> j++
                    else -> i++
                }
            }
            return edits + (a.size - i) + (b.size - j) <= 1
        }

        /** 空格后的高频下一词。 */
        val defaultNextWords: Map<String, List<String>> = mapOf(
            "my" to listOf("pocket", "typewriter", "own"),
            "a" to listOf("typewriter", "pocket"),
            "the" to listOf("typewriter", "pocket"),
            "an" to listOf("English", "input"),
            "in" to listOf("my", "the"),
            "is" to listOf("a", "the"),
            "it" to listOf("is", "was"),
            "to" to listOf("type", "the"),
            "type" to listOf("my", "this"),
        )

        /** 词表资源缺失时的保底词表。 */
        val fallbackWords = listOf(
            "the", "of", "and", "to", "in", "is", "it", "my", "type", "typewriter",
            "pocket", "word", "world", "hello", "you", "for", "with", "this", "that",
        )
    }
}
