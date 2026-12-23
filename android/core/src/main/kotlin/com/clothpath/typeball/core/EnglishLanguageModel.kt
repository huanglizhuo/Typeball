package com.clothpath.typeball.core

/**
 * Read-only access to english.sqlite. Each row lists its columns as String (TEXT), Number
 * (INTEGER and REAL, at full double precision) or null. An implementation should return an
 * empty list when a statement fails.
 */
fun interface SqliteStore {
    fun query(sql: String, parameters: List<String>): List<List<Any?>>
}

/**
 * A read-only projection of KenLM's ARPA triples (history, word, log10 probability)
 * and backoff weights.
 */
class EnglishLanguageModel(private val store: SqliteStore) {
    private fun words(sql: String, parameters: List<String> = emptyList()) =
        store.query(sql, parameters).map { it[0] as String }

    private fun number(sql: String, parameters: List<String> = emptyList()): Double? =
        (store.query(sql, parameters).firstOrNull()?.get(0) as Number?)?.toDouble()

    val vocabularyCount: Int get() = number("SELECT count(*) FROM grams WHERE ctx=''")?.toInt() ?: 0
    val vocabulary: List<String> get() = words("SELECT word FROM grams WHERE ctx=''")

    fun ranked(history: List<String>, prefix: String, limit: Int): List<String> {
        val contexts = history.indices.map { history.drop(it).joinToString(" ") } + ""
        if (prefix.isEmpty()) {
            val last = history.lastOrNull() ?: return emptyList()
            if (store.query("SELECT 1 FROM grams WHERE ctx='' AND word=?", listOf(last)).isEmpty()) return emptyList()
        }
        val ranked = ArrayList<Pair<String, Double>>()
        val skipped = ArrayList<String>()
        var penalty = 0.0
        for (context in contexts) {
            // Higher-order entries replace lower-order entries, even when their probability is lower.
            val bindings = arrayListOf(context)
            val predicates = arrayListOf("g.ctx=?")
            if (prefix.isNotEmpty()) {
                predicates.add("g.word>? AND g.word<?")
                bindings.add(prefix)
                bindings.add("$prefix{")
            }
            for (previous in skipped) {
                predicates.add("NOT EXISTS (SELECT 1 FROM grams h WHERE h.ctx=? AND h.word=g.word)")
                bindings.add(previous)
            }
            val index = if (prefix.isEmpty()) "INDEXED BY best" else "INDEXED BY sqlite_autoindex_grams_1"
            val sql = "SELECT word,prob FROM grams AS g " + index + " WHERE " + predicates.joinToString(" AND ") +
                " ORDER BY prob DESC,word LIMIT " + limit
            ranked += store.query(sql, bindings).map { (it[0] as String) to (it[1] as Number).toDouble() + penalty }
            // For an empty prefix, prefer actually observed continuations of the longest
            // history before filling empty slots by backing off.
            if (prefix.isEmpty() && ranked.size >= limit) return ranked.take(limit).map { it.first }
            if (context.isNotEmpty()) {
                skipped.add(context)
                penalty += number("SELECT weight FROM backoff WHERE ctx=?", listOf(context)) ?: 0.0
            }
        }
        return ranked.sortedWith(byScore).take(limit).map { it.first }
    }

    fun logFrequency(word: String): Double? = number("SELECT prob FROM grams WHERE ctx='' AND word=?", listOf(word))

    /** 以 [letters] 开头、比它长的最常见的纯字母词。 */
    fun completion(letters: String, atLeast: Double): String? = store.query(
        "SELECT word,prob FROM grams WHERE ctx='' AND word>? AND word<? ORDER BY prob DESC,word LIMIT 4",
        listOf(letters, "$letters{"),
    ).map { (it[0] as String) to (it[1] as Number).toDouble() }
        .firstOrNull { (word, probability) -> probability >= atLeast && word.all { it.isLetter() } }?.first

    fun logProbability(word: String, history: List<String>): Double {
        var penalty = 0.0
        for (i in history.indices) {
            val context = history.drop(i).joinToString(" ")
            number("SELECT prob FROM grams WHERE ctx=? AND word=?", listOf(context, word))?.let { return it + penalty }
            penalty += number("SELECT weight FROM backoff WHERE ctx=?", listOf(context)) ?: 0.0
        }
        return penalty + (logFrequency(word) ?: -12.0)
    }

    fun nearMatches(prefix: String): List<String> {
        val letters = prefix.graphemes()
        if (letters.size > 32) return emptyList()
        val signatures = linkedSetOf(prefix)
        for (i in letters.indices) signatures.add(letters.filterIndexed { index, _ -> index != i }.joinToString(""))
        val slots = signatures.joinToString(",") { "?" }
        // Drive the join from the few matching delete signatures. Starting at the
        // frequency index would scan the entire vocabulary for each typo.
        return words(
            "SELECT DISTINCT e.word,g.prob FROM edits e CROSS JOIN grams g ON g.ctx='' AND g.word=e.word " +
                "WHERE e.signature IN ($slots) ORDER BY g.prob DESC,e.word",
            signatures.toList(),
        )
    }
}

/** Higher score first, then alphabetical. */
internal val byScore = Comparator<Pair<String, Double>> { a, b ->
    if (a.second == b.second) a.first.compareTo(b.first) else b.second.compareTo(a.second)
}
