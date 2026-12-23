package com.clothpath.typeball.core

import java.io.File
import java.sql.DriverManager
import java.util.UUID

val repo = File(checkNotNull(System.getProperty("repo")) { "run through Gradle" })
val resources = repo.resolve("iOS/Shared/Resources")

val englishStore: SqliteStore by lazy {
    val connection = DriverManager.getConnection("jdbc:sqlite:file:${resources.resolve("english.sqlite")}?mode=ro")
    SqliteStore { sql, parameters ->
        connection.prepareStatement(sql).use { statement ->
            parameters.forEachIndexed { i, value -> statement.setString(i + 1, value) }
            statement.executeQuery().use { row ->
                val columns = row.metaData.columnCount
                buildList { while (row.next()) add(List(columns) { row.getObject(it + 1) }) }
            }
        }
    }
}

/** An editor. Set [context] to null to model a host that withholds it. */
class FakeProxy(var text: String = "") : TypistTextProxy {
    var after = ""
    var hidden = false
    /** A lagging host: keeps reporting this after an insert. */
    var stale: String? = null
    override var documentID: UUID? = UUID.randomUUID()
    override var traits = FieldTraits()
    override var fieldIdentity = FieldIdentity("test.pkg", 101, 1)
    override var returnFace: String = "⏎"
    override val contextBefore get() = if (hidden) null else stale ?: text
    override val contextAfter get() = after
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
    }

    override fun deleteBackward() {
        text = text.dropLastGraphemes(1)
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
    override var confirmsAtImpact = false
    override var onKeyContact: ((String) -> Unit)? = null
    override var onLongPress: (() -> Unit)? = null
    override var onManualTouch: (() -> Unit)? = null
    override var onLetterContact: ((String, String?) -> Unit)? = null
    override var onCursorMode: ((Boolean) -> Unit)? = null
    override var onCursorStep: ((Int) -> Unit)? = null
    override var onShiftHold: ((Boolean, Boolean) -> Unit)? = null
    override var onMechanism: ((SelectricSound) -> Unit)? = null
    override var onHoldReplace: ((String) -> Unit)? = null
    override var onDeleteSlide: ((Int) -> Unit)? = null
    override var onDeleteSlideEnd: ((Boolean) -> Unit)? = null
    val animated = ArrayList<String>()
    val backspaces = ArrayList<String?>()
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
    override var onLanguage: ((InputLanguage) -> Unit)? = null
    override var onSettingsTap: (() -> Unit)? = null
    override var onTheme: ((KeyboardTheme) -> Unit)? = null
    override var onAutoSpace: ((Boolean) -> Unit)? = null
    override var onAutoCorrect: ((Boolean) -> Unit)? = null
    override var onMode: ((Boolean) -> Unit)? = null
    override var onSound: ((Boolean) -> Unit)? = null
    override var onHaptics: ((Boolean) -> Unit)? = null
    override var onKeyPreview: ((Boolean) -> Unit)? = null
    override var onHoldForSymbols: ((Boolean) -> Unit)? = null
    var selection: String? = null
    override fun showPaste(preview: String?, perform: () -> Unit) {
        undoTitle = "paste:$preview"
        undo = perform
    }
    override fun showDeleteSelection(text: String?) {
        selection = text
    }

    override var onLearnsWords: ((Boolean) -> Unit)? = null
    override var onFuzzyPinyin: ((Set<FuzzyPinyin>) -> Unit)? = null
    override var onClearLearnedWords: (() -> Boolean)? = null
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
    override fun applyAppearance(settings: TypingSettings) {}
    override fun setSettingsPanel(visible: Boolean, isShared: Boolean, fullAccess: Boolean?) {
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
    override var animatesCompletions = true
    override var theme = KeyboardTheme.SYSTEM
    override var learnsWords = true
    override var fuzzyPinyin = emptySet<FuzzyPinyin>()
    override var soundEnabled = true
        private set
    override var hapticsEnabled = true
        private set
    override var keyPreviewEnabled = true
        private set
    override fun setSoundEnabled(enabled: Boolean) {
        soundEnabled = enabled
    }

    override fun setHapticsEnabled(enabled: Boolean) {
        hapticsEnabled = enabled
    }

    override fun setKeyPreviewEnabled(enabled: Boolean) {
        keyPreviewEnabled = enabled
    }

    override var holdForSymbols = true
        private set
    override fun setHoldForSymbols(enabled: Boolean) {
        holdForSymbols = enabled
    }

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
        "yi" to List(120) { "一$it" }, "app" to listOf("啊", "阿"),
    )
    private var input = ""
    private var chosen = ""
    private var commit: String? = null
    var schema = "clothtype_pinyin"
    /** Schemas that fail to load. */
    val missing = HashSet<String>()
    var deletions = 0
    val learns: Boolean get() = !schema.endsWith("_private")

    override fun selectSchema(schema: String): Boolean {
        this.schema = schema
        clearComposition()
        return schema !in missing
    }

    override fun candidates(from: Int, limit: Int) = table[input].orEmpty().drop(from).take(limit)

    override fun deleteUserDictionary(): Boolean {
        deletions++
        return true
    }

    override fun processKey(keycode: Int): Boolean {
        input += keycode.toChar()
        return true
    }

    override fun getInput() = input
    override fun setInput(input: String) {
        this.input = input
    }

    override fun selectCandidate(index: Int): Boolean {
        val word = table[input]?.getOrNull(index) ?: return false
        // "nihao" → 你 leaves "hao" to convert.
        if (input == "nihao" && word == "你") {
            chosen = word
            input = "hao"
        } else {
            commit = chosen + word
            chosen = ""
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
    }

    override fun getCommit() = commit.also { commit = null }
    override fun getContext() =
        if (input.isEmpty()) null else RimeSession.Context(chosen + input, table[input].orEmpty().take(50))
}
