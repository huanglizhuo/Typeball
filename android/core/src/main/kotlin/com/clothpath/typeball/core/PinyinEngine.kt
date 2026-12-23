package com.clothpath.typeball.core

/** 模糊音分组；[letter] 是方案名里的字母，声明顺序即拼接顺序。 */
enum class FuzzyPinyin(val letter: String) {
    ZCS("z"), // z/zh、c/ch、s/sh
    NASAL("n"), // an/ang、en/eng、in/ing
    NL("l"), // n/l
    ;

    companion object {
        /** 设置里的存法，如 `zn`：固定顺序 z、n、l。 */
        fun letters(fuzzy: Set<FuzzyPinyin>) = entries.filter { it in fuzzy }.joinToString("") { it.letter }

        /** 不认识的字母忽略。 */
        fun parse(letters: String?): Set<FuzzyPinyin> =
            entries.filterTo(LinkedHashSet()) { letters?.contains(it.letter) == true }
    }
}

/**
 * One librime session with schema `clothtype_pinyin` already selected: the calls iOS
 * PinyinEngine makes. Main thread only.
 */
interface RimeSession {
    class Context(val preedit: String, val candidates: List<String>)

    /**
     * False if [schema] cannot be loaded. The session then stays on it anyway, converting and
     * learning nothing, rather than on the previous schema.
     */
    fun selectSchema(schema: String): Boolean
    /** Up to [limit] candidates of the current composition, starting at [from] in the whole list. */
    fun candidates(from: Int, limit: Int): List<String>
    /** Deletes the learned words and starts a new session. */
    fun deleteUserDictionary(): Boolean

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
    /** [hasMore]: there are candidates after these; [loadMore] appends them. */
    data class State(
        val preedit: String = "",
        val candidates: List<String> = emptyList(),
        val hasMore: Boolean = false,
    )

    var state = State()
        private set

    private var userLearns = true

    var fuzzy: Set<FuzzyPinyin> = emptySet()
        private set

    /** Password and no-learning fields set this to false; it wins over [configure]. */
    var fieldAllowsLearning = true
        set(value) = switching { field = value }

    /** Whether commits are remembered now: the user's choice and the field's. */
    val learns: Boolean get() = userLearns && fieldAllowsLearning

    /** 切换是否记词与模糊音；方案有变化时放弃正在进行的组合。 */
    fun configure(learns: Boolean, fuzzy: Set<FuzzyPinyin>) = switching {
        userLearns = learns
        this.fuzzy = fuzzy.toSet()
    }

    /** 追加下一批候选。 */
    fun loadMore() {
        if (!state.hasMore) return
        val candidates = state.candidates + rime.candidates(state.candidates.size, BATCH)
        state = state.copy(candidates = candidates, hasMore = hasCandidate(candidates.size))
    }

    /** 已学词语清除次数；暂存的拼音据此判断收起期间是否清过词。 */
    var learnedClearCount = 0
        private set

    /** 删除已学词语（内置词库和其他文件不动），之后按原配置继续可用。正在进行的组合会丢弃。 */
    fun clearLearnedWords(): Boolean {
        learnedClearCount++
        val removed = rime.deleteUserDictionary()
        val loaded = selectSchema()
        refresh()
        return removed && loaded
    }

    private fun schema(fuzzy: Set<FuzzyPinyin>): String {
        val letters = FuzzyPinyin.letters(fuzzy)
        return "clothtype_pinyin" + (if (letters.isEmpty()) "" else "_$letters") + if (learns) "" else "_private"
    }

    /**
     * 当前配置的方案；加载不了时退回同样记词状态的无模糊音方案。都不行则停在不可用的方案上：
     * 宁可打不了中文，也不能在不该记词时记词。
     */
    private fun selectSchema() = rime.selectSchema(schema(fuzzy)) || rime.selectSchema(schema(emptySet()))

    private inline fun switching(change: () -> Unit) {
        val before = schema(fuzzy)
        change()
        if (schema(fuzzy) == before) return
        reset()
        selectSchema()
    }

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
        state = rime.getContext()?.let {
            State(it.preedit, it.candidates, it.candidates.isNotEmpty() && hasCandidate(it.candidates.size))
        } ?: State()
    }

    private fun hasCandidate(index: Int) = rime.candidates(index, 1).isNotEmpty()

    private companion object {
        const val BATCH = 50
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
            "^" -> "……"
            "_" -> "——"
            "\"" -> if (opens('“', '”', after)) "“" else "”"
            "'", "’" -> if (opens('‘', '’', after)) "‘" else "’"
            else -> text
        }
    }

    /** 上下文里最近的一个引号若是左引号，则这次闭合。 */
    private fun opens(left: Char, right: Char, context: String?) =
        context?.lastOrNull { it == left || it == right } != left
}
