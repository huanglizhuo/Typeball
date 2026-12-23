package com.clothpath.typeball.core

/** 键盘输入语言。[rawValue] is the stored preference value. */
enum class InputLanguage(val rawValue: String) {
    ENGLISH("en"), CHINESE("zh-Hans");

    companion object {
        operator fun invoke(rawValue: String?): InputLanguage? = entries.find { it.rawValue == rawValue }

        /** 没选过语言时的默认值，只看系统首选语言：简体中文 → 中文，其他 → 英文（词库只有简体）。 */
        fun preferred(tags: List<String>): InputLanguage {
            val parts = tags.firstOrNull().orEmpty().lowercase().split('-', '_')
            val simplified = parts[0] == "zh" &&
                ("hans" in parts || parts.none { it in setOf("hant", "tw", "hk", "mo") })
            return if (simplified) CHINESE else ENGLISH
        }
    }
}

enum class KeyboardTheme(val rawValue: String) {
    SYSTEM("system"), LIGHT("light"), DARK("dark");

    companion object {
        operator fun invoke(rawValue: String?): KeyboardTheme? = entries.find { it.rawValue == rawValue }
    }
}

/** 键盘页面：字母 / 数字(123) / 符号(#+=)。 */
enum class KeyboardPage { LETTERS, NUMBERS, SYMBOLS }

/** Shift 状态：关闭 / 只影响下一字母 / 锁定（双击）。 */
enum class ShiftState { OFF, ONE_SHOT, LOCKED }

/** UIKeyboardType, as far as the typing rules care. */
enum class KeyboardType {
    DEFAULT, ASCII_CAPABLE, NUMBERS_AND_PUNCTUATION, URL, NUMBER_PAD, PHONE_PAD, NAME_PHONE_PAD,
    EMAIL_ADDRESS, DECIMAL_PAD, TWITTER, WEB_SEARCH, ASCII_CAPABLE_NUMBER_PAD;

    val prefersNumbers: Boolean
        get() = this == NUMBER_PAD || this == DECIMAL_PAD || this == NUMBERS_AND_PUNCTUATION ||
            this == ASCII_CAPABLE_NUMBER_PAD || this == PHONE_PAD || this == NAME_PHONE_PAD

    /** 网址、邮箱框的快捷输入；这些框里不自动大写、不加空格。null = 普通输入框。 */
    val addressShortcuts: List<String>?
        get() = when (this) {
            URL -> listOf("/", ".", ".com")
            EMAIL_ADDRESS -> listOf("@", ".", ".com")
            else -> null
        }
}

/** UITextAutocapitalizationType. */
enum class AutocapitalizationType { NONE, WORDS, SENTENCES, ALL_CHARACTERS }

/** 输入框身份：EditorInfo 的 packageName、fieldId、inputType；fieldId 0 或 -1(View.NO_ID) 表示不可用。 */
data class FieldIdentity(val packageName: String?, val fieldId: Int, val inputType: Int) {
    val hasUsableFieldId: Boolean get() = fieldId != 0 && fieldId != -1
}

data class FieldTraits(
    val keyboardType: KeyboardType = KeyboardType.DEFAULT,
    val autocapitalizationType: AutocapitalizationType = AutocapitalizationType.SENTENCES,
    /** Candidates, pinyin, learning and the double-space period are all off. */
    val isPassword: Boolean = false,
    /** IME_FLAG_NO_PERSONALIZED_LEARNING: nothing typed here may be remembered. */
    val noPersonalizedLearning: Boolean = false,
    /** TYPE_TEXT_FLAG_NO_SUGGESTIONS: nothing is corrected (R30.2). */
    val noSuggestions: Boolean = false,
)

/** 与 MechanicalUI / KeyboardAudio 共同约定的功能键 ID。除这些外，单字符 ID 表示实际输出。 */
object FunctionKeyID {
    const val shift = "shift"
    const val delete = "delete"
    const val space = "space"
    const val `return` = "return"
    const val numbers = "numbers"
    const val letters = "letters"
    const val symbols = "symbols"
    const val nextKeyboard = "nextKeyboard"
    const val settings = "settings"
    /** Takes the globe socket when the system does not need its switch key. */
    const val language = "language"

    val allIDs: Set<String> = setOf(
        shift, delete, space, `return`, numbers, letters, symbols, nextKeyboard, settings, language,
    )
}

/** 一个键：id 为输出/功能标识，label 为键帽铭文。 */
data class Key(val id: String, val label: String)

typealias KeyRow = List<Key>

/** 一个候选词条目。deleteCount counts grapheme clusters. */
data class CandidateItem(val word: String, val deleteCount: Int, val insertText: String)

/** Geometry, in points (= dp). */
data class LayoutPoint(val x: Float, val y: Float)

data class LayoutSize(val width: Float, val height: Float)

data class LayoutRect(val x: Float, val y: Float, val width: Float, val height: Float) {
    val minX get() = x
    val minY get() = y
    val maxX get() = x + width
    val maxY get() = y + height
    val midX get() = x + width / 2
    val midY get() = y + height / 2
    val size get() = LayoutSize(width, height)
    val isEmpty get() = width <= 0 || height <= 0

    /** CGRect.contains: the max edges are outside. */
    fun contains(point: LayoutPoint) = point.x >= minX && point.x < maxX && point.y >= minY && point.y < maxY

    fun union(other: LayoutRect): LayoutRect {
        val left = minOf(minX, other.minX)
        val top = minOf(minY, other.minY)
        return LayoutRect(left, top, maxOf(maxX, other.maxX) - left, maxOf(maxY, other.maxY) - top)
    }

    companion object {
        val zero = LayoutRect(0f, 0f, 0f, 0f)
    }
}
