package com.clothpath.typeball.core

class SpaceShortcut {
    private var last: Pair<String, Double>? = null

    fun reset() {
        last = null
    }

    fun shouldInsertPeriod(before: String?, at: Double, type: KeyboardType): Boolean {
        val previousPress = last
        last = before?.let { "$it " to at }
        if (type != KeyboardType.DEFAULT && type != KeyboardType.ASCII_CAPABLE && type != KeyboardType.TWITTER) return false
        if (before == null || previousPress == null || before != previousPress.first ||
            at - previousPress.second >= 0.45 || before.lastGrapheme() != " ") return false
        val previous = before.dropLastGraphemes(1).lastGrapheme() ?: return false
        return previous.isLetter || previous.isNumber
    }
}

fun CandidateItem.sharedPrefixLength(context: String): Int =
    commonPrefixCount(context.suffixGraphemes(deleteCount), insertText)

/** R29: words selected when the finger is [left] points past ⌫'s left edge and its 8 pt tolerance. */
fun deleteSlideWords(left: Float): Int = if (left <= 0) 0 else 1 + (left / 24).toInt()
