package com.clothpath.typeball.core

import java.util.UUID
import kotlin.math.abs

/**
 * The rules of iOS TypistKeyboardController: input state machine, candidates, settings and
 * sound. Main thread only; all waiting goes through [scheduler].
 */
class TypingSession(
    val host: Host,
    val settings: TypingSettings,
    private val sounds: KeyboardSounds,
    private val scheduler: Scheduler,
    /** Null until the database is installed. */
    var candidates: CandidateEngine? = null,
    /** Null until the pinyin data is installed: Chinese then types as English. */
    pinyin: PinyinEngine? = null,
) {
    var pinyin: PinyinEngine? = pinyin
        set(value) {
            field = value
            configurePinyin()
            if (value != null) finishLoading()
        }

    /** Why there is no [pinyin], shown in Chinese mode. */
    var dictionary = DictionaryStatus.PREPARING
        set(value) {
            field = value
            if (value == DictionaryStatus.FAILED && pinyin == null) finishLoading()
            showDictionaryStatus()
        }
    var onRetryDictionary: (() -> Unit)? = null
    /** 宿主的引擎加载入口；回调时本会话已经拿到引擎（或加载失败）。 */
    var loadDictionary: ((done: () -> Unit) -> Unit)? = null
    var isCandidateGridOpen = false
        private set

    enum class Host {
        /** The input method. */
        KEYBOARD_EXTENSION,
        /** The trial page inside the app. */
        IN_APP_DEMO,
    }

    val engine = KeyboardInputEngine()
    var willPerformKey: ((String) -> Unit)? = null
    var didPerformKey: (() -> Unit)? = null
    /** 语言变化。 */
    var onLanguageChanged: ((InputLanguage) -> Unit)? = null
    /** NotificationCenter `keyboardAppearanceChanged`. */
    var onAppearanceChanged: (() -> Unit)? = null
    var isReduceMotionEnabled: () -> Boolean = { false }
    /** Injected haptic override for tests; null uses the keyboard view's own haptic. */
    var hapticFeedback: (() -> Unit)? = null

    private var predictionTask: Cancellable? = null
    private var predictionGeneration = 0
    private var lastNumeric: Boolean? = null
    private var candidatePage: KeyboardPage? = null
    private var lastRows: List<KeyRow>? = null
    private var lastShift: ShiftState? = null
    private var audioActive = false
    private val spaceShortcut = SpaceShortcut()
    private var lastTraits: FieldTraits? = null
    private var container: TypingContainer? = null
    private var proxy: TypistTextProxy? = null

    private var completionTimer: Cancellable? = null
    /** 仅试打台逐字演示的剩余文字；真实键盘点选即完整提交，不写入此字段。 */
    private var pendingText = ""
    private val completionAnimationChars = ArrayList<String>()
    private var completionAnimationTimer: Cancellable? = null
    private val completionAnimationActive: Boolean get() = completionAnimationTimer != null || completionAnimationChars.isNotEmpty()
    private var addsSpaceAtEnd = false
    private var automaticBoundary: Pair<String, UUID?>? = null
    private var lettersTyped = 0
    private var expectedContext: String? = null
    private var expectedDocument: UUID? = null
    private var isEditingCandidate = false

    private data class CandidateUndo(
        val original: String,
        val inserted: String,
        val before: String,
        val after: String?,
        val document: UUID?,
        val isCorrection: Boolean = false,
        /** R43：非空时撤销的是拼音上屏，[original] 是拼音，回到组合里而不是正文。 */
        val pinyin: Converted? = null,
    )

    private data class Converted(
        val neighbors: List<Char?>, val mark: Int, val learned: Boolean,
        /** R69：交给引擎的原文；[CandidateUndo.original] 是候选栏所示的字母。 */
        val raw: String,
    )

    /** R41：数字后先上半角的标点和当时的光标前文。 */
    private data class DigitMark(val mark: String, val full: String, val context: String, val document: UUID?)

    private var digitMark: DigitMark? = null

    private var undo: CandidateUndo? = null
    /** R30.6 紧接着按 ⌫ 可以撤回的纠错；撤销按钮过期了也还在。 */
    private var pendingCorrection: CandidateUndo? = null
    /** 撤回过纠错的位置：同一处的同一个词不再纠。 */
    private var rejectedCorrection: Pair<String, UUID?>? = null
    /** 打拼音时栏里的候选：中文带 librime 下标，英文为 null（R31）。 */
    private var pinyinShown: List<EnglishMix.Entry> = emptyList()
    /** R21：组合里每个字母落点偏向的邻键；删掉的尾部留着不管，用时按拼音长度截取。 */
    private var pinyinNeighbors: List<Char?> = emptyList()
    /** R69：左列上次收到的读法；换了容器就重发。 */
    private var readingsShown: List<String>? = null
    private var undoExpiry: Cancellable? = null
    private var switchHintExpiry: Cancellable? = null
    private var contact: Pair<String, String?>? = null
    private val wordContacts = HashMap<Int, String>()
    private var contactContext: String? = null
    private var contactDocument: UUID? = null
    private var candidateItems: List<CandidateItem> = emptyList()
    /** 只对当前输入框生效的语言；null 时用设置里的选择。 */
    private var fieldLanguage: InputLanguage? = null
    /** 网址、邮箱、数字等默认英文的输入框：切成中文也不联想（R44.3）。 */
    private var isEnglishField = false
    private var compositionStart: Pair<String?, UUID?>? = null
    private var lastCommit = ""
    private class KeptComposition(
        val raw: String,
        /** 加载中扣住的键（R42）；非空时 [raw] 不用。 */
        val held: List<Held>,
        val beforeTail: String,
        val afterHead: String,
        val keyboardType: KeyboardType,
        val savedAt: Double,
        val learnedClearCount: Int,
        val identity: FieldIdentity,
    )

    /** 收起时暂存的拼音；只在内存里，最多保留 60 秒。 */
    private var keptComposition: KeptComposition? = null
    private var deleteDownAt: Double? = null
    private var deleteRepeatPinyinDone = false
    private var lastRepeatBefore: String? = null
    /** 候选生成时的上下文快照；点选时再次比对，防止误删选区/前文。 */
    private var candidateContextSnapshot: String? = null

    /** R29: one ⌫ slide; the text as it was when it began. */
    private class Slide(val before: String?, val after: String?, val document: UUID?, val pinyin: String?) {
        var steps = 0
        var text = ""
        var stale = false
    }

    private var slide: Slide? = null
    /** R32: set while the paste button shows; marks its clip as dealt with. */
    private var pasteDone: (() -> Unit)? = null
    private var pasteExpiry: Cancellable? = null

    /** R34：字球在行里的第几格（0…18），按自己的编辑计步，不再量正文；只有真实键盘用它。 */
    private var column = 0
    private var columnDocument: UUID? = null
    /** 上次已知的光标前文字，用来认出应用清空了输入框。 */
    private var contextSeen: String? = null

    private val traits: FieldTraits get() = proxy?.traits ?: FieldTraits()

    /** 连接容器视图与文本代理（可多次调用，例如重新聚焦）。 */
    fun attach(container: TypingContainer, proxy: TypistTextProxy) {
        stopCompletion()
        lastNumeric = null
        withdrawPaste()
        this.container = container
        this.proxy = proxy

        val keyboard = container.keyboardView
        container.actions.onAutoSpace = { settings.automaticWordSpace = it }
        container.actions.onAutoCorrect = {
            settings.autoCorrect = it
            candidateContextSnapshot = null
            refreshCandidates()
        }
        container.actions.onMode = { settings.animatesCompletions = it }
        keyboard.onManualTouch = { finishPendingCompletion() }
        clearUndo()
        keyboard.onLetterContact = { key, neighbor -> contact = key to neighbor }
        var cursorOffset = 0
        var movedCursor = false
        keyboard.onCursorMode = { active ->
            cursorOffset = 0
            movedCursor = false
            this.container?.showCursorMode(active)
        }
        keyboard.onCursorStep = { steps ->
            val moved = moveCaret(steps)
            if (moved != 0) {
                if (!movedCursor) {
                    if (!settings.ballHintSeen) settings.ballHintSeen = true
                    movedCursor = true
                }
                cursorOffset += moved
                textDidChange()
                // R49 在 textDidChange 之后：自动大写可能刚换了球。
                keyboard.showCursorCharacter(proxy?.contextBefore.takeUnless { traits.isPassword })
                this.container?.showCursorOffset(cursorOffset)
            }
        }
        container.onKey = {
            val typing = isLetterKey(it) || it == FunctionKeyID.space || it == FunctionKeyID.delete || it == FunctionKeyID.`return`
            if (typing) typed()
            handleKey(it)
        }
        keyboard.onShiftHold = { held, slidToLetter -> holdShift(held, slidToLetter) }
        keyboard.onKeyContact = { keyID ->
            if (keyID == FunctionKeyID.delete) {
                deleteDownAt = scheduler.now()
                deleteRepeatPinyinDone = false
                lastRepeatBefore = null
                if (held.isNotEmpty()) held.add(Held.DeleteTouch)
            }
            playStrikeSound(keyID, strikeGain(keyID))
            vibrate()
        }
        keyboard.onLongPress = ::vibrate
        keyboard.onDeleteSlide = ::slideDelete
        keyboard.onDeleteSlideEnd = ::endSlide
        slide = null
        keyboard.endErase()
        erase = null
        keyboard.onEraseMode = { active -> if (active) startErasing() else finishErasing() }
        keyboard.onEraseStep = ::eraseBy
        container.onStrike = { keyID, programmatic ->
            if (programmatic) playStrikeSound(keyID, strikeGain(keyID))
        }
        keyboard.onMechanism = { playStrikeSound(it.sample, it.gain) }
        // R69.5 落指试算：'1' 组词时是隔音符；词库没载入时没有结果，视图转组内第二个字母。
        keyboard.onPredict = { digit ->
            when {
                !nineKeyActive -> null
                digit == '1' -> if (pinyin?.isComposing == true || held.isNotEmpty()) '\'' else '、'
                else -> pinyin?.predict(digit)
            }
        }
        container.onDeleteRepeat = { handleDeleteRepeat() }
        container.onCandidateSelected = {
            endErase()
            typed()
            selectCandidate(it)
        }
        container.onPinyinCandidate = { index ->
            endErase()
            val choice = pinyinShown.getOrNull(index)
            val raw = pinyin?.rawInput.orEmpty()
            val letters = pinyin?.letters.orEmpty()
            val comment = pinyin?.state?.comment.orEmpty()
            val text = choice?.let { entry ->
                when {
                    entry.correction != null -> pinyin?.select(entry.correction)
                    entry.index != null -> pinyin?.select(entry.index)
                    else -> entry.word
                }
            }
            if (choice == null || text == null) {
                refreshCandidates()
            } else {
                commitConverted(text, letters, learned = choice.index != null || choice.correction != null, raw = raw)
                // R69.5 点首选：不敲，球静默转到末字拼音的首字母；别的候选没有读法，球不动。
                if (choice.index == 0) lastSyllableInitial(comment)?.let { container.keyboardView.showCursorCharacter(it) }
            }
        }
        container.actions.onLanguage = {
            // 设置面板改的是长期选择，不只是当前输入框。
            fieldLanguage = null
            setLanguage(it)
        }
        container.onSettingsTap = { toggleSettingsPanel() }
        container.actions.onTheme = {
            settings.theme = it
            reloadSettings()
            onAppearanceChanged?.invoke()
        }
        container.actions.onSound = { setSoundEnabled(it) }
        container.actions.onHaptics = { setHapticsEnabled(it) }
        container.actions.onKeyPreview = { setKeyPreviewEnabled(it) }
        container.actions.onLoupe = {
            settings.loupeEnabled = it
            showSetting()
        }
        container.actions.onNumberHintsOnly = {
            settings.numberHintsOnly = it
            showSetting()
        }
        container.actions.onHoldForSymbols = { setHoldForSymbols(it) }
        container.actions.onLearnsWords = {
            settings.learnsWords = it
            applyLanguage()
        }
        container.actions.onFuzzyPinyin = {
            settings.fuzzyPinyin = it
            applyLanguage()
        }
        container.actions.onNineKey = {
            // R69：数字和字母对不上，没上屏的拼音先按所示字母上屏，再换键盘。“恢复”存的是旧键盘的原文，一并作废。
            endErase()
            clearUndo()
            commitAsTyped()
            settings.nineKey = it
            applyLanguage()
        }
        container.onReading = { index ->
            typed()
            endErase()
            val pinyin = pinyin
            if (pinyin != null) {
                composed(pinyin) { pinyin.lock(index) }
                refreshCandidates()
                // 锁定后所示字母以 ' 结尾：转到它前面那个字母。
                container.keyboardView.showCursorCharacter(pinyin.letters.trimEnd('\'').ifEmpty { proxy.contextBefore })
            }
        }
        container.actions.onClearLearnedWords = ::clearLearnedWords
        container.onRetryDictionary = { onRetryDictionary?.invoke() }
        container.onMorePinyin = {
            pinyin?.loadMore()
            refreshCandidates()
        }
        container.onToggleCandidateGrid = {
            setCandidateGrid(!isCandidateGridOpen && pinyin?.state?.candidates?.isNotEmpty() == true)
        }
        isCandidateGridOpen = false
        container.setCandidateGrid(false)
        lastRows = null
        lastShift = null
        readingsShown = null
        synchronizeField()
        refreshCandidates()
        reloadSettings()
        refreshKeys()
    }

    // MARK: - 键事件

    /** 抬起提交（onKey）。 */
    fun handleKey(keyID: String) {
        hideSwitchHint()
        endErase()
        if (keyID == FunctionKeyID.language) {
            setLanguage(if (language == InputLanguage.CHINESE) InputLanguage.ENGLISH else InputLanguage.CHINESE)
            offerSwitchHint()
            return
        }
        // R69.4 “重输”不碰正文：走在撤销和补字前面，没有拼音时什么也不做。
        if (keyID == FunctionKeyID.clear) {
            clearComposing()
            return
        }
        finishPendingCompletion()
        val change = pendingCorrection
        if (keyID == FunctionKeyID.delete && held.isEmpty() && change != null && matches(change)) {
            willPerformKey?.invoke(keyID)
            restore(change)
            didPerformKey?.invoke()
            container?.keyboardView?.backspace(proxy?.contextBefore)
            return
        }
        clearUndo()
        // 宿主回调可能还没到：按键前按当前上下文定大小写。
        syncAutoShift()
        val before = proxy?.contextBefore
        val tapped = contact
        contact = null
        if (before != contactContext || proxy?.documentID != contactDocument) wordContacts.clear()
        willPerformKey?.invoke(keyID)
        try {
            perform(keyID, tapped)
            if (keyID == FunctionKeyID.space) returnToLetters()
        } finally {
            didPerformKey?.invoke()
        }
    }

    private fun perform(keyID: String, tapped: Pair<String, String?>?) {
        val event = nineKeyEvent(keyID) ?: engine.handleKey(keyID, at = scheduler.now())
        val insertedFirst = event.insertedText?.firstOrNull()
        if (insertedFirst != null && (insertedFirst in 'a'..'z' || insertedFirst in 'A'..'Z')) lettersTyped += 1
        val neighbor = tapped?.takeIf { it.first == keyID }?.second?.first()
        // R41：改全角要赶在扣住、组词和上屏之前。
        if (event.deleteCount > 0) digitMark = null
        settleDigitMark(event.insertedText)
        if (isLoading && hold(event, keyID, neighbor)) {
            refreshKeys()
            return
        }
        if (!(isChinese && handlePinyin(event, keyID, neighbor, tapped))) {
            inputDirectly(event, keyID, tapped)
        }
        rememberDigitMark(event.insertedText)
        refreshKeys()
    }

    /**
     * R69：九宫格的键。字母键的事件带组内第二个字母（词库没载入时球也转去它），进引擎的却是数字，
     * 见 [handlePinyin]；'1' 组词时是分词，否则是顿号，走标点键的路。别的键返回 null。
     */
    private fun nineKeyEvent(keyID: String): InputEvent? {
        val digit = NineKey.digit(keyID) ?: return null
        return when {
            digit > '1' -> InputEvent(insertedText = NineKey.groups.getValue(digit)[1].toString())
            pinyin?.isComposing == true || held.isNotEmpty() -> InputEvent(insertedText = "'")
            else -> engine.handleKey("、", at = scheduler.now())
        }
    }

    /** 不经拼音的直接输入。 */
    private fun inputDirectly(event: InputEvent, keyID: String, tapped: Pair<String, String?>?) {
        val boundary = automaticBoundary
        val proxy = proxy
        if (boundary != null && proxy != null && (event.insertedText != null || event.deleteCount > 0)) {
            automaticBoundary = null
            if (boundary.first == proxy.contextBefore && boundary.second == proxy.documentID) {
                if (keyID == FunctionKeyID.space) {
                    // This manual press confirms the existing separator; it can now be
                    // the first of two actual spacebar presses for the shortcut.
                    spaceShortcut.shouldInsertPeriod(
                        boundary.first.dropLastGraphemes(1), scheduler.now(), traits.keyboardType,
                    )
                    return
                }
                if (event.insertedText in closingPunctuation) delete()
            }
        }
        // R30：只有空格键、只有光标前的这个词。补打扣住的键时不纠错、不出句号：打的是拼音，时间也不是按下的时间。
        val fix = if (!isReplaying && keyID == FunctionKeyID.space && event.insertedText == " ") correction() else null
        val typed = proxy?.contextBefore
        var period = false
        if (!isReplaying && keyID == FunctionKeyID.space && !isChinese && !traits.isPassword) {
            // 连按两次空格出句号：第一下之后正文里是纠正过的词。
            val current = if (fix != null && typed != null) typed.dropLastGraphemes(fix.deleteCount) + fix.insertText else typed
            period = spaceShortcut.shouldInsertPeriod(current, scheduler.now(), traits.keyboardType)
        } else {
            spaceShortcut.reset()
        }
        if (event.deleteCount > 0 || period) delete()
        if (fix != null && typed != null && proxy != null) {
            applyCorrection(fix, typed, proxy)
        } else {
            event.insertedText?.let { insert(if (period) ". " else it) }
        }
        // R33：按下前就知道没有东西可删，球不动。
        if (!isReplaying && keyID == FunctionKeyID.delete && event.deleteCount > 0 && typed != "") {
            container?.keyboardView?.backspace(proxy?.contextBefore)
        }
        val new = if (tapped != null && tapped.first == keyID) proxy?.contextBefore else null
        val prefix = CandidateEngine.currentWord(new)
        if (tapped != null && prefix != null) {
            tapped.second?.let { wordContacts[prefix.graphemeCount() - 1] = it }
            contactContext = new
            contactDocument = proxy?.documentID
            if (wordContacts.isNotEmpty()) candidateContextSnapshot = null
        } else {
            contactContext = null
            wordContacts.clear()
        }
        if (event.openSettings) toggleSettingsPanel()
        refreshCandidates()
    }

    private val correctionAllowed: Boolean
        get() {
            val proxy = proxy ?: return false
            val type = traits.keyboardType
            val rejected = rejectedCorrection
            return !isChinese && settings.autoCorrect && !traits.isPassword && !traits.noSuggestions &&
                type.addressShortcuts == null && !type.prefersNumbers &&
                !(rejected != null && proxy.contextBefore == rejected.first && proxy.documentID == rejected.second)
        }

    private val nearbyKeys: Map<Int, String>
        get() = if (proxy?.contextBefore == contactContext && proxy?.documentID == contactDocument) {
            HashMap(wordContacts)
        } else {
            emptyMap()
        }

    private fun correction(): CandidateItem? {
        if (!correctionAllowed) return null
        return candidates?.correction(proxy?.contextBefore, proxy?.contextAfter, nearbyKeys, settings.keptWords)
    }

    private fun applyCorrection(fix: CandidateItem, typed: String, proxy: TypistTextProxy) {
        isEditingCandidate = true
        delete(fix.deleteCount)
        undo = CandidateUndo(
            typed.suffixGraphemes(fix.deleteCount), "", proxy.contextBefore.orEmpty(), proxy.contextAfter,
            proxy.documentID, isCorrection = true,
        )
        insert(fix.insertText + " ")
        updateUndo(fix.insertText + " ")
        pendingCorrection = undo
        isEditingCandidate = false
    }

    private fun holdShift(held: Boolean, slidToLetter: Boolean = false) {
        if (!engine.holdShift(held, slidToLetter)) return
        refreshKeys()
    }

    /** 把当前位置是否需要大写告诉状态机，由它点亮或熄灭 Shift。 */
    private fun syncAutoShift() {
        val context = proxy?.contextBefore
        val type = traits.autocapitalizationType
        // 全大写与正文无关：不需要上下文，位置按打过的字母数算，迟到的上下文不影响。
        val allCaps = type == AutocapitalizationType.ALL_CHARACTERS
        val wanted = !isChinese && traits.keyboardType.addressShortcuts == null && (allCaps || context != null) &&
            AutoCapitalize.shouldCapitalize(context, type)
        val position = if (allCaps) "${proxy?.documentID}\u0000$lettersTyped"
        else context?.let { "${proxy?.documentID}\u0000$it\u0000${proxy?.contextAfter.orEmpty()}" }
        if (engine.setAutoCapitalize(wanted, position)) refreshKeys()
    }

    /** 数字/符号页打完空格回字母页；数字类输入框除外。 */
    private fun returnToLetters() {
        if (engine.page == KeyboardPage.LETTERS || traits.keyboardType.prefersNumbers) return
        engine.handleKey(FunctionKeyID.letters, at = scheduler.now())
        refreshKeys()
        refreshCandidates()
    }

    /** 强制重发 rows 与 Shift 灯并更新缓存（例如试打页重放直接改过视图后恢复）。 */
    fun refreshLayoutRows() {
        lastRows = null
        lastShift = null
        refreshKeys()
    }

    /** rows 与 Shift 灯统一刷新：语言与组词状态也取自当前会话；内容没变就不重复下发。 */
    private fun refreshKeys() {
        val container = container ?: return
        val composing = isChinese && (pinyin?.isComposing == true || held.isNotEmpty())
        val rows = KeyboardLayout.rows(engine.page, engine.shift, language, composing, nineKeyActive)
        if (rows != lastRows) {
            lastRows = rows
            container.setRows(rows)
        }
        if (engine.shift != lastShift) {
            lastShift = engine.shift
            container.setShiftState(engine.shift)
        }
    }

    // MARK: - 字球计步（R34）
    // 改正文只经过这里（拼音上屏除外：见 commitPinyin 和 paste）。球在 refreshCandidates 里一次走到位。

    private fun step(count: Int) {
        column = (column + count).mod(19)
    }

    private fun replacingUnknown() {
        // 打字盖掉了选区（或上下文本来就未知）：先前看到的文字不再作数。
        if (proxy?.contextBefore == null) contextSeen = null
    }

    private fun insert(text: String) {
        replacingUnknown()
        proxy?.insertText(text)
        if (text.isNotEmpty()) KeyboardPerfTrace.mark(KeyboardPerfEvent.TEXT_COMMIT)
        val newline = text.indexOfLast { it.toString().isNewline }
        if (newline >= 0) column = 0
        step(text.substring(newline + 1).graphemeCount())
    }

    private fun delete(count: Int = 1) {
        val proxy = proxy ?: return
        // 删之前就知道前面是空的：什么也没删。
        val empty = proxy.contextBefore == ""
        if (count == 1) proxy.deleteBackward() else proxy.deleteBackward(count)
        if (empty) return
        if (proxy.contextBefore == "") column = 0 else step(-count)
    }

    private fun moveCaret(steps: Int): Int {
        val proxy = proxy ?: return 0
        val count = abs(steps)
        // 知道光标那一侧剩下多少字时，只走那么多。
        val there = if (steps < 0) {
            proxy.contextBefore?.let { if (it.dropLastGraphemes(count).isEmpty()) it.graphemeCount() else count }
        } else {
            proxy.contextAfter?.graphemes()?.take(count)?.size
        } ?: count
        // Pressing the ball or dragging against a known boundary is not an edit.
        if (there == 0) return 0
        clearUndo()
        automaticBoundary = null
        spaceShortcut.reset()
        contactContext = null
        digitMark = null
        val moved = if (steps < 0) -there else there
        proxy.moveCursor(steps)
        step(moved)
        if (steps < 0 && proxy.contextBefore == "") column = 0
        return moved
    }

    private inline fun composed(pinyin: PinyinEngine, change: () -> Unit) {
        val length = pinyin.rawInput.length
        change()
        step(pinyin.rawInput.length - length)
    }

    private fun followField() {
        if (proxy?.documentID == columnDocument) return
        columnDocument = proxy?.documentID
        endErase()
        column = 0
        contextSeen = null
    }

    // MARK: - 中文

    val language: InputLanguage
        get() = if (traits.isPassword) InputLanguage.ENGLISH else fieldLanguage ?: settings.language
    private val isLoading: Boolean get() = pinyin == null && dictionary == DictionaryStatus.PREPARING
    /** 加载中的中文还是中文：不出英文候选、不自动大写。 */
    private val isChinese: Boolean get() = language == InputLanguage.CHINESE && (pinyin != null || isLoading)
    /** R69：设置开了、在打中文、输入框不强制英文才是九宫格；引擎的方案和键盘的排版都看它。 */
    private val nineKeyActive: Boolean get() = settings.nineKey && isChinese && !isEnglishField
    private val mayLearn: Boolean get() = !traits.isPassword && !traits.noPersonalizedLearning

    /** 切换语言：未完成的拼音按字母上屏。网址等强制英文的输入框里只改当前输入框。 */
    private fun setLanguage(new: InputLanguage) {
        endErase()
        if (new != InputLanguage.CHINESE) keptComposition = null
        finishPendingCompletion()
        clearUndo()
        commitAsTyped()
        digitMark = null
        if (fieldLanguage != null) fieldLanguage = new else settings.language = new
        automaticBoundary = null
        spaceShortcut.reset()
        applyLanguage()
    }

    private fun applyLanguage() {
        configurePinyin()
        // 按语言键时扣住的字母已经上屏；走到这里还扣着的，是换到了强制英文的输入框。
        if (language != InputLanguage.CHINESE) held.clear()
        if (!isChinese) pinyin?.reset()
        container?.setLanguage(language)
        onLanguageChanged?.invoke(language)
        lastNumeric = null
        refreshCandidates()
    }

    /** 字段限制与用户设置交给引擎；方案有变化时组合作废。 */
    private fun configurePinyin() {
        val pinyin = pinyin ?: return
        pinyin.fieldAllowsLearning = mayLearn
        pinyin.configure(settings.learnsWords, settings.fuzzyPinyin, nineKeyActive)
    }

    /** R39 点地球键切了语言、候选栏又空着时，提示长按换输入法。 */
    private fun offerSwitchHint() {
        val container = container ?: return
        if (settings.switchHintCount >= 3 || !container.canHoldToSwitch || !container.showSwitchHint()) return
        settings.switchHintCount++
        switchHintExpiry = scheduler.schedule(2.5) { hideSwitchHint() }
    }

    private fun hideSwitchHint() {
        switchHintExpiry?.cancel()
        switchHintExpiry = null
        container?.hideSwitchHint()
    }

    /** R39 长按地球键换了输入法：以后不再提示。 */
    fun didHoldSwitchKey() {
        settings.switchHintCount = 3
        hideSwitchHint()
    }

    private fun showDictionaryStatus() {
        val missing = language == InputLanguage.CHINESE && pinyin == null
        container?.setDictionaryStatus(dictionary.takeIf { missing && it != DictionaryStatus.READY })
    }

    /** R42.5 引擎还没好就排在加载后面；没有引擎不能算清掉了。 */
    fun clearLearnedWords(done: (Boolean) -> Unit = {}) {
        keptComposition = null
        settings.forgetKeptWords()
        val clear = {
            val cleared = pinyin?.clearLearnedWords() == true
            if (cleared) refreshCandidates()
            done(cleared)
        }
        val load = loadDictionary
        if (pinyin != null || load == null) clear() else load(clear)
    }

    private fun setCandidateGrid(open: Boolean) {
        if (isCandidateGridOpen == open) return
        isCandidateGridOpen = open
        container?.setCandidateGrid(open)
    }

    fun closeCandidateGrid() = setCandidateGrid(false)

    /** 拼音组合优先处理按键；返回 false 时走与英文相同的直接输入。 */
    private fun handlePinyin(
        event: InputEvent, keyID: String, neighbor: Char?, tapped: Pair<String, String?>? = null,
    ): Boolean {
        val pinyin = pinyin ?: return isLoading && commitPunctuation(event, tapped)
        val composing = pinyin.isComposing
        if (composing && event.deleteCount > 0) {
            deleteComposed(pinyin)
            if (!pinyin.isComposing) deleteRepeatPinyinDone = true
            refreshCandidates()
            return true
        }
        val text = event.insertedText ?: return false
        val character = text.firstGrapheme() ?: return false
        val asciiLetter = character.singleOrNull() in ('a'..'z') || character.singleOrNull() in ('A'..'Z')
        if ((asciiLetter || (composing && character == "'")) && (composing || character.singleOrNull() in 'a'..'z')) {
            if (!composing) {
                compositionStart = proxy?.contextBefore to proxy?.documentID
                pinyin.fieldAllowsLearning = mayLearn // [pinyin] may have been assigned after the field started.
            }
            pinyinNeighbors = neighbors(pinyin.rawInput.length) + neighbor
            // R69：九宫格的字母键进引擎的是数字，事件里带的是组内第二个字母；'1' 仍是分词。
            composed(pinyin) { pinyin.type(NineKey.digit(keyID)?.takeIf { it > '1' } ?: character.lowercase()[0]) }
            refreshCandidates()
            return true
        }
        if (composing) {
            when (keyID) {
                FunctionKeyID.`return` -> commitPinyin(typedLetters(pinyin.letters))
                else -> {
                    val raw = pinyin.rawInput
                    val letters = pinyin.letters
                    val comment = pinyin.state.comment
                    val learned = englishFirst == null
                    val converted = commitFirst(pinyin)
                    val mark = if (keyID == FunctionKeyID.space) "" else ChinesePunctuation.convert(text, converted)
                    commitConverted(converted, letters, mark, learned, raw)
                    // R69.5 空格上屏：敲出末字拼音的首字母。全键盘没有注释，不敲。
                    if (keyID == FunctionKeyID.space && !isReplaying) {
                        lastSyllableInitial(comment)?.let { container?.keyboardView?.animateCompletionCharacter(it) }
                    }
                }
            }
            return true
        }
        return commitPunctuation(event, tapped)
    }

    /** R69.5：首选注释（完整拼音）末一个音节的首字母；没有注释返回 null。 */
    private fun lastSyllableInitial(comment: String): String? =
        comment.split(' ').filter { it.isNotEmpty() }.lastOrNull()?.firstOrNull()?.toString()

    /** R69.4 “重输”：清掉未上屏的拼音或扣住的键，不碰正文；没有拼音时什么也不做。 */
    private fun clearComposing() {
        val pinyin = pinyin
        if (pinyin != null && pinyin.isComposing) composed(pinyin) { pinyin.reset() }
        else if (held.isNotEmpty()) held.clear()
        else return
        refreshCandidates()
        container?.keyboardView?.showCursorCharacter(proxy?.contextBefore.takeUnless { traits.isPassword })
    }

    /** 没在组词时的中文标点：非 ASCII、非字母、非数字的单字符走 commitPinyin（R41 半角除外）。 */
    private fun commitPunctuation(event: InputEvent, tapped: Pair<String, String?>?): Boolean {
        val text = event.insertedText ?: return false
        if (text.length != 1) return false
        if (text.isASCII || text.isLetter || text.isNumber) return false
        val punctuation = ChinesePunctuation.convert(text, proxy?.contextBefore)
        if (punctuation != text && punctuation.length == 1) {
            // R41 数字后先上半角：保持现有直输路径。
            inputDirectly(event.copy(insertedText = punctuation), text, tapped)
            return true
        }
        commitPinyin(punctuation, typed = punctuation)
        return true
    }

    /** R33.5：球对准组合里剩下的最后一个字母；组合删空后回到正文。 */
    private fun deleteComposed(pinyin: PinyinEngine) {
        composed(pinyin) { pinyin.deleteBackward() }
        container?.keyboardView?.backspace(pinyin.letters.trimEnd('\'').ifEmpty { proxy?.contextBefore })
    }

    /** 空格取首选：可能是英文词（R31.4）。 */
    private fun commitFirst(pinyin: PinyinEngine): String = englishFirst ?: pinyin.commitFirst()

    // 没有原候选时纠错会排在最前，空格也不能上它（R21.2）。
    private val englishFirst: String?
        get() = pinyinShown.firstOrNull()?.takeIf { it.index == null && it.correction == null }?.word

    /** 拼音转换上屏，并给出「恢复 <拼音>」（R43）。[learned]：经 librime 上屏，可能刚记住了词。
     *  R69：[letters] 是候选栏所示的字母，[raw] 是交给引擎的原文；全键盘两者相同。 */
    private fun commitConverted(
        converted: String, letters: String, mark: String = "", learned: Boolean, raw: String = letters,
    ) {
        val kept = neighbors(raw.length)
        if (mark.isEmpty()) container?.keyboardView?.clearPrintedDie()
        commitPinyin(converted + mark, typed = mark)
        // R43.4 原样上屏的不给恢复；密码框里不把拼音显示出来。
        val proxy = proxy
        if (converted == letters || converted == typedLetters(letters) || proxy == null || traits.isPassword) return
        clearUndo()
        undo = CandidateUndo(
            letters, "", "", proxy.contextAfter, proxy.documentID,
            pinyin = Converted(kept, mark.graphemeCount(), learned && pinyin?.learns == true, raw),
        )
        updateUndo(converted + mark)
    }

    /** R69：按原文进正文的拼音。九宫格里 ' 是锁定读法时引擎加的，用户没打过，不进正文；全键盘的是用户打的，照留。 */
    private fun typedLetters(letters: String): String = if (nineKeyActive) letters.replace("'", "") else letters

    /** 下一个要写的是数字或空格就保留半角，别的先把标点改成全角（R41）。 */
    private fun settleDigitMark(next: String?) {
        val pending = digitMark ?: return
        val first = next?.firstOrNull() ?: return
        digitMark = null
        val proxy = proxy ?: return
        if (first in '0'..'9' || first == ' ' || proxy.contextBefore != pending.context ||
            proxy.documentID != pending.document
        ) return
        swapLast(pending.full)
    }

    private fun rememberDigitMark(text: String?) {
        val context = proxy?.contextBefore
        if (!isChinese || text == null || text.length != 1 || context == null) return
        val before = context.dropLast(1)
        val written = ChinesePunctuation.convert(text, before)
        if (written == text || (written != "," && written != "." && written != ":")) return
        if (!context.endsWith(written) || !ChinesePunctuation.isRevisable(written, before)) return
        digitMark = DigitMark(written, text, context, proxy?.documentID)
    }

    /** 换掉光标前的最后一个字。 */
    private fun swapLast(text: String) {
        isEditingCandidate = true
        delete()
        insert(text)
        isEditingCandidate = false
        // 这是自己改的：扣住的键不能当成光标移动过而丢掉。
        if (held.isNotEmpty()) heldStart = proxy?.contextBefore to proxy?.documentID
    }

    private fun neighbors(count: Int) = List(count) { pinyinNeighbors.getOrNull(it) }

    private fun mixed(composition: PinyinEngine.State): List<EnglishMix.Entry> {
        val letters = pinyin?.rawInput.orEmpty()
        // 已经选掉一部分（预编辑里有汉字）时不给英文。
        val untouched = composition.preedit.isNotEmpty() && composition.preedit.all { it.code < 128 } &&
            '\'' !in letters
        // R69.9：九宫格打的数字对不出英文词，也不做邻键纠错。
        val offers = (if (untouched && !nineKeyActive) candidates?.englishOffers(letters) else null) ?: EnglishMix.Offers()
        var shown = EnglishMix.merge(letters, composition.candidates, offers)
        val found = pinyin?.corrections(neighbors(letters.length)) ?: return shown
        // 后面同样的原候选（只转换了前几个音节的）不再列一遍。
        shown = shown.filterNot { entry -> (entry.index ?: -1) >= found.at && found.items.any { it.word == entry.word } }
        // R21.5：排在原有整串候选之后；正好在这个位置的英文词留在前面。
        val last = shown.indexOfFirst { it.index == found.at - 1 }
        var place = if (last < 0) shown.size else last + 1
        while (place < shown.size && shown[place].index == null) place++
        return shown.take(place) + found.items.map { EnglishMix.Entry(it.word, null, it) } + shown.drop(place)
    }

    /** [typed] 是随这次上屏新打的标点；拼音字母在敲下时已经走过格。 */
    private fun commitPinyin(text: String, typed: String = "") {
        pinyin?.reset()
        willPerformKey?.invoke("")
        isEditingCandidate = true
        replacingUnknown()
        proxy?.insertText(text)
        if (text.isNotEmpty()) KeyboardPerfTrace.mark(KeyboardPerfEvent.TEXT_COMMIT)
        step(typed.graphemeCount())
        isEditingCandidate = false
        didPerformKey?.invoke()
        lastCommit = text
        refreshCandidates()
    }

    /** 光标移动或换了输入框就放弃组合。宿主可能稍后才报告上一次上屏的文字，那不算移动。 */
    private fun discardMovedComposition() {
        dropHeldIfMoved()
        val pinyin = pinyin ?: return
        val start = compositionStart ?: return
        if (!pinyin.isComposing) return
        val anchor = anchor(start)
        if (anchor == null) pinyin.reset() else compositionStart = anchor
    }

    /** 光标还在 [start] 处则返回它（远端输入框可能开始组词后才给上下文，这时补上）；移动过返回 null。 */
    private fun anchor(start: Pair<String?, UUID?>): Pair<String?, UUID?>? {
        val context = proxy?.contextBefore
        val sameDocument = proxy?.documentID == start.second
        if (sameDocument && start.first == null) return context to start.second
        return start.takeIf {
            sameDocument &&
                (context == start.first || (lastCommit.isNotEmpty() && context?.endsWith(lastCommit) == true))
        }
    }

    // MARK: - 引擎加载（R42）

    private sealed interface Held {
        class Key(val event: InputEvent, val id: String, val neighbor: Char?) : Held
        /** 左滑删拼音：抹掉末尾这么多个字母。 */
        class Erase(val count: Int) : Held
        object DeleteTouch : Held
        class DeleteRepeat(val heldFor: Double) : Held
    }

    /** 加载中扣住的按键：从第一个拼音字母起按顺序排队，加载结束后补打。 */
    private val held = ArrayList<Held>()
    private var heldStart: Pair<String?, UUID?>? = null
    private var isReplaying = false
    private var isDismissed = false

    /** 扣住了就返回 true。不上字也不删字的键（Shift、翻页、设置）照常处理。 */
    private fun hold(event: InputEvent, keyID: String, neighbor: Char?): Boolean {
        if (language != InputLanguage.CHINESE || (event.insertedText == null && event.deleteCount <= 0)) return false
        if (held.isEmpty()) {
            val first = event.insertedText?.firstOrNull() ?: return false
            if (first !in 'a'..'z') return false
            heldStart = proxy?.contextBefore to proxy?.documentID
        }
        held.add(Held.Key(event, keyID, neighbor))
        if (event.deleteCount > 0) container?.keyboardView?.backspace(heldText)
        refreshCandidates()
        return true
    }

    /** 扣住的键打出来的样子，显示在预编辑里。 */
    private val heldText: String
        get() = held.fold("") { text, key ->
            when (key) {
                is Held.Key -> (if (key.event.deleteCount > 0) text.dropLast(1) else text) +
                    key.event.insertedText.orEmpty()
                is Held.Erase -> text.dropLast(key.count)
                is Held.DeleteRepeat -> text.dropLast(1)
                Held.DeleteTouch -> text
            }
        }

    /** [heldText] 末尾还在组词的那段拼音。 */
    private val heldLetters: String get() = heldText.takeLastWhile { it in 'a'..'z' || it in 'A'..'Z' || it == '\'' }

    private fun takeHeld() = held.toList().also { held.clear() }

    /** [asTyped]：没有引擎可用（加载失败，或换语言时还没加载完），按直接输入上屏，一个字母不丢。 */
    private fun replay(keys: List<Held>, asTyped: Boolean) {
        if (keys.isEmpty()) return
        isReplaying = true
        try {
            for (key in keys) {
                when (key) {
                    is Held.Key -> {
                        clearUndo()
                        willPerformKey?.invoke(key.id)
                        settleDigitMark(key.event.insertedText)
                        didPerformKey?.invoke()
                        willPerformKey?.invoke(key.id)
                        if (asTyped || !isChinese || !handlePinyin(key.event, key.id, key.neighbor)) {
                            inputDirectly(key.event, key.id, null)
                        }
                        didPerformKey?.invoke()
                        rememberDigitMark(key.event.insertedText)
                    }
                    is Held.Erase -> {
                        val composer = pinyin
                        if (!asTyped && composer != null) {
                            composed(composer) { repeat(key.count) { composer.deleteBackward() } }
                        } else {
                            willPerformKey?.invoke(FunctionKeyID.delete)
                            delete(key.count)
                            didPerformKey?.invoke()
                        }
                    }
                    Held.DeleteTouch -> {
                        deleteRepeatPinyinDone = false
                        lastRepeatBefore = null
                    }
                    is Held.DeleteRepeat -> deleteRepeat(key.heldFor)
                }
            }
        } finally {
            isReplaying = false
            refreshKeys()
        }
    }

    /** 要在拼音之后放别的东西（换语言、粘贴）：组合按所示字母上屏，扣住的键也是。 */
    private fun commitAsTyped() {
        pinyin?.let { if (it.isComposing) commitPinyin(typedLetters(it.letters)) }
        replay(takeHeld(), asTyped = true)
    }

    /** 与组合一样：光标移动或换了输入框就丢掉。 */
    private fun dropHeldIfMoved() {
        val start = heldStart ?: return
        if (held.isEmpty()) return
        val anchor = anchor(start)
        if (anchor == null) held.clear() else heldStart = anchor
    }

    /** 加载结束：引擎到手或确定没有引擎。 */
    private fun finishLoading() {
        dropHeldIfMoved()
        replay(takeHeld(), asTyped = pinyin == null)
        refreshCandidates()
        if (!isDismissed) restoreKeptComposition()
    }

    /** 长按退格连删（onDeleteRepeat）：按住满 1 秒起按词删除。 */
    fun handleDeleteRepeat() {
        val now = scheduler.now()
        deleteRepeat(heldFor = now - (deleteDownAt ?: now.also { deleteDownAt = it }))
    }

    private fun deleteRepeat(heldFor: Double) {
        digitMark = null
        clearUndo()
        if (held.isNotEmpty()) {
            held.add(Held.DeleteRepeat(heldFor))
            vibrate()
            container?.keyboardView?.backspace(heldText)
            refreshCandidates()
            return
        }
        val pinyin = pinyin
        if (pinyin != null && pinyin.isComposing) {
            deleteComposed(pinyin)
            vibrate()
            if (!pinyin.isComposing) deleteRepeatPinyinDone = true
            refreshCandidates()
            return
        }
        // 本次长按删完拼音后停住，不接着删正文。
        if (deleteRepeatPinyinDone) return

        val before = proxy?.contextBefore
        val count = deleteRepeatCount(before, wordMode = heldFor >= 1.0 && before != lastRepeatBefore)
        if (count <= 0) return
        willPerformKey?.invoke(FunctionKeyID.delete)
        delete(count)
        lastRepeatBefore = before
        if (before?.isEmpty() != true) vibrate()
        if (before != "") container?.keyboardView?.backspace(proxy?.contextBefore)
        refreshCandidates()
        didPerformKey?.invoke()
    }

    /** R29: [words] words back from the caret are selected; nothing is touched yet. */
    private fun slideDelete(words: Int) {
        val proxy = proxy ?: return
        typed()
        val slide = slide ?: run {
            finishPendingCompletion()
            clearUndo()
            // 扣着键时能删的只有末尾的拼音：它前面的还没上屏。
            val composing = if (held.isNotEmpty()) heldLetters else pinyin?.takeIf { it.isComposing }?.letters
            Slide(proxy.contextBefore, proxy.contextAfter, proxy.documentID, composing).also { slide = it }
        }
        if (slide.stale) return
        var steps = 0
        var text = ""
        if (slide.pinyin != null) {
            // The whole composition is one step.
            if (words > 0 && slide.pinyin.isNotEmpty()) {
                steps = 1
                text = slide.pinyin
            }
        } else {
            var rest = slide.before.orEmpty()
            while (steps < words && rest.isNotEmpty()) {
                rest = rest.dropLastGraphemes(deleteRepeatCount(rest, wordMode = true))
                steps++
            }
            text = slide.before.orEmpty().substring(rest.length)
        }
        if (steps != slide.steps) vibrate()
        slide.steps = steps
        slide.text = text
        container?.showDeleteSelection(
            when {
                text.isEmpty() -> null
                traits.isPassword -> "•".repeat(text.graphemeCount())
                else -> text
            },
            steps = if (traits.isPassword || slide.pinyin != null) 0 else steps,
        )
    }

    /** 正文被整段改动：自动空格、连按空格和落点记录作废。 */
    private fun forgetTyping() {
        automaticBoundary = null
        spaceShortcut.reset()
        contactContext = null
        wordContacts.clear()
    }

    private fun endSlide(delete: Boolean) {
        val done = slide ?: return
        slide = null
        container?.showDeleteSelection(null)
        if (!delete || done.stale || done.steps == 0) return
        if (done.pinyin != null) {
            if (held.isEmpty()) pinyin?.let { composed(it) { it.reset() } }
            else held.add(Held.Erase(done.pinyin.length))
            refreshCandidates()
            return
        }
        val proxy = proxy ?: return
        if (proxy.contextBefore != done.before || proxy.contextAfter != done.after || proxy.documentID != done.document) return
        willPerformKey?.invoke(FunctionKeyID.delete)
        isEditingCandidate = true
        delete(done.text.graphemeCount())
        isEditingCandidate = false
        forgetTyping()
        candidateContextSnapshot = null
        container?.keyboardView?.backspace(proxy.contextBefore)
        didPerformKey?.invoke()
        syncAutoShift()
        refreshCandidates()
        val before = proxy.contextBefore
        if (traits.isPassword || before == null) return
        undo = CandidateUndo(done.text, "", before, proxy.contextAfter, proxy.documentID)
        container?.showCandidateUndo(done.text.replace("\n", "⏎")) { restoreCandidate() }
        undoExpiry = scheduler.schedule(6.0) { clearUndo() }
    }

    // MARK: - 双击字球删除（R63）

    /** This delete drag. The text before the caret is read at once, so it needs no record. */
    private class Erasing(val document: UUID?, var before: String?) {
        var count = 0
        var deleted = false
        /** True: this drag only takes pinyin letters (and gives them back), never the text. */
        var pinyin = false
        val letters = ArrayList<String>()
        val erased = ArrayList<String>()
    }

    private var erase: Erasing? = null

    private fun endErase() {
        container?.keyboardView?.endErase()
    }

    private fun startErasing() {
        finishPendingCompletion()
        erase = Erasing(proxy?.documentID, proxy?.contextBefore)
        vibrate()
        showErasing()
    }

    /** Every way out ends here; what was deleted and not put back gets one undo. */
    private fun finishErasing() {
        val done = erase ?: return
        erase = null
        container?.showCursorMode(false)
        val proxy = proxy ?: return
        if (done.erased.isEmpty() || traits.isPassword || proxy.documentID != done.document) return
        undo = CandidateUndo(done.erased.asReversed().joinToString(""), "", "", proxy.contextAfter, proxy.documentID)
        updateUndo("")
    }

    private fun showErasing() {
        container?.showEraseMode(if (traits.isPassword) 0 else erase?.count ?: 0)
    }

    private fun eraseBy(steps: Int) {
        val erase = erase ?: return
        // 扣着的键还没进引擎：拖动无效。
        if (held.isNotEmpty()) return
        for (step in 0 until abs(steps)) {
            if (!(if (steps < 0) eraseBackward(erase) else putBack(erase))) break
            erase.count += if (steps < 0) 1 else -1
            vibrate()
        }
        showErasing()
    }

    private fun eraseBackward(erase: Erasing): Boolean {
        val composing = pinyin?.takeIf { it.isComposing }
        if (composing != null) {
            erase.pinyin = true
            val old = composing.rawInput
            composed(composing) { composing.deleteBackward() }
            erase.letters.add(old.drop(composing.rawInput.length))
            showErasedPinyin(composing)
            return true
        }
        if (erase.pinyin) return false
        val proxy = proxy ?: return false
        val before = proxy.contextBefore
        if (before == "") return false
        if (!erase.deleted) {
            erase.deleted = true
            typed()
            clearUndo()
            keptComposition = null
            forgetTyping()
            digitMark = null
        }
        // 有选区或应用不给前文：退化为退格，不能放回（R63.5）。
        val character = before?.lastGrapheme()
        if (character != null) erase.erased.add(character) else erase.erased.clear()
        editErasing(erase) {
            replacingUnknown()
            delete()
        }
        return true
    }

    private fun putBack(erase: Erasing): Boolean {
        if (erase.pinyin) {
            val composer = pinyin ?: return false
            val letters = erase.letters.removeLastOrNull() ?: return false
            composed(composer) { composer.restore(composer.rawInput + letters) }
            showErasedPinyin(composer)
            return true
        }
        val character = erase.erased.removeLastOrNull() ?: return false
        editErasing(erase) { insert(character) }
        return true
    }

    private fun editErasing(erase: Erasing, edit: () -> Unit) {
        willPerformKey?.invoke(FunctionKeyID.delete)
        isEditingCandidate = true
        edit()
        isEditingCandidate = false
        erase.before = proxy?.contextBefore
        didPerformKey?.invoke()
        candidateContextSnapshot = null
        refreshCandidates()
        container?.keyboardView?.showCursorCharacter(proxy?.contextBefore.takeUnless { traits.isPassword })
    }

    private fun showErasedPinyin(composer: PinyinEngine) {
        refreshCandidates()
        container?.keyboardView?.showCursorCharacter(composer.letters.trimEnd('\'').ifEmpty { proxy?.contextBefore })
    }

    /**
     * R32.1: shows the paste button for [seconds]. [done] is told when it was used, or when
     * typing dismissed it; a button that only timed out or was covered tells nothing.
     */
    fun offerPaste(preview: String?, seconds: Double, text: () -> String?, done: () -> Unit) {
        val container = container ?: return
        if (pinyin?.isComposing == true || held.isNotEmpty()) return
        clearUndo()
        withdrawPaste()
        pasteDone = done
        pasteExpiry = scheduler.schedule(seconds) { withdrawPaste() }
        container.showPaste(preview) {
            val value = text()
            typed()
            if (value != null) paste(value)
        }
    }

    fun withdrawPaste() {
        if (pasteDone == null) return
        pasteExpiry?.cancel()
        pasteExpiry = null
        pasteDone = null
        container?.showCandidateUndo(null) {}
    }

    private fun typed() {
        pasteDone?.invoke()
        withdrawPaste()
    }

    /** R32: [value] goes in at the caret as one insertion with one undo step. */
    fun paste(value: String) {
        val proxy = proxy ?: return
        endErase()
        finishPendingCompletion()
        typed()
        replay(takeHeld(), asTyped = true)
        clearUndo()
        settleDigitMark(value)
        isEditingCandidate = true
        pinyin?.takeIf { it.isComposing }?.let {
            // Unfinished pinyin (from the list only) goes in as typed, as with Return.
            proxy.insertText(typedLetters(it.letters))
            it.reset()
        }
        val readable = proxy.contextBefore != null
        insert(value)
        isEditingCandidate = false
        forgetTyping()
        candidateContextSnapshot = null
        syncAutoShift()
        refreshCandidates()
        val before = proxy.contextBefore
        if (!readable || before == null || !before.endsWith(value)) return
        undo = CandidateUndo("", value, before, proxy.contextAfter, proxy.documentID)
        container?.showCandidateUndo("") { restoreCandidate() }
        undoExpiry = scheduler.schedule(6.0) { clearUndo() }
    }

    private fun deleteRepeatCount(before: String?, wordMode: Boolean): Int {
        if (before.isNullOrEmpty() || !wordMode) return 1
        if (before.lastGrapheme()!!.isNewline) return 1
        val lastNewline = before.indexOfLast { it.toString().isNewline }
        val line = if (lastNewline >= 0) before.substring(lastNewline + 1) else before
        val lineGraphemes = line.graphemes()
        val spaces = lineGraphemes.takeLastWhile { it.isWhitespace }.size
        if (spaces == lineGraphemes.size) return spaces
        val wordEnd = line.length - lineGraphemes.takeLast(spaces).sumOf { it.length }
        val last = lineGraphemes[lineGraphemes.size - 1 - spaces]
        if (!last.isLetter && !last.isNumber) return 1
        val breaks = java.text.BreakIterator.getWordInstance()
        breaks.setText(line)
        val start = breaks.preceding(wordEnd).takeIf { it != java.text.BreakIterator.DONE } ?: 0
        return maxOf(1, line.substring(start).graphemeCount())
    }

    /** 输入框变化 → 按其特性重置页面与语言。Pass [force] when a new input session starts. */
    fun synchronizeField(force: Boolean = false) {
        container?.setReturnFace(proxy?.returnFace ?: "⏎")
        val new = traits
        container?.setSecureField(new.isPassword)
        // Auto-capitalisation may change while typing; it does not make a new field.
        val field = new.copy(autocapitalizationType = AutocapitalizationType.SENTENCES)
        if (!force && field == lastTraits) return
        automaticBoundary = null
        lastTraits = field
        val type = new.keyboardType
        isEnglishField = new.isPassword || type.prefersNumbers || type == KeyboardType.URL ||
            type == KeyboardType.EMAIL_ADDRESS || type == KeyboardType.ASCII_CAPABLE
        fieldLanguage = if (isEnglishField) InputLanguage.ENGLISH else null
        applyLanguage()
        spaceShortcut.reset()
        engine.reset()
        if (type.prefersNumbers) engine.handleKey(FunctionKeyID.numbers, at = scheduler.now())
        syncAutoShift()
        refreshKeys()
    }

    /** 宿主文本变化（文字、光标、选区）→ 旧候选失效，按新上下文重算。 */
    fun textDidChange() {
        if (isEditingCandidate) return
        followField()
        val seen = contextSeen
        if (undo != null && !undoMatches) clearUndo()
        digitMark?.let {
            if (proxy?.contextBefore != it.context || proxy?.documentID != it.document) digitMark = null
        }
        slide?.let {
            if (proxy?.contextBefore != it.before || proxy?.documentID != it.document) {
                it.stale = true
                container?.showDeleteSelection(null)
            }
        }
        // R63: the app changed the text under the delete drag; nothing is left to put back.
        erase?.let { if (proxy?.contextBefore != it.before) it.erased.clear() }
        automaticBoundary?.let {
            if (proxy?.contextBefore != it.first || proxy?.documentID != it.second) automaticBoundary = null
        }
        if ((pendingText.isNotEmpty() || completionAnimationActive) && !completionContextMatches) stopCompletion()
        synchronizeField()
        discardMovedComposition()
        // R34.10：应用清空了输入框（发送、清除按钮）。要看到从有到无，迟到的空不算。
        if (!seen.isNullOrEmpty() && proxy?.contextBefore == "" && proxy?.contextAfter.isNullOrEmpty() &&
            pinyin?.isComposing != true
        ) column = 0
        refreshCandidates()
    }

    // MARK: - 候选

    private fun cancelPrediction() {
        predictionTask?.cancel()
        predictionTask = null
        predictionGeneration++
    }

    private fun hideCandidates() {
        cancelPrediction()
        candidateItems = emptyList()
        candidateContextSnapshot = null
        lastNumeric = null
        container?.setCandidateItems(emptyList(), null)
    }

    /** 只给候选栏符号快捷项用：一次上屏，成对时光标停在中间，不留撤销。 */
    private fun insertSymbolShortcut(text: String) {
        proxy ?: return
        stopCompletion()
        spaceShortcut.reset()
        automaticBoundary = null
        if (held.isNotEmpty() || isLoading) replay(takeHeld(), asTyped = true)
        settleDigitMark(text)
        val composing = pinyin?.takeIf { isChinese && it.isComposing }
        if (composing != null) {
            val raw = composing.rawInput
            val letters = composing.letters
            val learned = englishFirst == null
            commitConverted(commitFirst(composing), letters, text, learned, raw)
        } else {
            commitPinyin(text, typed = text)
        }
        clearUndo()
        if (text.graphemeCount() == 2) {
            moveCaret(-1)
            textDidChange()
        }
    }

    private fun showFixed(words: List<String>, suffix: String) {
        candidateItems = words.map { CandidateItem(it, 0, it + suffix) }
        container?.setCandidateItems(candidateItems, null)
        if (candidateItems.isNotEmpty()) KeyboardPerfTrace.mark(KeyboardPerfEvent.CANDIDATES_SHOWN)
    }

    private fun refreshCandidates() {
        KeyboardPerfTrace.measure(KeyboardPerfSpan.CANDIDATES_REFRESH) { refreshCandidatesBody() }
        if (host == Host.IN_APP_DEMO && !isReplaying && !traits.isPassword && !settings.ballHintSeen &&
            !proxy?.contextBefore.isNullOrEmpty() && container?.showBallHint() == true
        ) {
            settings.ballHintSeen = true
            switchHintExpiry = scheduler.schedule(3.0) { hideSwitchHint() }
        }
    }

    private fun refreshCandidatesBody() {
        syncAutoShift()
        refreshKeys()
        followField()
        val context = proxy?.contextBefore
        if (context != null) contextSeen = context
        // A keyboard receives text, not the host's caret rectangle, so it counts its own steps.
        if (host == Host.KEYBOARD_EXTENSION) container?.keyboardView?.followCaret(column / 18f, animated = true)
        val composition = if (held.isNotEmpty()) PinyinEngine.State(preedit = heldText)
            else pinyin?.state ?: PinyinEngine.State()
        pinyinShown = mixed(composition)
        container?.setPinyin(composition.preedit, pinyinShown.map { it.word }, composition.hasMore)
        showReadings()
        if (pinyinShown.isNotEmpty()) KeyboardPerfTrace.mark(KeyboardPerfEvent.CANDIDATES_SHOWN)
        if (composition.candidates.isEmpty()) closeCandidateGrid()
        showDictionaryStatus()
        if (traits.isPassword ||
            (isChinese && (engine.page == KeyboardPage.LETTERS || composition.preedit.isNotEmpty()))
        ) {
            hideCandidates()
            // R44 没在打拼音时给后续词（密码框算在 isEnglishField 里）；不记录，也不经 librime。
            if (composition.preedit.isEmpty() && !isEnglishField && context != null) {
                val next = pinyin?.nextWords(context).orEmpty()
                if (next.isNotEmpty()) {
                    candidateContextSnapshot = context
                    showFixed(next, "")
                }
            }
            return
        }
        val numeric = lastTraits?.keyboardType?.prefersNumbers == true
        if (lastNumeric == numeric && candidatePage == engine.page && candidateContextSnapshot == context) return
        candidatePage = engine.page
        cancelPrediction()
        lastNumeric = numeric
        candidateContextSnapshot = context
        candidateItems = emptyList()
        val current = CandidateEngine.currentWord(context)
        // 网址/邮箱框：没在打单词时给快捷输入，不给开头词和下一词。
        val shortcuts = lastTraits?.keyboardType?.addressShortcuts
        if (context != null && shortcuts != null &&
            (engine.page != KeyboardPage.LETTERS || current == null || context.endsWith(".com"))
        ) {
            showFixed(shortcuts, "")
            return
        }
        if (engine.page != KeyboardPage.LETTERS && !numeric && context != null) {
            showFixed(
                if (language == InputLanguage.CHINESE) listOf("“”", "\u300A\u300B", "\uFF08\uFF09") else listOf("“”", "—", "…"), ""
            )
            return
        }
        if (!numeric && context != null && (context.isEmpty() || context.lastGrapheme()!!.isNewline)) {
            showFixed(listOf("I’m", "I", "The"), " ")
            return
        }
        container?.setCandidateItems(candidateItems, current)
        val candidates = candidates
        if (numeric || context.isNullOrEmpty() || candidates == null) return
        val nearbyKeys = nearbyKeys
        val after = proxy?.contextAfter
        val correcting = correctionAllowed
        val kept = settings.keptWords
        var strong: Int? = null
        val generation = predictionGeneration
        predictionTask = scheduler.background({
            val correction = if (correcting) candidates.correction(context, after, nearbyKeys, kept) else null
            val (items, index) = CandidateEngine.showing(correction, candidates.candidates(context, nearbyKeys))
            strong = index
            items
        }) { items ->
            // Stale results are dropped even if the scheduler could not cancel them.
            if (generation == predictionGeneration && candidateContextSnapshot == context) {
                candidateItems = items
                container?.setCandidateItems(items, current, strong)
                if (items.isNotEmpty()) KeyboardPerfTrace.mark(KeyboardPerfEvent.CANDIDATES_SHOWN)
            }
        }
    }

    /** R69.3 左列：九宫格组词时是当前音节的读法，其余是标点；列表没变不再下发。 */
    private fun showReadings() {
        val next = if (nineKeyActive && pinyin?.isComposing == true) pinyin?.readings.orEmpty() else emptyList()
        if (next == readingsShown) return
        readingsShown = next
        container?.setReadings(next)
    }

    /** 测试用：同步放置候选并记录快照，随后走正式 selectCandidate 路径。 */
    internal fun placeCandidatesForTesting(items: List<CandidateItem>) {
        candidateItems = items
        candidateContextSnapshot = proxy?.contextBefore
        candidatePage = engine.page
        container?.setCandidateItems(items, proxy?.contextBefore?.let { CandidateEngine.currentWord(it) })
    }

    /**
     * 点选候选：先与生成候选时的上下文快照比对，不一致或宿主已不给上下文时直接丢弃重算。
     * 一致时只替换当前词前缀。[index] -1 keeps the typed word.
     */
    fun selectCandidate(index: Int) {
        KeyboardPerfTrace.mark(KeyboardPerfEvent.TOUCH)
        val context = proxy?.contextBefore
        if (context == null || context != candidateContextSnapshot) {
            refreshCandidates()
            return
        }
        val shortcuts = lastTraits?.keyboardType?.addressShortcuts
        if (shortcuts == null && engine.page != KeyboardPage.LETTERS && candidatePage == engine.page &&
            index in candidateItems.indices
        ) {
            insertSymbolShortcut(candidateItems[index].word)
            return
        }
        val word = if (index == -1) CandidateEngine.currentWord(context) else null
        val item = if (word != null) {
            CandidateItem(word, word.graphemeCount(), word)
        } else {
            candidateItems.getOrNull(index) ?: return
        }
        clearUndo()
        stopCompletion()
        spaceShortcut.reset()
        if (item.deleteCount == 0) settleDigitMark(item.insertText)
        // R44.1 后续词整个上屏，接着联想：不加空格、不逐字演示、不给撤销。
        if (isChinese && engine.page == KeyboardPage.LETTERS) {
            automaticBoundary = null
            commitPinyin(item.word, typed = item.word)
            return
        }
        val shared = item.sharedPrefixLength(context)
        automaticBoundary = null
        addsSpaceAtEnd = shortcuts == null && settings.automaticWordSpace &&
            proxy?.contextAfter?.firstGrapheme()?.isWhitespace != true
        val text = item.word + if (addsSpaceAtEnd) " " else ""
        val suffix = text.substring(text.graphemes().take(shared).sumOf { it.length })
        // 快捷输入原样一次插入（".com" 没有对应的键可演示）。真实键盘始终一次提交完整后缀，
        // 不在会话里留未提交字符，也不依赖定时器补字；补打动画只驱动键帽与字球画面。
        val isShortcut = item.deleteCount == 0 && shortcuts?.contains(item.word) == true
        val immediate = host == Host.KEYBOARD_EXTENSION || !settings.animatesCompletions || suffix.isEmpty() || isShortcut
        if (immediate) proxy?.beginBatchEdit()
        try {
            isEditingCandidate = true
            repeat(item.deleteCount - shared) { delete() }
            val before = proxy?.contextBefore
            if (before != null && (suffix.isNotEmpty() || shared < item.deleteCount)) {
                val original = context.suffixGraphemes(item.deleteCount)
                undo = CandidateUndo(
                    original, original.graphemes().take(shared).joinToString(""),
                    before, proxy?.contextAfter, proxy?.documentID,
                )
            }
            if (immediate) {
                KeyboardPerfTrace.measure(KeyboardPerfSpan.CANDIDATE_COMMIT) {
                    if (suffix.isNotEmpty()) insert(suffix)
                    updateUndo(suffix)
                    rememberAutomaticBoundary()
                    isEditingCandidate = false
                    refreshCandidates()
                }
            }
        } finally {
            if (immediate) proxy?.endBatchEdit()
        }
        if (immediate) {
            if (host == Host.KEYBOARD_EXTENSION && settings.animatesCompletions && suffix.isNotEmpty() && !isShortcut) {
                startCompletionAnimation(suffix)
            }
            return
        }
        if (engine.page != KeyboardPage.LETTERS) {
            engine.handleKey(FunctionKeyID.letters, at = scheduler.now())
            refreshKeys()
        }
        expectedContext = proxy?.contextBefore
        expectedDocument = proxy?.documentID
        pendingText = suffix
        isEditingCandidate = false
        typeNextCharacter()
        if (pendingText.isNotEmpty()) scheduleCompletion()
    }

    private fun scheduleCompletion() {
        completionTimer = scheduler.schedule(0.115) {
            scheduleCompletion()
            typeNextCharacter()
        }
    }

    private fun startCompletionAnimation(text: String) {
        stopCompletionAnimationVisuals()
        completionAnimationChars.addAll(text.graphemes())
        expectedContext = proxy?.contextBefore
        expectedDocument = proxy?.documentID
        stepCompletionAnimation()
    }

    private fun scheduleCompletionAnimationStep() {
        completionAnimationTimer = scheduler.schedule(0.115) {
            completionAnimationTimer = null
            stepCompletionAnimation()
        }
    }

    private fun stepCompletionAnimation() {
        if (completionAnimationChars.isEmpty()) { stopCompletionAnimationVisuals(); return }
        if (!completionContextMatches) { stopCompletion(); return }
        val character = completionAnimationChars.removeAt(0)
        container?.keyboardView?.animateCompletionCharacter(character)
        if (completionAnimationChars.isEmpty()) stopCompletionAnimationVisuals() else scheduleCompletionAnimationStep()
    }

    private fun stopCompletionAnimationVisuals() {
        completionAnimationTimer?.cancel()
        completionAnimationTimer = null
        completionAnimationChars.clear()
    }

    private val completionContextMatches: Boolean
        get() {
            val expected = expectedContext ?: return false
            val proxy = proxy ?: return false
            return proxy.contextBefore == expected && proxy.documentID == expectedDocument
        }

    private fun typeNextCharacter() {
        if (!completionContextMatches || pendingText.isEmpty()) {
            stopCompletion()
            return
        }
        val keyboard = container?.keyboardView
        if (host == Host.IN_APP_DEMO && keyboard != null) {
            val ch = pendingText.firstGrapheme()!!
            keyboard.animateKey(if (ch == " ") FunctionKeyID.space else ch.lowercase(), speed = 1.4) {
                if (completionContextMatches && pendingText.firstGrapheme() == ch) insertNextCharacter(animate = false)
            }
        } else {
            insertNextCharacter(animate = true)
        }
    }

    private fun insertNextCharacter(animate: Boolean) {
        val character = pendingText.firstGrapheme()!!
        pendingText = pendingText.substring(character.length)
        isEditingCandidate = true
        insert(character)
        updateUndo(character)
        expectedContext = proxy?.contextBefore
        isEditingCandidate = false
        if (animate) container?.keyboardView?.animateCompletionCharacter(character)
        if (pendingText.isEmpty()) {
            rememberAutomaticBoundary()
            completionTimer?.cancel()
            completionTimer = null
        }
        refreshCandidates()
    }

    // A new physical keystroke follows the accepted word. If the user moved the
    // cursor or switched documents, abandon the tail at the old insertion point.
    private fun rememberAutomaticBoundary() {
        val context = proxy?.contextBefore
        if (addsSpaceAtEnd && context != null && context.lastGrapheme() == " ") {
            automaticBoundary = context to proxy?.documentID
        }
        addsSpaceAtEnd = false
    }

    fun finishPendingCompletion() {
        if (pendingText.isNotEmpty() && completionContextMatches) {
            val text = pendingText
            val withSpace = addsSpaceAtEnd
            stopCompletion()
            isEditingCandidate = true
            insert(text)
            updateUndo(text)
            isEditingCandidate = false
            addsSpaceAtEnd = withSpace
            rememberAutomaticBoundary()
            refreshCandidates()
        } else {
            stopCompletion()
        }
    }

    private val undoMatches: Boolean get() = undo?.let(::matches) == true

    private fun matches(undo: CandidateUndo): Boolean {
        val proxy = proxy ?: return false
        return proxy.documentID == undo.document && proxy.contextBefore == undo.before &&
            proxy.contextAfter == undo.after && undo.before.endsWith(undo.inserted)
    }

    private fun updateUndo(addition: String) {
        val change = undo
        val before = proxy?.contextBefore
        if (change == null || before == null) {
            clearUndo()
            return
        }
        undo = change.copy(inserted = change.inserted + addition, before = before)
        if (!undoMatches) {
            clearUndo()
            return
        }
        container?.showCandidateUndo(change.original.replace("\n", "⏎")) { restoreCandidate() }
        undoExpiry?.cancel()
        undoExpiry = scheduler.schedule(6.0) {
            val kept = pendingCorrection
            clearUndo()
            pendingCorrection = kept
        }
    }

    private fun clearUndo() {
        pendingCorrection = null
        if (undo == null && undoExpiry == null) return
        undoExpiry?.cancel()
        undoExpiry = null
        undo = null
        container?.showCandidateUndo(null) {}
    }

    fun restoreCandidate() {
        endErase()
        val change = undo
        if (change == null || !matches(change)) {
            clearUndo()
            return
        }
        restore(change)
    }

    private fun restore(change: CandidateUndo) {
        stopCompletion()
        clearUndo()
        digitMark = null
        automaticBoundary = null
        spaceShortcut.reset()
        change.pinyin?.let {
            restoreComposition(change, it)
            return
        }
        isEditingCandidate = true
        val shared = commonPrefixCount(change.inserted, change.original)
        repeat(change.inserted.graphemeCount() - shared) { delete() }
        val tail = change.original.graphemes().drop(shared).joinToString("")
        if (tail.isNotEmpty()) insert(tail)
        isEditingCandidate = false
        if (change.isCorrection) {
            rejectedCorrection = change.before.dropLast(change.inserted.length) + change.original to change.document
            // R37 关掉“记住选过的词”或不许学习的输入框里不记。
            if (settings.learnsWords && mayLearn) settings.keepWord(change.original)
        }
        candidateContextSnapshot = null
        refreshCandidates()
    }

    /** R43：删掉刚上屏的文字，拼音、候选和邻键记录回到组合里。 */
    private fun restoreComposition(change: CandidateUndo, made: Converted) {
        val composer = pinyin ?: return
        val proxy = proxy ?: return
        willPerformKey?.invoke("")
        isEditingCandidate = true
        proxy.deleteBackward(change.inserted.graphemeCount())
        // R34：拼音字母敲下时走过格，只退回标点的。
        step(-made.mark)
        if (made.learned) composer.revertLearning()
        composer.restore(made.raw)
        pinyinNeighbors = made.neighbors
        compositionStart = proxy.contextBefore to proxy.documentID
        lastCommit = ""
        isEditingCandidate = false
        didPerformKey?.invoke()
        refreshCandidates()
    }

    fun stopCompletion() {
        completionTimer?.cancel()
        completionTimer = null
        stopCompletionAnimationVisuals()
        pendingText = ""
        addsSpaceAtEnd = false
        expectedContext = null
        expectedDocument = null
        container?.keyboardView?.cancelPlayback()
    }

    // MARK: - 音效

    /** 单字符的键（字母、数字、标点）是打字；R69 九宫格的 nine1…nine9 也算，不当功能键。 */
    private fun isLetterKey(keyID: String) = keyID.length == 1 || NineKey.digit(keyID) != null

    private fun strikeGain(keyID: String): Float =
        if (isLetterKey(keyID) && !isReduceMotionEnabled()) 0.46f else 0.62f

    private fun playStrikeSound(keyID: String, gain: Float) {
        if (!audioActive || !settings.soundEnabled) return
        // The samples are named by the half-width marks; "、" sounds as a comma.
        val sample = keyID.singleOrNull()?.let { SelectricCharacterMap.foldPunctuation(if (it == '、') '，' else it).toString() }
        sounds.play(sample ?: keyID, gain)
    }

    private fun vibrate() {
        // 补打扣住的键时不再震：按下时震过了。
        if (!settings.hapticsEnabled || isReplaying) return
        if (hapticFeedback != null) hapticFeedback?.invoke() else container?.keyboardView?.performKeyHaptic()
    }

    fun reloadSettings() {
        settings.reload()
        container?.applyAppearance(settings)
        applyLanguage()
        soundPreflight()
    }

    /** 用户选择发声时预热音效；否则停止残余播放。 */
    fun soundPreflight() {
        audioActive = settings.soundEnabled
        if (audioActive) sounds.prepare() else sounds.stop()
    }

    /** 键盘收起：停止声音；[keepPinyin] 时组词中的拼音最多保留一分钟供同一位置恢复，其余未完成状态丢弃。 */
    fun keyboardWillDisappear(keepPinyin: Boolean = true) {
        endErase()
        val composing = pinyin?.takeIf { it.isComposing }
        val before = proxy?.contextBefore
        val keeps = keepPinyin && (composing != null || held.isNotEmpty()) && before != null && mayLearn &&
            language == InputLanguage.CHINESE
        keptComposition = if (keeps) {
            KeptComposition(
                composing?.rawInput.orEmpty(), takeHeld(), before!!.takeLast(128),
                proxy?.contextAfter.orEmpty().take(128),
                traits.keyboardType, scheduler.now(), pinyin?.learnedClearCount ?: 0,
                proxy?.fieldIdentity ?: FieldIdentity(null, 0, 0),
            )
        } else {
            null
        }
        isDismissed = true
        digitMark = null
        held.clear()
        audioActive = false
        hideSwitchHint()
        holdShift(false)
        endSlide(false)
        column = 0
        if (host == Host.KEYBOARD_EXTENSION) container?.keyboardView?.followCaret(0f, animated = false)
        clearUndo()
        pinyin?.reset()
        refreshKeys()
        deleteDownAt = null
        deleteRepeatPinyinDone = false
        lastRepeatBefore = null
        container?.setPinyin("", emptyList(), false)
        closeCandidateGrid()
        contactContext = null
        automaticBoundary = null
        cancelPrediction()
        candidateItems = emptyList()
        candidateContextSnapshot = null
        lastNumeric = null
        spaceShortcut.reset()
        stopCompletion()
        sounds.stop()
        container?.dismissSettingsPanel()
    }

    /** 键盘再次显示：同一输入框、光标前后文字未变且在一分钟内时，按原始字母重新打入拼音。 */
    fun keyboardDidAppear() {
        KeyboardPerfTrace.mark(KeyboardPerfEvent.KEYBOARD_FOCUS)
        try {
            isDismissed = false
            followField()
            restoreKeptComposition()
        } finally {
            KeyboardPerfTrace.mark(KeyboardPerfEvent.KEYBOARD_READY)
        }
    }

    private fun restoreKeptComposition() {
        val saved = keptComposition ?: return
        // 保存的是拼音而引擎还没好：先留着，加载完再来。扣住的键可以直接接着扣。
        val pinyin = pinyin
        if (pinyin == null && isLoading && saved.held.isEmpty()) return
        keptComposition = null
        val proxy = proxy ?: return
        if (scheduler.now() - saved.savedAt > 60.0) return
        if (!isChinese || language != InputLanguage.CHINESE || !mayLearn ||
            (pinyin?.learnedClearCount ?: 0) != saved.learnedClearCount || held.isNotEmpty()
        ) return
        // R69：九宫格打的数字出了九宫格就没有意义，丢弃；反过来全键盘的字母在九宫格里照打。
        val nineTyped = if (saved.held.isEmpty()) saved.raw.any { it in '2'..'9' }
        else saved.held.any { it is Held.Key && NineKey.digit(it.id) != null }
        if (nineTyped && !nineKeyActive) return
        if (pinyin?.isComposing == true) return
        val before = proxy.contextBefore ?: return
        val after = proxy.contextAfter.orEmpty()
        // documentID 每次唤起会变，用 EditorInfo 的字段身份区分输入框。
        if (proxy.fieldIdentity != saved.identity) return
        if (!saved.identity.hasUsableFieldId && before.isEmpty() && after.isEmpty()) return
        if (before.takeLast(128) != saved.beforeTail ||
            after.take(128) != saved.afterHead ||
            proxy.traits.keyboardType != saved.keyboardType
        ) return

        if (saved.held.isEmpty()) {
            if (pinyin == null) return
            pinyin.fieldAllowsLearning = mayLearn
            compositionStart = before to proxy.documentID
            pinyinNeighbors = emptyList() // 恢复的拼音没有落点
            composed(pinyin) { for (c in saved.raw) pinyin.type(c) }
        } else if (pinyin == null && isLoading) {
            held.addAll(saved.held)
            heldStart = before to proxy.documentID
        } else {
            replay(saved.held, asTyped = false)
        }
        closeCandidateGrid()
        refreshCandidates()
    }

    // MARK: - 设置面板

    private fun toggleSettingsPanel() {
        val container = container ?: return
        endErase()
        if (container.isSettingsPanelVisible) {
            container.setSettingsPanel(visible = false)
            return
        }
        finishPendingCompletion()
        closeCandidateGrid()
        container.setSettingsPanel(visible = true)
    }

    /** 设置面板开关回调。 */
    fun setSoundEnabled(enabled: Boolean) {
        settings.soundEnabled = enabled
        showSetting(::soundPreflight)
    }

    fun setHapticsEnabled(enabled: Boolean) {
        settings.hapticsEnabled = enabled
        showSetting()
    }

    fun setKeyPreviewEnabled(enabled: Boolean) {
        settings.keyPreviewEnabled = enabled
        showSetting()
    }

    fun setHoldForSymbols(enabled: Boolean) {
        settings.holdForSymbols = enabled
        showSetting()
    }

    private fun showSetting(then: () -> Unit = {}) {
        container?.applyAppearance(settings)
        then()
        // 刷新面板。
        container?.let { if (it.isSettingsPanelVisible) it.setSettingsPanel(visible = true) }
    }

    private companion object {
        val closingPunctuation = setOf(".", ",", "!", "?", ":", ";", "\n", ")", "]")
    }
}
