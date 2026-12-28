package com.clothpath.typeball.core

import kotlin.math.max
import kotlin.math.sqrt

// 试打页的纯计算部分：重播用哪个键，分享图片缩到多大。

/**
 * The physical key id for one printed grapheme; the paper keeps its exact string.
 * A Han character is struck as the first letter of its pinyin, from [romanize].
 */
fun replayKey(character: String, romanize: (String) -> String?): String = when {
    character == "\n" || character == "\r\n" || character == "\r" -> FunctionKeyID.`return`
    character == " " -> FunctionKeyID.space
    Character.isIdeographic(character.codePointAt(0)) -> {
        val letter = romanize(character)?.firstOrNull()?.lowercaseChar()
        // No transliterator: a stable letter, so the machine still moves and sounds.
        (letter?.takeIf { it in 'a'..'z' } ?: ('a' + character.codePointAt(0) % 26)).toString()
    }
    character.length == 1 && character[0] in 'A'..'Z' -> character.lowercase()
    else -> character
}

/** 重放一次要用的键阵与 shift；大写字母用 oneShot 键位。 */
data class ReplayTarget(
    val rows: List<KeyRow>,
    val keyID: String,
    val language: InputLanguage,
    val page: KeyboardPage,
    val shift: ShiftState,
)

/**
 * 先看当前键位能否打出 [character]，不能就按 当前语言→另一语言、字母(小写/大写)→数字→符号
 * 找第一套含有它的键位；找不到时留在当前键位打 [key] 对应的字符本身。
 */
fun replayTarget(
    character: String,
    language: InputLanguage,
    page: KeyboardPage,
    shift: ShiftState,
    romanize: (String) -> String? = { null },
): ReplayTarget {
    val keyID = replayKey(character, romanize)
    fun fits(shiftOfSet: ShiftState, rows: List<KeyRow>): Boolean {
        if (rows.flatten().none { it.id == keyID }) return false
        if (keyID.length != 1 || keyID[0] !in 'a'..'z') return true
        return when {
            character.length == 1 && character[0] in 'A'..'Z' -> shiftOfSet != ShiftState.OFF
            character.length == 1 && character[0] in 'a'..'z' -> shiftOfSet == ShiftState.OFF
            else -> true
        }
    }
    fun target(lang: InputLanguage, p: KeyboardPage, s: ShiftState) =
        ReplayTarget(KeyboardLayout.rows(p, s, lang), keyID, lang, p, s)

    val other = if (language == InputLanguage.ENGLISH) InputLanguage.CHINESE else InputLanguage.ENGLISH
    val candidates = buildList {
        add(target(language, page, shift))
        for (lang in listOf(language, other)) {
            add(target(lang, KeyboardPage.LETTERS, ShiftState.OFF))
            add(target(lang, KeyboardPage.LETTERS, ShiftState.ONE_SHOT))
            add(target(lang, KeyboardPage.NUMBERS, ShiftState.OFF))
            add(target(lang, KeyboardPage.SYMBOLS, ShiftState.OFF))
        }
    }
    return candidates.firstOrNull { fits(it.shift, it.rows) }
        ?: ReplayTarget(KeyboardLayout.rows(page, shift, language), keyID, language, page, shift)
}

/** 4 bytes a pixel: at most 64 MB for the bitmap. */
const val SHARE_PIXEL_LIMIT = 16_000_000f

/** The largest texture current devices can show in one piece. */
const val SHARE_SIDE_LIMIT = 16_384f

/**
 * Pixels per point for a shared sheet: the screen's, reduced as far as 1 to stay within both
 * limits; null if even 1 does not fit.
 */
fun shareScale(width: Float, height: Float, screenScale: Float): Float? {
    val scale = minOf(screenScale, SHARE_SIDE_LIMIT / max(width, height), sqrt(SHARE_PIXEL_LIMIT / (width * height)))
    return scale.takeIf { it >= 1 }
}
