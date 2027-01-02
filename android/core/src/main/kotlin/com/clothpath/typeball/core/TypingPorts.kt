package com.clothpath.typeball.core

// What TypingSession needs from the platform.

fun interface Cancellable {
    fun cancel()
}

interface Scheduler {
    /** Monotonic seconds. */
    fun now(): Double

    /** Runs [action] once on the main thread after [delay] seconds, unless cancelled. */
    fun schedule(delay: Double, action: () -> Unit): Cancellable

    /**
     * Runs [work] off the main thread (one serial thread: CandidateEngine is not
     * thread-safe), then [done] with its result on the main thread, unless cancelled.
     */
    fun background(work: () -> List<CandidateItem>, done: (List<CandidateItem>) -> Unit): Cancellable
}

/** The parts of KeyboardSettings the typing rules and the settings panel use. */
interface TypingSettings {
    var language: InputLanguage
    var automaticWordSpace: Boolean
    /** R30: space corrects an unknown English word. */
    var autoCorrect: Boolean
    var animatesCompletions: Boolean
    var theme: KeyboardTheme
    var soundEnabled: Boolean
    var hapticsEnabled: Boolean
    var keyPreviewEnabled: Boolean
    var loupeEnabled: Boolean
    /** R28: holding a letter gives a symbol. */
    var holdForSymbols: Boolean
    var numberHintsOnly: Boolean
    var ballHintSeen: Boolean
    var learnsWords: Boolean

    /** 连续退格后“左滑按词删除”提示是否已展示过。 */
    var wordDeleteHintSeen: Boolean
        get() = false
        set(value) {}

    /** R37 撤销过纠正的词（小写，最近的在后）。 */
    var keptWords: List<String>

    /** R39 换输入法提示已出现的次数；长按过就记满 3。 */
    var switchHintCount: Int
    var fuzzyPinyin: Set<FuzzyPinyin>

    /** R69：中文的字母页用九宫格。 */
    var nineKey: Boolean
        get() = false
        set(value) {}

    /** 拼音方案：全拼或四种双拼。 */
    var pinyinScheme: PinyinScheme
        get() = PinyinScheme.FULL
        set(value) {}

    /** 是否显示 Emoji 候选。 */
    var emojiSuggestions: Boolean
        get() = true
        set(value) {}

    /** 重新读取（键盘唤起时刷新另一侧的改动）。 */
    fun reload()
}

/** KeyboardSoundBank. */
interface KeyboardSounds {
    fun prepare()
    fun play(keyID: String, gain: Float)
    fun stop()
}

/** The members of MechanicalKeyboardView that the controller touches. */
interface TypingKeyboardView {
    var onKeyContact: ((String) -> Unit)?
    /** A held key did its second thing (R24): a haptic tick, no sound. */
    var onLongPress: (() -> Unit)?
    var onManualTouch: (() -> Unit)?
    var onLetterContact: ((String, String?) -> Unit)?
    var onCursorMode: ((Boolean) -> Unit)?
    var onCursorStep: ((Int) -> Unit)?
    /** 主 App 试打台原生二维浮点光标的连续位移（dp）；仅在 [usesContinuousCursorDrag] 为真时触发。 */
    var onCursorDrag: ((Float, Float) -> Unit)?
        get() = null
        set(value) {}
    var usesContinuousCursorDrag: Boolean
        get() = false
        set(value) {}
    /** R63: the double-tap delete mode on the ball, and its steps (negative deletes). */
    var onEraseMode: ((Boolean) -> Unit)?
    var onEraseStep: ((Int) -> Unit)?
    /** R63.2: leaves the delete mode; nothing to do outside it. */
    fun endErase() {}
    var onShiftHold: ((Boolean, Boolean) -> Unit)?
    /** R29: ⌫ is being dragged left with this many words selected. */
    var onDeleteSlide: ((Int) -> Unit)?
    /** R29: the finger left; true deletes what is selected. */
    var onDeleteSlideEnd: ((Boolean) -> Unit)?
    var onMechanism: ((SelectricSound) -> Unit)?

    fun clearPrintedDie() {}
    /** R49 移动光标时球静默转到光标前字符；[context] 为 null（密码框、读不到正文）停在归位。 */
    fun showCursorCharacter(context: String?) {}
    fun backspace(context: String?)
    fun followCaret(fraction: Float, animated: Boolean)
    fun animateKey(id: String, speed: Double = 1.0, impact: () -> Unit)
    /** [character] is one grapheme cluster. */
    fun animateCompletionCharacter(character: String)
    fun cancelPlayback()

    /** 手指落键触感；系统关闭触感时由 View 自身决定是否震动。 */
    fun performKeyHaptic() {}
    /** R69：'1'…'9' → 球该转到的字符；null：'1' 不动球，其余用组内第二个字母。 */
    var onPredict: ((Char) -> Char?)?
        get() = null
        set(value) {}
}

/** Where a changed setting goes. The container owns it and hands it to the settings panel. */
class SettingsActions {
    var onLanguage: ((InputLanguage) -> Unit)? = null
    var onTheme: ((KeyboardTheme) -> Unit)? = null
    var onAutoSpace: ((Boolean) -> Unit)? = null
    var onAutoCorrect: ((Boolean) -> Unit)? = null
    var onMode: ((Boolean) -> Unit)? = null
    var onSound: ((Boolean) -> Unit)? = null
    var onHaptics: ((Boolean) -> Unit)? = null
    var onKeyPreview: ((Boolean) -> Unit)? = null
    var onLoupe: ((Boolean) -> Unit)? = null
    var onNumberHintsOnly: ((Boolean) -> Unit)? = null
    var onHoldForSymbols: ((Boolean) -> Unit)? = null
    var onLearnsWords: ((Boolean) -> Unit)? = null
    var onFuzzyPinyin: ((Set<FuzzyPinyin>) -> Unit)? = null
    /** R69：中文键盘改用九宫格（true）或全键盘。 */
    var onNineKey: ((Boolean) -> Unit)? = null
    var onPinyinScheme: ((PinyinScheme) -> Unit)? = null
    var onEmojiSuggestions: ((Boolean) -> Unit)? = null
    /** False if the words could not be cleared. */
    var onClearLearnedWords: ((done: (Boolean) -> Unit) -> Unit)? = null
}

fun TypingSettings.keepWord(word: String) {
    val lower = word.lowercase()
    keptWords = (keptWords - lower + lower).takeLast(500)
}

fun TypingSettings.forgetKeptWords() {
    keptWords = emptyList()
}

/** The members of TypistKeyboardContainerView that the controller touches. */
interface TypingContainer {
    /** R39 地球键能长按换输入法（试打页不能）。 */
    val canHoldToSwitch: Boolean

    /** 只在候选栏没有别的内容时显示提示并返回 true。 */
    fun showBallHint(): Boolean = false
    /** 只在候选栏没有别的内容时显示按词删除提示并返回 true。 */
    fun showWordDeleteHint(): Boolean = false
    fun showSwitchHint(): Boolean
    fun hideSwitchHint()

    val keyboardView: TypingKeyboardView
    val isSettingsPanelVisible: Boolean

    var onKey: ((String) -> Unit)?
    /** [programmatic] is true for programmatic strokes and replay only. */
    var onStrike: ((String, Boolean) -> Unit)?
    var onDeleteRepeat: (() -> Unit)?
    var onCandidateSelected: ((Int) -> Unit)?
    var onPinyinCandidate: ((Int) -> Unit)?
    val actions: SettingsActions
    var onSettingsTap: (() -> Unit)?
    var onRetryDictionary: (() -> Unit)?
    var onMorePinyin: (() -> Unit)?
    var onToggleCandidateGrid: (() -> Unit)?

    fun setRows(rows: List<KeyRow>)
    fun setShiftState(state: ShiftState)
    fun setReturnFace(face: String)
    /** A password field: no key preview. */
    fun setSecureField(secure: Boolean)
    /** [strong] is the item that space will use (R30.5). */
    fun setCandidateItems(items: List<CandidateItem>, currentWord: String?, strong: Int? = null)
    fun setPinyin(preedit: String, candidates: List<String>, hasMore: Boolean)
    /** Null hides the message. */
    fun setDictionaryStatus(status: DictionaryStatus?)
    fun setCandidateGrid(visible: Boolean)
    fun setLanguage(language: InputLanguage)
    fun showCandidateUndo(title: String?, perform: () -> Unit)
    /** R32: the paste button in the undo's place; [preview] null says only 粘贴. */
    fun showPaste(preview: String?, perform: () -> Unit)
    /** R29: the text the slide will delete, over the strip; null to give the strip back. */
    fun showDeleteSelection(text: String?, steps: Int = 0)
    fun showCursorMode(active: Boolean)
    fun showCursorOffset(offset: Int) {}
    /** R63.8: the delete mode's hint, or its count; [showCursorMode] false gives the strip back. */
    fun showEraseMode(deleted: Int) {}
    /** R69 九宫格左列：当前音节的读法；空列表显示标点。 */
    fun setReadings(readings: List<String>) {}
    /** R69 点了左列的一个读法，不敲击。 */
    var onReading: ((Int) -> Unit)?
        get() = null
        set(value) {}
    fun applyAppearance(settings: TypingSettings)
    fun setSettingsPanel(visible: Boolean)
    fun dismissSettingsPanel()
}
