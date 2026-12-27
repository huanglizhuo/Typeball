package com.clothpath.typeball.core

import kotlin.math.max
import kotlin.math.sqrt

// 试打页的纯计算部分：重播用哪个键，分享图片缩到多大。

/** The inverse of [ChinesePunctuation]: the key that prints each mark. */
private val punctuationKeys = mapOf(
    "，" to ",", "。" to ".", "？" to "?", "！" to "!", "：" to ":", "；" to ";", "（" to "(", "）" to ")",
    "《" to "<", "》" to ">", "【" to "[", "】" to "]", "、" to "\\", "“" to "\"", "”" to "\"", "‘" to "'", "’" to "'",
    "…" to "^", "—" to "_",
)

/**
 * The physical key for one printed grapheme; the paper keeps its exact string.
 * A Han character is struck as the first letter of its pinyin, from [romanize].
 */
fun replayKey(character: String, romanize: (String) -> String?): String = when {
    character == "\n" || character == "\r\n" || character == "\r" -> FunctionKeyID.`return`
    character == " " -> FunctionKeyID.space
    character in punctuationKeys -> punctuationKeys.getValue(character)
    Character.isIdeographic(character.codePointAt(0)) -> {
        val letter = romanize(character)?.firstOrNull()?.lowercaseChar()
        // No transliterator: a stable letter, so the machine still moves and sounds.
        (letter?.takeIf { it in 'a'..'z' } ?: ('a' + character.codePointAt(0) % 26)).toString()
    }
    else -> character.lowercase()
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
