package com.clothpath.typeball.core

/**
 * One librime session with schema `clothtype_pinyin` already selected: the calls iOS
 * PinyinEngine makes. Main thread only.
 */
interface RimeSession {
    class Context(val preedit: String, val candidates: List<String>)

    /** False in fields that must not be remembered: commits then may not reach the user dictionary. */
    var learns: Boolean

    fun processKey(keycode: Int): Boolean
    fun getInput(): String
    fun setInput(input: String)
    fun selectCandidate(index: Int): Boolean
    fun commitComposition()
    fun clearComposition()
    /** Text committed since the last call, or null. */
    fun getCommit(): String?
    fun getContext(): Context?
}

/** 全拼输入。 */
class PinyinEngine(private val rime: RimeSession) {
    data class State(val preedit: String = "", val candidates: List<String> = emptyList())

    var state = State()
        private set

    var learns: Boolean by rime::learns

    val isComposing: Boolean get() = rawInput.isNotEmpty()
    val rawInput: String get() = rime.getInput()

    /** 接收 a–z 与隔音符；引擎不受理时返回 false。 */
    fun type(character: Char): Boolean {
        if (character.code >= 128 || !rime.processKey(character.code)) return false
        refresh()
        return true
    }

    fun deleteBackward() {
        rime.setInput(rawInput.dropLast(1))
        refresh()
    }

    /** 选择候选；整串拼音都转换完时返回要上屏的文字，否则继续选剩余部分。 */
    fun select(index: Int): String? {
        if (index !in state.candidates.indices || !rime.selectCandidate(index)) return null
        val text = rime.getCommit()
        refresh()
        return text
    }

    /** 用首选转换剩余拼音；无候选的部分按原文上屏。 */
    fun commitFirst(): String {
        // 每次选择至少消耗一个字母，因此循环次数以输入长度为界。
        repeat(rawInput.length) {
            if (state.candidates.isNotEmpty()) select(0)?.let { return it }
        }
        val raw = rawInput
        rime.commitComposition()
        val text = rime.getCommit() ?: raw
        reset()
        return text
    }

    fun reset() {
        rime.clearComposition()
        refresh()
    }

    private fun refresh() {
        state = rime.getContext()?.let { State(it.preedit, it.candidates) } ?: State()
    }
}

/** 中文模式下的标点：半角键位输出全角标点。 */
object ChinesePunctuation {
    fun convert(text: String, after: String?): String {
        // 3.14、10:30、1,000 中的符号保持半角。
        val last = after?.lastGrapheme()
        if ((text == "." || text == "," || text == ":") && last != null && last.isASCII && last.isNumber) return text
        return when (text) {
            "," -> "，"
            "." -> "。"
            "?" -> "？"
            "!" -> "！"
            ":" -> "："
            ";" -> "；"
            "(" -> "（"
            ")" -> "）"
            "<" -> "《"
            ">" -> "》"
            "[" -> "【"
            "]" -> "】"
            "\\" -> "、"
            "\"" -> if (opens('“', '”', after)) "“" else "”"
            "'", "’" -> if (opens('‘', '’', after)) "‘" else "’"
            else -> text
        }
    }

    /** 上下文里最近的一个引号若是左引号，则这次闭合。 */
    private fun opens(left: Char, right: Char, context: String?) =
        context?.lastOrNull { it == left || it == right } != left
}
