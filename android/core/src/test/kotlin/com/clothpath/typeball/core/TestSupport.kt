package com.clothpath.typeball.core

import java.io.File
import java.sql.DriverManager
import java.util.UUID

val repo = File(checkNotNull(System.getProperty("repo")) { "run through Gradle" })
val resources = repo.resolve("iOS/Shared/Resources")

val englishStore: SqliteStore by lazy {
    store(DriverManager.getConnection("jdbc:sqlite:file:${resources.resolve("english.sqlite")}?mode=ro"))
}

private fun store(connection: java.sql.Connection) = SqliteStore { sql, parameters ->
    connection.prepareStatement(sql).use { statement ->
        parameters.forEachIndexed { i, value -> statement.setString(i + 1, value) }
        statement.executeQuery().use { row ->
            val columns = row.metaData.columnCount
            buildList { while (row.next()) add(List(columns) { row.getObject(it + 1) }) }
        }
    }
}

/** An in-memory next.sqlite (R44) holding [rows] of context to words. */
fun nextStore(vararg rows: Pair<String, String>): SqliteStore {
    val connection = DriverManager.getConnection("jdbc:sqlite::memory:")
    connection.createStatement().execute("CREATE TABLE next (context TEXT PRIMARY KEY, words TEXT NOT NULL) WITHOUT ROWID")
    connection.prepareStatement("INSERT INTO next VALUES (?, ?)").use { insert ->
        for ((context, words) in rows) {
            insert.setString(1, context)
            insert.setString(2, words)
            insert.execute()
        }
    }
    return store(connection)
}

/** An editor. Set [context] to null to model a host that withholds it. */
class FakeProxy(var text: String = "") : TypistTextProxy {
    var after = ""
    var hidden = false
    var partialWindow: Int? = null
    val insertedPayloads = ArrayList<String>()
    var deletes = 0
        private set
    val batchEvents = ArrayList<String>()
    private var batchDepth = 0
    val isBatchOpen: Boolean get() = batchDepth > 0
    /** A lagging host: keeps reporting this after an insert. */
    var stale: String? = null
    override var documentID: UUID? = UUID.randomUUID()
    override var traits = FieldTraits()
    override var fieldIdentity = FieldIdentity("test.pkg", 101, 1)
    override var returnFace: String = "⏎"
    override val contextBefore get(): String? {
        val raw = if (hidden) null else stale ?: text
        return if (raw != null && partialWindow != null) raw.takeLast(partialWindow!!) else raw
    }
    override val contextAfter get() = after
    override fun beginBatchEdit() { batchDepth += 1; batchEvents.add("begin") }
    override fun endBatchEdit() { batchDepth -= 1; batchEvents.add("end") }
    /** Return performs the field's action instead of adding a line. */
    var returnActs = false
    override fun moveCursor(steps: Int) {
        repeat(kotlin.math.abs(steps)) {
            if (steps < 0 && text.isNotEmpty()) {
                val rest = text.dropLastGraphemes(1)
                after = text.substring(rest.length) + after
                text = rest
            } else if (steps > 0 && after.isNotEmpty()) {
                val next = after.firstGrapheme()!!
                text += next
                after = after.substring(next.length)
            }
        }
    }

    override fun insertText(text: String) {
        if (returnActs && text == "\n") return
        this.text += text
        insertedPayloads.add(text)
    }

    override fun deleteBackward() {
        text = text.dropLastGraphemes(1)
        deletes += 1
    }
}

/** Time moves only through [advance]; lookups finish only through [runBackground]. */
class FakeScheduler : Scheduler {
    private class Task(val due: Double, val action: () -> Unit) : Cancellable {
        var cancelled = false
        override fun cancel() {
            cancelled = true
        }
    }

    private var time = 100.0
    private val timers = ArrayList<Task>()
    private val lookups = ArrayList<() -> Unit>()
    override fun now() = time
    override fun schedule(delay: Double, action: () -> Unit): Cancellable = Task(time + delay, action).also { timers.add(it) }

    override fun background(work: () -> List<CandidateItem>, done: (List<CandidateItem>) -> Unit): Cancellable {
        var cancelled = false
        lookups.add { val result = work(); if (!cancelled || deliverCancelled) done(result) }
        return Cancellable { cancelled = true }
    }

    /** Models a scheduler whose cancel came too late. */
    var deliverCancelled = false

    fun runBackground() {
        val pending = lookups.toList()
        lookups.clear()
        pending.forEach { it() }
    }

    fun advance(seconds: Double) {
        val end = time + seconds
        while (true) {
            val next = timers.filter { !it.cancelled && it.due <= end }.minByOrNull { it.due } ?: break
            timers.remove(next)
            time = next.due
            next.action()
        }
        time = end
    }
}

class FakeKeyboard : TypingKeyboardView {
    override var onKeyContact: ((String) -> Unit)? = null
    override var onLongPress: (() -> Unit)? = null
    override var onManualTouch: (() -> Unit)? = null
    override var onLetterContact: ((String, String?) -> Unit)? = null
    override var onCursorMode: ((Boolean) -> Unit)? = null
    override var onCursorStep: ((Int) -> Unit)? = null
    override var onEraseMode: ((Boolean) -> Unit)? = null
    override var onEraseStep: ((Int) -> Unit)? = null
    /** The view's half of R63: entered by a double tap, left only once. */
    var erasing = false
        private set
    fun startErase() {
        erasing = true
        onEraseMode?.invoke(true)
    }
    override fun endErase() {
        if (!erasing) return
        erasing = false
        onEraseMode?.invoke(false)
    }
    override var onShiftHold: ((Boolean, Boolean) -> Unit)? = null
    override var onMechanism: ((SelectricSound) -> Unit)? = null
    override var onDeleteSlide: ((Int) -> Unit)? = null
    override var onDeleteSlideEnd: ((Boolean) -> Unit)? = null
    val animated = ArrayList<String>()
    val backspaces = ArrayList<String?>()
    val cursorContexts = ArrayList<String?>()
    override fun showCursorCharacter(context: String?) {
        cursorContexts.add(context)
    }
    override fun backspace(context: String?) {
        backspaces.add(context)
    }
    /** The cell each call sent the ball to. */
    val carets = ArrayList<Int>()
    override fun followCaret(fraction: Float, animated: Boolean) {
        carets.add(Math.round(fraction * 18))
    }
    override fun animateKey(id: String, speed: Double, impact: () -> Unit) {
        animated.add(id)
        impact()
    }

    override fun animateCompletionCharacter(character: String) {
        animated.add(character)
    }

    override fun cancelPlayback() {}
    var haptics = 0
    override fun performKeyHaptic() {
        haptics++
    }
}

class FakeContainer : TypingContainer {
    override val keyboardView = FakeKeyboard()
    override var isSettingsPanelVisible = false
    override var onKey: ((String) -> Unit)? = null
    override var onStrike: ((String, Boolean) -> Unit)? = null
    override var onDeleteRepeat: (() -> Unit)? = null
    override var onCandidateSelected: ((Int) -> Unit)? = null
    override var onPinyinCandidate: ((Int) -> Unit)? = null
    override val actions = SettingsActions()
    override var onSettingsTap: (() -> Unit)? = null
    var selection: String? = null
    /** R63: what the strip shows of the delete mode; null outside it. */
    var erased: Int? = null
    override fun showEraseMode(deleted: Int) {
        erased = deleted
    }
    var selectionSteps = 0
    override fun showPaste(preview: String?, perform: () -> Unit) {
        undoTitle = "paste:$preview"
        undo = perform
    }
    override fun showDeleteSelection(text: String?, steps: Int) {
        selection = text
        selectionSteps = steps
    }

    override var onRetryDictionary: (() -> Unit)? = null
    override var onMorePinyin: (() -> Unit)? = null
    override var onToggleCandidateGrid: (() -> Unit)? = null

    var pinyin: List<String> = emptyList()
    var hasMore = false
    var status: DictionaryStatus? = null
    var gridOpen = false

    var items: List<CandidateItem> = emptyList()
    var preedit = ""
    var shownLanguage = InputLanguage.ENGLISH
    var undoTitle: String? = null
    var undo: () -> Unit = {}
    val words get() = items.map { it.word }

    override fun setRows(rows: List<KeyRow>) {}
    override fun setShiftState(state: ShiftState) {}
    var shownReturnFace = "⏎"
    override fun setReturnFace(face: String) {
        shownReturnFace = face
    }
    var fieldIsSecure = false
    override fun setSecureField(secure: Boolean) {
        fieldIsSecure = secure
    }
    var strong: Int? = null
    override fun setCandidateItems(items: List<CandidateItem>, currentWord: String?, strong: Int?) {
        this.strong = strong
        this.items = items
    }

    override fun setPinyin(preedit: String, candidates: List<String>, hasMore: Boolean) {
        this.preedit = preedit
        pinyin = candidates
        this.hasMore = hasMore
    }

    override fun setDictionaryStatus(status: DictionaryStatus?) {
        this.status = status
    }

    override fun setCandidateGrid(visible: Boolean) {
        gridOpen = visible
    }

    override fun setLanguage(language: InputLanguage) {
        shownLanguage = language
    }

    override fun showCandidateUndo(original: String?, perform: () -> Unit) {
        undoTitle = original
        undo = perform
    }

    override fun showCursorMode(active: Boolean) {}
    override var canHoldToSwitch = false
    var switchHint = false
    var wordDeleteHint = false
    var wordDeleteHintAttempts = 0
    override fun showSwitchHint(): Boolean {
        switchHint = items.isEmpty() && preedit.isEmpty() && status == null && undoTitle == null
        return switchHint
    }
    override fun showWordDeleteHint(): Boolean {
        wordDeleteHintAttempts++
        val idle = items.isEmpty() && preedit.isEmpty() && status == null && undoTitle == null
        if (idle) wordDeleteHint = true
        return idle
    }
    override fun hideSwitchHint() {
        switchHint = false
        wordDeleteHint = false
    }
    override fun applyAppearance(settings: TypingSettings) {}
    override fun setSettingsPanel(visible: Boolean) {
        isSettingsPanelVisible = visible
    }

    override fun dismissSettingsPanel() {
        isSettingsPanelVisible = false
    }
}

class FakeSettings : TypingSettings {
    override var language = InputLanguage.ENGLISH
    override var automaticWordSpace = true
    override var autoCorrect = true
    override var animatesCompletions = false
    override var theme = KeyboardTheme.SYSTEM
    override var learnsWords = true
    override var keptWords = emptyList<String>()
    override var switchHintCount = 0
    override var fuzzyPinyin = emptySet<FuzzyPinyin>()
    override var nineKey = false
    override var pinyinScheme = PinyinScheme.FULL
    override var emojiSuggestions = true
    override var soundEnabled = true
    override var hapticsEnabled = true
    override var keyPreviewEnabled = true
    override var loupeEnabled = true
    override var holdForSymbols = true
    override var numberHintsOnly = false
    override var ballHintSeen = false
    override var wordDeleteHintSeen = false
    override fun reload() {}
}

class FakeSounds : KeyboardSounds {
    val played = ArrayList<Pair<String, Float>>()
    override fun prepare() {}
    override fun play(keyID: String, gain: Float) {
        played.add(keyID to gain)
    }

    override fun stop() {}
}

/** Stands in for librime: a tiny table; unknown input has no candidates. */
class FakeRime : RimeSession {
    private val table = mapOf(
        "ni" to listOf("你", "尼"), "nihao" to listOf("你好", "你"), "hao" to listOf("好"),
        "yi" to List(120) { "一$it" }, "app" to listOf("啊", "阿"), "nihap" to listOf("你哈"),
    )
    private var input = ""
    private var chosen = ""
    /** Pinyin already converted by a partial choice; librime keeps it in the input. */
    private var selected = ""
    private var commit: String? = null
    var schema = "clothtype_pinyin"
    val schemaHistory = ArrayList<String>()
    val options = HashMap<String, Boolean>()
    val optionHistory = ArrayList<Pair<String, Boolean>>()
    /** Schemas that fail to load. */
    val missing = HashSet<String>()
    var deletions = 0
    /** R43.2: BackSpace with nothing composing takes back what was just learned. */
    var reverts = 0
    val learns: Boolean get() = !schema.endsWith("_private")

    override fun selectSchema(schema: String): Boolean {
        this.schema = schema
        schemaHistory.add(schema)
        clearComposition()
        return schema !in missing
    }

    override fun setOption(option: String, value: Boolean) {
        options[option] = value
        optionHistory.add(option to value)
    }

    override fun getOption(option: String): Boolean = options[option] ?: false

    override fun candidates(from: Int, limit: Int) = table[input].orEmpty().drop(from).take(limit)

    override fun deleteUserDictionary(): Boolean {
        deletions++
        return true
    }

    override fun processKey(keycode: Int): Boolean {
        if (keycode == 0xff08) {
            check(input.isEmpty())
            reverts++
            return false
        }
        input += keycode.toChar()
        return true
    }

    override fun getInput() = selected + input
    override fun setInput(input: String) {
        chosen = ""
        selected = ""
        this.input = input
    }

    override fun selectCandidate(index: Int): Boolean {
        val word = table[input]?.getOrNull(index) ?: return false
        // "nihao" → 你 leaves "hao" to convert.
        if (input == "nihao" && word == "你") {
            chosen = word
            selected = "ni"
            input = "hao"
        } else {
            commit = chosen + word
            chosen = ""
            selected = ""
            input = ""
        }
        return true
    }

    override fun commitComposition() {
        commit = input
        input = ""
    }

    override fun clearComposition() {
        input = ""
        chosen = ""
        selected = ""
    }

    override fun getCommit() = commit.also { commit = null }
    // "nihao" → 你 leaves "hao" behind, so Return would commit it too.
    override fun commitPreview(index: Int) =
        table[input]?.getOrNull(index)?.let { if (input == "nihao" && it == "你") "你hao" else it }
    override fun getContext() =
        if (input.isEmpty()) null else RimeSession.Context(chosen + input, table[input].orEmpty().take(50))
}
