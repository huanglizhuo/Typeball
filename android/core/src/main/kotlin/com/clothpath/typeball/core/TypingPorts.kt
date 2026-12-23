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
    var animatesCompletions: Boolean
    var theme: KeyboardTheme
    val soundEnabled: Boolean
    val hapticsEnabled: Boolean
    val keyPreviewEnabled: Boolean
    var learnsWords: Boolean
    var fuzzyPinyin: Set<FuzzyPinyin>

    fun setSoundEnabled(enabled: Boolean)
    fun setHapticsEnabled(enabled: Boolean)
    fun setKeyPreviewEnabled(enabled: Boolean)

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
    var confirmsAtImpact: Boolean
    var onKeyContact: ((String) -> Unit)?
    /** A held key did its second thing (R24): a haptic tick, no sound. */
    var onLongPress: (() -> Unit)?
    var onManualTouch: (() -> Unit)?
    var onLetterContact: ((String, String?) -> Unit)?
    var onCursorMode: ((Boolean) -> Unit)?
    var onCursorStep: ((Int) -> Unit)?
    var onShiftHold: ((Boolean, Boolean) -> Unit)?
    var onMechanism: ((SelectricSound) -> Unit)?

    fun backspace(context: String?)
    fun followCaret(fraction: Float, animated: Boolean)
    fun animateKey(id: String, speed: Double = 1.0, impact: () -> Unit)
    /** [character] is one grapheme cluster. */
    fun animateCompletionCharacter(character: String)
    fun cancelPlayback()

    /** 手指落键触感；系统关闭触感时由 View 自身决定是否震动。 */
    fun performKeyHaptic() {}
}

/** The members of TypistKeyboardContainerView that the controller touches. */
interface TypingContainer {
    val keyboardView: TypingKeyboardView
    val isSettingsPanelVisible: Boolean

    var onKey: ((String) -> Unit)?
    /** [programmatic] is true for programmatic strokes and replay only. */
    var onStrike: ((String, Boolean) -> Unit)?
    var onDeleteRepeat: (() -> Unit)?
    var onCandidateSelected: ((Int) -> Unit)?
    var onPinyinCandidate: ((Int) -> Unit)?
    var onLanguage: ((InputLanguage) -> Unit)?
    var onSettingsTap: (() -> Unit)?
    var onTheme: ((KeyboardTheme) -> Unit)?
    var onAutoSpace: ((Boolean) -> Unit)?
    var onMode: ((Boolean) -> Unit)?
    var onSound: ((Boolean) -> Unit)?
    var onHaptics: ((Boolean) -> Unit)?
    var onKeyPreview: ((Boolean) -> Unit)?
    var onLearnsWords: ((Boolean) -> Unit)?
    var onFuzzyPinyin: ((Set<FuzzyPinyin>) -> Unit)?
    /** False if the words could not be cleared. */
    var onClearLearnedWords: (() -> Boolean)?
    var onRetryDictionary: (() -> Unit)?
    var onMorePinyin: (() -> Unit)?
    var onToggleCandidateGrid: (() -> Unit)?

    fun setRows(rows: List<KeyRow>)
    fun setShiftState(state: ShiftState)
    fun setReturnFace(face: String)
    /** A password field: no key preview. */
    fun setSecureField(secure: Boolean)
    fun setCandidateItems(items: List<CandidateItem>, currentWord: String?)
    fun setPinyin(preedit: String, candidates: List<String>, hasMore: Boolean)
    /** Null hides the message. */
    fun setDictionaryStatus(status: DictionaryStatus?)
    fun setCandidateGrid(visible: Boolean)
    fun setLanguage(language: InputLanguage)
    fun showCandidateUndo(title: String?, perform: () -> Unit)
    fun showCursorMode(active: Boolean)
    fun applyAppearance(settings: TypingSettings)
    fun setSettingsPanel(visible: Boolean, isShared: Boolean = false, fullAccess: Boolean? = null)
    fun dismissSettingsPanel()
}
