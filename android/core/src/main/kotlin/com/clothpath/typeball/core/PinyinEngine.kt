package com.clothpath.typeball.core

/** 模糊音分组；[letter] 是方案名里的字母，声明顺序即拼接顺序（z、n、l、f、r）。 */
enum class FuzzyPinyin(val letter: String) {
    ZCS("z"), // z/zh、c/ch、s/sh
    NASAL("n"), // an/ang、en/eng、in/ing
    NL("l"), // n/l
    FH("f"), // f/h
    RL("r"), // r/l
    ;

    companion object {
        /** 未设置过偏好时的默认模糊音：只开启 z/zh、前后鼻音、n/l 三组；f/h 与 r/l 默认关闭。 */
        val DEFAULT: Set<FuzzyPinyin> = setOf(ZCS, NASAL, NL)

        /** 设置里的存法，如 `zn`：固定顺序 z、n、l、f、r。 */
        fun letters(fuzzy: Set<FuzzyPinyin>) = entries.filter { it in fuzzy }.joinToString("") { it.letter }

        /** 不认识的字母忽略。 */
        fun parse(letters: String?): Set<FuzzyPinyin> =
            entries.filterTo(LinkedHashSet()) { letters?.contains(it.letter) == true }
    }
}

/** 拼音方案；[rawValue] 用作偏好存储值以及双拼 schema 名后缀（`clothtype_sp_<rawValue>`）。 */
enum class PinyinScheme(val rawValue: String) {
    FULL("full"),
    XIAOHE("xiaohe"),
    ZRM("zrm"),
    MS("ms"),
    SOGOU("sogou"),
    ;

    companion object {
        operator fun invoke(rawValue: String?): PinyinScheme? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/**
 * One librime session with schema `clothtype_pinyin` already selected: the calls iOS
 * PinyinEngine makes. Main thread only.
 */
interface RimeSession {
    /** [comment]: 首选候选的注释，九宫格方案里是它的完整拼音。 */
    class Context(val preedit: String, val candidates: List<String>, val comment: String = "")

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
    fun setOption(option: String, value: Boolean) {}
    fun getOption(option: String): Boolean = false
    fun selectCandidate(index: Int): Boolean
    fun commitComposition()
    fun clearComposition()
    /** Text committed since the last call, or null. */
    fun getCommit(): String?
    fun getContext(): Context?

    /**
     * What Return would commit with candidate [index] highlighted: any pinyin it does not convert
     * follows it. Null without a context.
     */
    fun commitPreview(index: Int): String?
}

/** 中文拼音输入（全拼、九宫格、双拼）。 */
class PinyinEngine(
    private val rime: RimeSession,
    learns: Boolean = true,
    fuzzy: Set<FuzzyPinyin> = emptySet(),
    nineKey: Boolean = false,
    scheme: PinyinScheme = PinyinScheme.FULL,
    emoji: Boolean = true,
) {
    /** R44 后续词表，随引擎在后台打开；缺了就不联想。 */
    var nextTable: SqliteStore? = null

    /** R44 最长的上下文说了算，空行表示什么也不给。 */
    fun nextWords(before: String): List<String> {
        val contexts = NextWords.contexts(before)
        val table = nextTable ?: return emptyList()
        if (contexts.isEmpty()) return emptyList()
        val marks = contexts.joinToString(",") { "?" }
        val sql = "SELECT words FROM next WHERE context IN ($marks) ORDER BY length(context) DESC LIMIT 1"
        return NextWords.split(table.query(sql, contexts).firstOrNull()?.firstOrNull() as? String ?: "")
    }

    /** [hasMore]: there are candidates after these; [loadMore] appends them. */
    data class State(
        val preedit: String = "",
        val candidates: List<String> = emptyList(),
        val hasMore: Boolean = false,
        /** 九宫格首选的完整拼音（音节间空格）；全键盘为空。 */
        val comment: String = "",
    )

    /** R21 邻键纠错的一项：换过一个字母的拼音，以及它的第 [index] 个候选（能转换整串）。 */
    data class Correction(val word: String, val letters: String, val index: Int)

    /** [items] 排在原有候选的下标 [at] 之前。 */
    data class Corrections(val items: List<Correction>, val at: Int)

    var state = State()
        private set

    private var userLearns = learns

    var fuzzy: Set<FuzzyPinyin> = fuzzy.toSet()
        private set

    /** R69 九宫格：打的是数字，所示的是对回去的字母。 */
    var nineKey: Boolean = nineKey
        private set

    /** 拼音方案：全拼或四种双拼。 */
    var scheme: PinyinScheme = scheme
        private set

    /** 是否展示 Emoji 候选（通过 librime `emoji` option 动态生效）。 */
    var emoji: Boolean = emoji
        private set

    /** Password and no-learning fields set this to false; it wins over [configure]. */
    var fieldAllowsLearning = true
        set(value) {
            switching { field = value }
        }

    /** Whether commits are remembered now: the user's choice and the field's. */
    val learns: Boolean get() = userLearns && fieldAllowsLearning

    /**
     * 切换是否记词、模糊音、九宫格、双拼方案与 Emoji 选项。
     * schema 变化时放弃正在进行的组合并重选方案；仅 Emoji 变化时不切方案，直接应用 option 并刷新。
     */
    fun configure(
        learns: Boolean,
        fuzzy: Set<FuzzyPinyin>,
        nineKey: Boolean = false,
        scheme: PinyinScheme = this.scheme,
        emoji: Boolean = this.emoji,
    ) {
        val optionsChanged = emoji != this.emoji
        this.emoji = emoji
        val switched = switching {
            userLearns = learns
            this.fuzzy = fuzzy.toSet()
            this.nineKey = nineKey
            this.scheme = scheme
        }
        if (!switched && optionsChanged) {
            applyOptions()
            if (isComposing) refresh()
        }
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

    private fun schema(fuzzy: Set<FuzzyPinyin>, scheme: PinyinScheme = this.scheme): String {
        val letters = FuzzyPinyin.letters(fuzzy)
        val base = when {
            nineKey -> "clothtype_t9"
            scheme == PinyinScheme.FULL -> "clothtype_pinyin"
            else -> "clothtype_sp_${scheme.rawValue}"
        }
        return base + (if (letters.isEmpty()) "" else "_$letters") + if (learns) "" else "_private"
    }

    private fun applyOptions() {
        rime.setOption(OPTION_EMOJI, emoji)
    }

    /**
     * 按当前配置选方案；新建的会话还没有方案，交出去之前要调用一次。
     * 加载失败时按同记词状态逐级回退：先无模糊音同模式方案，双拼再退回全拼无模糊音方案。
     * 都不行则停在不可用的方案上：宁可打不了中文，也不能在不该记词时记词。
     */
    fun selectSchema(): Boolean {
        val loaded = rime.selectSchema(schema(fuzzy)) ||
            (fuzzy.isNotEmpty() && rime.selectSchema(schema(emptySet()))) ||
            (!nineKey && scheme != PinyinScheme.FULL && rime.selectSchema(schema(emptySet(), PinyinScheme.FULL)))
        if (loaded) applyOptions()
        return loaded
    }

    private inline fun switching(change: () -> Unit): Boolean {
        val before = schema(fuzzy)
        change()
        if (schema(fuzzy) == before) return false
        reset()
        selectSchema()
        return true
    }

    val isComposing: Boolean get() = rawInput.isNotEmpty()
    val rawInput: String get() = rime.getInput()

    /** 接收 a–z、2–9 与隔音符；引擎不受理时返回 false。 */
    fun type(character: Char): Boolean {
        if (character.code >= 128 || !rime.processKey(character.code)) return false
        refresh()
        return true
    }

    /** 九宫格：[state.preedit] 去掉空格，一个键一个字母（含 '）；全键盘等于 [rawInput]。 */
    val letters: String get() = if (nineKey) shownLetters else rawInput

    /** 九宫格当前音节能锁定的读法（R69.3）；全键盘或没有待定音节时为空。 */
    val readings: List<String> get() = if (nineKey) shownReadings else emptyList()

    // 上次 refresh 时的原文与所示字母：已转换的部分沿用选中前所示的字母。
    private var shownRaw = ""
    private var shownLetters = ""
    private var shownReadings = emptyList<String>()
    private var shownRun: IntRange? = null

    /** R69.5 试算按下 [key] 后 [letters] 的末字母；组合与 [state] 不变，librime 不受理时为 null。 */
    fun predict(key: Char): Char? {
        if (!nineKey || key !in '2'..'9') return null
        val before = rawInput
        if (!rime.processKey(key.code)) return null
        val context = rime.getContext()
        rime.setInput(before)
        return context?.let { shown(it, before + key).letters }?.lastOrNull()
    }

    /** R69.3 锁定 [readings] 的一项：当前音节的数字换成它的字母并加 '，之后的候选照它来。 */
    fun lock(index: Int): Boolean {
        val reading = readings.getOrNull(index) ?: return false
        val raw = rawInput
        val run = shownRun ?: return false
        val rest = raw.substring(run.first + reading.length)
        rime.setInput(raw.substring(0, run.first) + reading + (if (rest.startsWith('\'')) "" else "'") + rest)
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

    /**
     * R21：[neighbors] 按 [rawInput] 的字母给出落点偏向的邻键。只在拼音不完整、还没选过词时查询；
     * 借用当前会话，查完把原拼音打回去，组合与候选不变。
     */
    fun corrections(neighbors: List<Char?>): Corrections? {
        if (nineKey || scheme != PinyinScheme.FULL) return null // R69.9：九宫格与双拼不做全拼邻键纠错
        val typed = rawInput
        if (!untouched || neighbors.size != typed.length || '\'' in typed || EnglishMix.isFullPinyin(typed)) return null
        val swaps = neighbors.mapIndexedNotNull { at, neighbor ->
            val other = neighbor ?: return@mapIndexedNotNull null
            val letters = typed.substring(0, at) + other + typed.substring(at + 1)
            EnglishMix.syllableCount(letters)?.let { Triple(it, at, letters) }
        }.sortedWith(compareBy<Triple<Int, Int, String>> { it.first }.thenByDescending { it.second }) // 音节少的优先，其次靠后的字母
        if (swaps.isEmpty()) return null
        try {
            retype(typed)
            val originals = whole(typed, emptyList(), SCANNED)?.map { it.word }.orEmpty()
            if (originals.size >= SCANNED) return null
            val lists = ArrayList<List<Correction>>()
            for ((_, _, letters) in swaps) {
                if (lists.size >= 2) break
                retype(letters)
                whole(letters, originals, 2)?.let { lists.add(it) }
            }
            // 每个拼音的第一个在前，然后才是第二个。
            val items = ArrayList<Correction>()
            for (depth in 0..1) {
                for (list in lists) {
                    val item = list.getOrNull(depth) ?: continue
                    if (items.size < 2 && items.none { it.word == item.word }) items.add(item)
                }
            }
            // 纠错从不排第一：R21.2 不自动替换。
            return if (items.isEmpty()) null else Corrections(items, maxOf(1, originals.size))
        } finally {
            retype(typed)
        }
    }

    /** 按纠正后的拼音上屏，学不学跟当前方案走。 */
    fun select(correction: Correction): String? {
        if (!untouched) return null
        val typed = rawInput
        retype(correction.letters)
        val text = if (rime.selectCandidate(correction.index)) rime.getCommit() else null
        if (text == null) retype(typed)
        refresh()
        return text
    }

    /** 有拼音、还没选过词（预编辑里没有汉字）。 */
    private val untouched: Boolean get() = state.preedit.isNotEmpty() && state.preedit.all { it.code < 128 }

    /** 只 setInput 会保留之前的选择，所以先清掉。 */
    private fun retype(letters: String) {
        rime.clearComposition()
        rime.setInput(letters)
    }

    /** 当前组合开头能转换整串的候选（跳过 [skipping]，最多 [limit] 个）；第一个就不是时为 null。 */
    private fun whole(letters: String, skipping: List<String>, limit: Int): List<Correction>? {
        var found: MutableList<Correction>? = null
        for ((index, word) in rime.candidates(0, SCANNED).withIndex()) {
            if (rime.commitPreview(index) != word) break
            val list = found ?: ArrayList<Correction>().also { found = it }
            if (word !in skipping) list.add(Correction(word, letters, index))
            if (list.size == limit) break
        }
        return found
    }

    /** 用首选转换剩余拼音；无候选的部分按原文上屏。 */
    fun commitFirst(): String {
        // 每次选择至少消耗一个字母，因此循环次数以输入长度为界。
        repeat(rawInput.length) {
            if (state.candidates.isNotEmpty()) select(0)?.let { return it }
        }
        if (nineKey) { // librime 会把数字原样上屏：改为上屏所示的拼音，不带锁定读法时加的 '
            val (head, rest) = PinyinReading.split(state.preedit)
            reset()
            return head + rest.replace("'", "")
        }
        val raw = rawInput
        rime.commitComposition()
        val text = rime.getCommit() ?: raw
        reset()
        return text
    }

    /** R43.2：组合为空时 librime 收到退格，撤回约 3 秒内刚记住的那次。组合中的退格是删字母，不走这里。 */
    fun revertLearning() {
        if (!isComposing) rime.processKey(BACKSPACE)
    }

    /** R43.1：把上屏前的整串拼音打回去，之前的逐词选择不保留。 */
    fun restore(letters: String) {
        retype(letters)
        refresh()
    }

    fun reset() {
        rime.clearComposition()
        refresh()
    }

    private fun refresh() {
        val context = rime.getContext()
        val raw = rawInput
        val shown = if (nineKey) context?.let { shown(it, raw) } else null
        val hasMore = context != null && context.candidates.isNotEmpty() && hasCandidate(context.candidates.size)
        state = when {
            context == null -> State()
            shown == null -> State(context.preedit, context.candidates, hasMore)
            else -> State(shown.preedit, context.candidates, hasMore, context.comment)
        }
        shownRaw = if (shown == null) "" else raw
        shownLetters = shown?.letters.orEmpty()
        shownRun = shown?.run
        shownReadings = shown?.run?.let { PinyinReading.readings(raw.substring(it), shown.current) }.orEmpty()
    }

    private fun hasCandidate(index: Int) = rime.candidates(index, 1).isNotEmpty()

    /** 九宫格一次组合所示的东西：候选栏的拼音、所示字母、当前音节和它现在显示的读法。 */
    private class Shown(val preedit: String, val letters: String, val run: IntRange?, val current: String?)

    /**
     * 九宫格：[raw] 是交给 librime 的原文。预编辑里已转换的头占开头几个键，沿用之前所示的字母；
     * 其余的键按首选注释对回去，正好一个键一个字母。
     */
    private fun shown(context: RimeSession.Context, raw: String): Shown {
        val (head, tail) = PinyinReading.split(context.preedit)
        val converted = if (head.isEmpty()) 0 else (raw.length - tail.length).coerceIn(0, raw.length)
        val reading = PinyinReading.reading(raw.substring(converted), context.comment)
        val kept = when {
            converted == 0 -> ""
            shownRaw.startsWith(raw.take(converted)) -> shownLetters.take(converted)
            else -> PinyinReading.greedy(raw.take(converted)).replace(" ", "")
        }
        // 当前音节：已转换部分之后的第一个数字起，到 ' 、字母或末尾。
        val first = (converted until raw.length).firstOrNull { raw[it] in '2'..'9' }
        val run = first?.let { start ->
            val end = (start + 1..raw.length).first { it == raw.length || raw[it] !in '2'..'9' }
            start until end
        }
        return Shown(head + reading, kept + reading.replace(" ", ""), run, run?.let { shownAt(reading, it.first - converted) })
    }

    /** 所示读音里第 [key] 个键所在的那一段（不含 '），没有返回 null。 */
    private fun shownAt(reading: String, key: Int): String? {
        var at = 0
        for (token in PIECES.findAll(reading).map { it.value }) {
            if (key < at + token.length) return token.substring((key - at).coerceAtLeast(0)).takeIf { it != "'" }
            at += token.length
        }
        return null
    }

    private companion object {
        const val BATCH = 50

        /** 原拼音和换过字母的拼音都只看前这么多个候选。 */
        const val SCANNED = 10

        const val BACKSPACE = 0xff08

        const val OPTION_EMOJI = "emoji"

        /** 所示读音里的一段：音节的字母，或一个 '。 */
        val PIECES = Regex("[a-z]+|'")
    }
}

/** 中文标点：键 id 已是要上屏的字；只剩数字后先上半角（R41）与省略号、破折号双写。 */
object ChinesePunctuation {
    private val digitMarks = setOf("，", "。", "：")

    fun convert(text: String, after: String?): String {
        val last = after?.lastGrapheme()
        if (text in digitMarks && last != null && last.singleOrNull() in '0'..'9') {
            return when (text) {
                "，" -> ","
                "。" -> "."
                else -> ":"
            }
        }
        return when (text) {
            "…" -> "……"
            "—" -> "——"
            else -> text
        }
    }

    /** R41：[mark] 是已写进正文的半角 `,` `.` `:`；紧邻前一个是 ASCII 数字且不是行首纯数字编号时还可能改回全角。 */
    fun isRevisable(mark: String, after: String): Boolean {
        if (mark != "," && mark != "." && mark != ":") return false
        val last = after.lastOrNull()
        if (last == null || last !in '0'..'9') return false
        // R41.3 行首只有数字的 "." 是编号。
        val line = after.substring(after.indexOfLast { it.toString().isNewline } + 1)
        return mark != "." || !line.all { it in '0'..'9' }
    }
}

/** R44 查后续词的规则。 */
object NextWords {
    /** 光标前连续汉字的末 1 到 3 个字（按整字算）；最后一个不是汉字就没有。 */
    fun contexts(before: String): List<String> {
        var start = before.length
        val found = ArrayList<String>()
        while (found.size < 3 && start > 0) {
            val point = before.codePointBefore(start)
            if (!Character.isIdeographic(point)) break
            start -= Character.charCount(point)
            found.add(before.substring(start))
        }
        return found
    }

    /** 空行切出来是没有词，不是一个空词。 */
    fun split(row: String): List<String> = row.split(' ').filter { it.isNotEmpty() }
}
