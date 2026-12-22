package com.clothpath.typeball.core

import java.text.BreakIterator

// Swift's Character is a grapheme cluster; these give Kotlin the same counting and predicates.

fun String.graphemes(): List<String> {
    val breaks = BreakIterator.getCharacterInstance().also { it.setText(this) }
    val output = ArrayList<String>()
    var start = breaks.first()
    var end = breaks.next()
    while (end != BreakIterator.DONE) {
        output.add(substring(start, end))
        start = end
        end = breaks.next()
    }
    return output
}

fun String.graphemeCount(): Int = graphemes().size

/** Index where the last [count] graphemes start. Walks from the end only. */
private fun String.suffixStart(count: Int): Int {
    if (count <= 0) return length
    val breaks = BreakIterator.getCharacterInstance().also { it.setText(this) }
    var index = breaks.last()
    repeat(count) {
        val previous = breaks.previous()
        if (previous == BreakIterator.DONE) return 0
        index = previous
    }
    return index
}

fun String.suffixGraphemes(count: Int): String = substring(suffixStart(count))

fun String.dropLastGraphemes(count: Int): String = substring(0, suffixStart(count))

fun String.lastGrapheme(): String? = if (isEmpty()) null else suffixGraphemes(1)

fun String.firstGrapheme(): String? {
    if (isEmpty()) return null
    val breaks = BreakIterator.getCharacterInstance().also { it.setText(this) }
    breaks.first()
    return substring(0, breaks.next())
}

// Predicates on one non-empty grapheme.

internal val String.isLetter get() = Character.isAlphabetic(codePointAt(0))

internal val String.isNumber: Boolean
    get() {
        val type = Character.getType(codePointAt(0)).toByte()
        return type == Character.DECIMAL_DIGIT_NUMBER || type == Character.LETTER_NUMBER || type == Character.OTHER_NUMBER
    }

internal val String.isNewline: Boolean
    get() = codePointAt(0).let { it in 0x0A..0x0D || it == 0x85 || it == 0x2028 || it == 0x2029 }

internal val String.isWhitespace: Boolean
    get() = codePointAt(0).let { Character.isSpaceChar(it) || it in 0x09..0x0D || it == 0x85 }

internal val String.isASCII get() = all { it.code < 128 }

internal val String.isUppercase get() = this == uppercase() && this != lowercase()

internal val String.isLowercase get() = this == lowercase() && this != uppercase()

/** Number of leading graphemes the two strings share. */
internal fun commonPrefixCount(a: String, b: String): Int =
    a.graphemes().zip(b.graphemes()).takeWhile { it.first == it.second }.size
